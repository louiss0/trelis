import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart';
import 'package:trelis/src/shared_terminal.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

/// Direct evidence for the centralized rendering-session ownership in
/// [ProjectionSessionRuntime]: resize observation lifetime, validation,
/// fallback polling, repaint scheduling and modal-help exactly-once
/// open/dismiss/abort coordination. Family adapters supply only paint and
/// help-content closures; every decision asserted here is owned centrally.
void main() {
  group(
    'supplemental internal rendering-session evidence: resize ownership',
    () {
      test(
        'a valid observation updates geometry and schedules repaint',
        () async {
          final resized = StreamController<void>();
          final runtime = _runtime(
            resized.stream,
            () => (columns: 10, rows: 4),
          );
          var repaints = 0;
          runtime.registerPromptRepaint(() => repaints++);
          runtime.startRendering();
          await pumpEventQueue();

          resized.add(null);
          await pumpEventQueue();

          expect(repaints, 1);
          expect(runtime.profile?.geometry.columns, 10);
          expect(runtime.profile?.geometry.rows, 4);

          runtime.finishRendering();
          await resized.close();
        },
      );

      test(
        'unchanged, unknown, zero, and failing observations do not repaint',
        () async {
          final resized = StreamController<void>();
          var calls = 0;
          final runtime = _runtime(resized.stream, () {
            calls++;
            return switch (calls) {
              1 => (columns: 20, rows: 10), // unchanged
              2 => null, // unknown
              3 => (columns: 0, rows: 4), // invalid
              _ => throw StateError('probe failed'),
            };
          });
          var repaints = 0;
          runtime.registerPromptRepaint(() => repaints++);
          runtime.startRendering();
          await pumpEventQueue();

          resized.addError(StateError('watcher failed'));
          for (var i = 0; i != 4; i++) {
            resized.add(null);
            await pumpEventQueue();
          }

          expect(repaints, 0);
          expect(runtime.profile?.geometry.columns, 20);

          runtime.finishRendering();
          await resized.close();
        },
      );

      test('bounded fallback polling repaints without notifications', () async {
        final runtime = _runtime(
          const Stream<void>.empty(),
          () => (columns: 10, rows: 4),
          fallbackInterval: Duration.zero,
        );
        var repaints = 0;
        runtime.registerPromptRepaint(() => repaints++);
        runtime.startRendering();

        final wait = Stopwatch()..start();
        while (repaints == 0 && wait.elapsed < const Duration(seconds: 1)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        expect(repaints, greaterThan(0));

        runtime.finishRendering();
      });

      test(
        'finishRendering cancels subscription and fallback polling',
        () async {
          late final StreamController<void> resized;
          var cancelled = false;
          resized = StreamController<void>(onCancel: () => cancelled = true);
          final runtime = _runtime(
            resized.stream,
            () => (columns: 10, rows: 4),
            fallbackInterval: const Duration(milliseconds: 100),
          );
          var repaints = 0;
          runtime.registerPromptRepaint(() => repaints++);
          runtime.startRendering();
          await pumpEventQueue();

          runtime.finishRendering();
          await pumpEventQueue();
          expect(cancelled, isTrue);

          final afterFinish = repaints;
          resized.add(null);
          await Future<void>.delayed(const Duration(milliseconds: 250));
          expect(repaints, afterFinish);

          await resized.close();
        },
      );

      test(
        'a failed repaint stops observation instead of writing again',
        () async {
          final resized = StreamController<void>();
          final runtime = _runtime(
            resized.stream,
            () => (columns: 10, rows: 4),
          );
          var repaints = 0;
          runtime.registerPromptRepaint(() {
            repaints++;
            throw StateError('writer failed');
          });
          runtime.startRendering();
          await pumpEventQueue();

          resized.add(null);
          await pumpEventQueue();
          resized.add(null);
          await pumpEventQueue();

          expect(repaints, 1);

          runtime.finishRendering();
          await resized.close();
        },
      );

      test('resize does not paint into an open modal help frame', () async {
        final resized = StreamController<void>();
        final output = StringBuffer();
        await _inRichSession(output, alternateScreen: true, (session) async {
          final runtime = _runtime(
            resized.stream,
            () => (columns: 10, rows: 4),
            output: output,
            session: session,
            alternateScreen: CapabilitySupport.supported,
          );
          var repaints = 0;
          runtime.registerPromptRepaint(() => repaints++);
          runtime.startRendering();
          await pumpEventQueue();

          runtime.presentModalHelp(helpActive: true, writeHelp: () {});
          resized.add(null);
          await pumpEventQueue();

          expect(repaints, 0);
          // Geometry is still updated centrally; the paint is deferred to the
          // dismissal repaint rather than written into the help frame.
          expect(runtime.profile?.geometry.columns, 10);

          runtime.finishRendering();
        });
        await resized.close();
      });
    },
  );

  group('supplemental internal rendering-session evidence: modal-help ownership', () {
    test(
      'rich alternate-screen help opens, dismisses, and repaints exactly once',
      () async {
        final output = StringBuffer();
        await _inRichSession(output, alternateScreen: true, (session) {
          final runtime = _runtime(
            const Stream<void>.empty(),
            () => null,
            output: output,
            session: session,
            alternateScreen: CapabilitySupport.supported,
          );
          var repaints = 0;
          runtime.registerPromptRepaint(() => repaints++);

          var helpWrites = 0;
          final first = runtime.presentModalHelp(
            helpActive: true,
            writeHelp: () => helpWrites++,
          );
          expect(first, ProjectionModalHelpPresentation.helpOwnsPainting);
          expect(helpWrites, 1);
          expect(output.toString(), contains('\x1b[?1049h'));

          // Repeated projections of the same open help state neither
          // re-enter the alternate screen nor rewrite the help content.
          final before = output.toString().length;
          runtime.presentModalHelp(
            helpActive: true,
            writeHelp: () => helpWrites++,
          );
          expect(helpWrites, 1);
          expect(output.toString().length, before);

          final dismissal = runtime.presentModalHelp(
            helpActive: false,
            writeHelp: () => helpWrites++,
          );
          expect(
            dismissal,
            ProjectionModalHelpPresentation.dismissalConsumedProjection,
          );
          expect(repaints, 1);
          expect(output.toString(), contains('\x1b[?1049l'));

          // A second inactive projection is unrelated to help.
          expect(
            runtime.presentModalHelp(helpActive: false, writeHelp: () {}),
            ProjectionModalHelpPresentation.notModal,
          );
        });
      },
    );

    test('linear dismissal continues the same projection', () {
      final output = StringBuffer();
      final runtime = _runtime(
        const Stream<void>.empty(),
        () => null,
        output: output,
        interaction: PromptSurfaceInteraction.linear,
      );

      expect(
        runtime.presentModalHelp(helpActive: true, writeHelp: () {}),
        ProjectionModalHelpPresentation.helpOwnsPainting,
      );
      expect(
        runtime.presentModalHelp(helpActive: false, writeHelp: () {}),
        ProjectionModalHelpPresentation.dismissalContinuesProjection,
      );
      expect(output.toString(), contains('Help dismissed.'));
    });

    test(
      'finishRendering aborts open rich help without dismissal evidence',
      () async {
        final output = StringBuffer();
        await _inRichSession(output, alternateScreen: true, (session) {
          final runtime = _runtime(
            const Stream<void>.empty(),
            () => null,
            output: output,
            session: session,
            alternateScreen: CapabilitySupport.supported,
          );

          runtime.presentModalHelp(helpActive: true, writeHelp: () {});
          final beforeFinish = output.toString();
          expect(beforeFinish, isNot(contains('\x1b[?1049l')));

          runtime.finishRendering();

          // The alternate screen is restored exactly once, with no
          // transcript dismissal line: abort is not dismissal.
          expect('\x1b[?1049l'.allMatches(output.toString()).length, 1);
          expect(output.toString(), isNot(contains('Help dismissed.')));

          // Finishing again does not restore the screen twice.
          final afterFinish = output.toString().length;
          runtime.finishRendering();
          expect(output.toString().length, afterFinish);
        });
      },
    );

    test('finishRendering releases the repaint registration', () {
      final runtime = _runtime(const Stream<void>.empty(), () => null);
      var repaints = 0;
      runtime.registerPromptRepaint(() => repaints++);
      expect(runtime.promptRepaintRegistered, isTrue);

      runtime.finishRendering();

      expect(runtime.promptRepaintRegistered, isFalse);
      runtime.repaintPrompt();
      expect(repaints, 0);
    });
  });
}

ProjectionSessionRuntime _runtime(
  Stream<void> notifications,
  ({int columns, int rows})? Function() read, {
  StringSink? output,
  TerminalSession? session,
  CapabilitySupport alternateScreen = CapabilitySupport.unsupported,
  PromptSurfaceInteraction interaction = PromptSurfaceInteraction.rich,
  Duration fallbackInterval = const Duration(days: 1),
}) {
  final input = StreamController<List<int>>();
  addTearDown(input.close);
  return ProjectionSessionRuntime(
    output: output ?? StringBuffer(),
    keys: SharedTerminalReader(input.stream),
    session: session,
    profile: OutputProfile(
      cursor: CapabilitySupport.supported,
      alternateScreen: alternateScreen,
      geometry: OutputGeometry.fixed(columns: 20, rows: 10),
    ),
    interaction: interaction,
    resizeObserver: _ResizeObserver(
      notifications,
      read,
      fallbackInterval: fallbackInterval,
    ),
  );
}

/// Runs [body] inside a real rich session so modal-help coordination uses
/// the session-owned path exactly as the projection adapter does.
Future<void> _inRichSession(
  StringBuffer output,
  FutureOr<void> Function(TerminalSession session) body, {
  required bool alternateScreen,
}) {
  // The scripted input is deliberately left open: no prompt consumes it in
  // these direct runtime tests, and closing a controller whose transformed
  // subscription was retired mid-pipe never delivers its done event. An open
  // controller is collected when the test completes.
  final input = StreamController<String>();
  return TerminalSession.run(
    (session) => Future<void>.sync(() => body(session)),
    source: ScriptedInput(
      input.stream,
      output,
      outputProfile: OutputProfile(
        cursor: CapabilitySupport.supported,
        alternateScreen: alternateScreen
            ? CapabilitySupport.supported
            : CapabilitySupport.unsupported,
        geometry: OutputGeometry.fixed(columns: 20, rows: 10),
      ),
    ),
    mode: PromptMode.rich,
  );
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(
    this.notifications,
    this._read, {
    this.fallbackInterval = const Duration(days: 1),
  });

  @override
  final Stream<void> notifications;

  @override
  final Duration fallbackInterval;

  final ({int columns, int rows})? Function() _read;

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
