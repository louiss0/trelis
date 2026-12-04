import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/color_resolution.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback_surface.dart';
import 'package:trelis/src/interaction_resolution.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart' show Accepted, PromptMode;
import 'package:trelis/src/theme_feedback_tracer.dart';
import 'package:trelis/src/theme_session.dart';

import 'support/projection_text_input_fixture.dart';

void main() {
  test(
    'theme feedback surface writes projections in occurrence order',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      await owner.feedback((handle) {
        final renderer = ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle);
        final surface = ThemeFeedbackProjectionSurface(
          renderer: renderer,
          region: handle.session.startFeedbackRegion(),
        );

        surface.present(
          FeedbackMessageProjection(message: 'First', kind: TextKind.ordinary),
        );
        surface.present(
          FeedbackProgressProjection.running(
            label: 'Upload',
            completed: 1,
            total: 4,
          ),
        );
        surface.complete();
      });

      expect(output.toString(), 'First\nProgress: Upload: running, 25%\n');
    },
  );

  test(
    'spinner and task projections retain semantic frames and state',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      await owner.feedback((handle) {
        final renderer = ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle);
        final surface = ThemeFeedbackProjectionSurface(
          renderer: renderer,
          region: handle.session.startFeedbackRegion(),
        );

        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'reading cache',
            frame: 1,
          ),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.waiting(name: 'build'),
            FeedbackTaskState.running(name: 'test', phase: 'unit', frame: 2),
          ]),
        );
        surface.present(
          FeedbackTaskOutcomeProjection(
            FeedbackTaskState.finished(
              name: 'test',
              outcome: FeedbackOutcome.failed,
              detail: 'offline',
            ),
          ),
        );
        surface.complete();
      });

      final text = output.toString();
      expect(text, contains('- Index: reading cache'));
      expect(text, contains('( ) build: waiting'));
      expect(text, contains(r'\ test: running, unit'));
      expect(text, contains('x Error: test: failed: offline'));
      expect(
        text.indexOf('Index: reading cache'),
        lessThan(text.indexOf('build: waiting')),
      );
      expect(
        text.indexOf('build: waiting'),
        lessThan(text.indexOf('test: failed')),
      );
    },
  );

  test(
    'rich spinner frames use the session live region until completion',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            styles: CapabilitySupport.supported,
            colorDepth: ColorDepth.none,
            glyphs: GlyphSet.ascii,
            geometry: OutputGeometry.fixed(columns: 40, rows: 8),
          ),
          supportsRich: true,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        colors: const ColorPreferences(allowBackgroundQuery: false),
      );
      late final ThemeFeedbackProjectionSurface surface;

      await owner.feedback((handle) {
        final renderer = ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle);
        surface = ThemeFeedbackProjectionSurface(
          renderer: renderer,
          region: handle.session.startFeedbackRegion(),
        );
        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'reading cache',
            frame: 0,
          ),
        );

        expect(output.toString(), '[status] / Index: reading cache');
        surface.complete();
        expect(output.toString(), '[status] / Index: reading cache\n');
      });
    },
  );

  test(
    'non-live rendering suppresses frame-only spinner and task snapshots',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      await owner.feedback((handle) {
        final surface = ThemeFeedbackProjectionSurface(
          renderer: ThemeFeedbackRenderer(
            PromptStructure.plain,
            const ComponentColors(),
          )..attach(handle),
          region: handle.session.startFeedbackRegion(),
        );

        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'reading',
            frame: 0,
          ),
        );
        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'reading',
            frame: 1,
          ),
        );
        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'writing',
            frame: 2,
          ),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.running(
              name: 'build',
              phase: 'compile',
              frame: 0,
            ),
          ]),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.running(
              name: 'build',
              phase: 'compile',
              frame: 1,
            ),
          ]),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.running(name: 'build', phase: 'link', frame: 2),
          ]),
        );
        surface.complete();
      });

      expect('/ Index: reading'.allMatches(output.toString()), hasLength(1));
      expect(
        RegExp(r'build: running, compile').allMatches(output.toString()),
        hasLength(1),
      );
      expect(output.toString(), contains('build: running, link'));
      expect(output.toString(), contains('Index: writing'));
    },
  );

  test(
    'repaint-only task snapshots never become linear transcript occurrences',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      await owner.feedback((handle) {
        final surface = ThemeFeedbackProjectionSurface(
          renderer: ThemeFeedbackRenderer(
            PromptStructure.plain,
            const ComponentColors(),
          )..attach(handle),
          region: handle.session.startFeedbackRegion(),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.running(
              name: 'build',
              phase: 'compile',
              frame: 0,
            ),
          ]),
        );
        surface.present(
          FeedbackTaskGroupProjection([
            FeedbackTaskState.running(name: 'build', phase: 'link', frame: 1),
          ], repaintOnly: true),
        );
        surface.complete();
      });

      expect(output.toString(), contains('build: running, compile'));
      expect(output.toString(), isNot(contains('build: running, link')));
    },
  );

  test(
    'projection rendering uses profile geometry glyphs and palette',
    () async {
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: const Stream<String>.empty(),
          output: output,
          profile: OutputProfile(
            colorDepth: ColorDepth.rgb,
            glyphs: GlyphSet.unicode,
            geometry: OutputGeometry.fixed(columns: 16, rows: 8),
          ),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
        colors: const ColorPreferences(allowBackgroundQuery: false),
      );

      await owner.feedback((handle) {
        final surface = ThemeFeedbackProjectionSurface(
          renderer: ThemeFeedbackRenderer(
            PromptStructure.plain,
            ComponentColors.palette(
              ColorThemes.terminalDefault.copyWith(
                error: TerminalColor.rgb(1, 2, 3),
              ),
            ),
          )..attach(handle),
          region: handle.session.startFeedbackRegion(),
        );
        surface.present(
          FeedbackMessageProjection(
            message: 'offline during replication',
            kind: TextKind.error,
          ),
        );
        surface.complete();
      });

      final text = output.toString();
      expect(text, contains('\x1b[38;2;1;2;3;49m'));
      final plain = text.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      final lines = plain.trimRight().split('\n');
      expect(lines.first, startsWith('× Error:'));
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(16), reason: line);
      }
      expect(plain, contains('replication'));
    },
  );

  test('feedback projections are immutable display-safe semantic values', () {
    final tasks = [FeedbackTaskState.waiting(name: 'build')];
    final group = FeedbackTaskGroupProjection(tasks);

    tasks.add(FeedbackTaskState.waiting(name: 'test'));

    expect(group.tasks, hasLength(1));
    expect(
      () => group.tasks.add(FeedbackTaskState.waiting(name: 'late')),
      throwsA(isA<UnsupportedError>()),
    );
    expect(
      FeedbackMessageProjection(
        message: 'escaped\x1b[31m',
        kind: TextKind.ordinary,
      ).message.value,
      r'escaped\u{001B}[31m',
    );
    expect(() => FeedbackTaskState.waiting(name: ''), throwsArgumentError);
    expect(
      () => FeedbackTaskGroupProjection([
        FeedbackTaskState.waiting(name: 'same'),
        FeedbackTaskState.waiting(name: 'same'),
      ]),
      throwsArgumentError,
    );
  });

  test(
    'feedback surface type requires only projection output and completion',
    () {
      final surface = _OutputOnlySurfaceShape();

      surface.present(
        FeedbackMessageProjection(message: 'shape', kind: TextKind.ordinary),
      );
      surface.complete();

      expect(surface.occurrences, ['present', 'complete']);
    },
  );

  test('feedback surface exposes no input or terminal-ownership seam', () {
    final source = File('lib/src/feedback_surface.dart')
        .readAsStringSync()
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('///'))
        .join('\n');

    for (final forbidden in [
      'nextEvent',
      'PromptInputEvent',
      'Stream<',
      'terminal_io.dart',
      'text_input.dart',
      'theme_session.dart',
      'shared_terminal.dart',
      'acquire',
      'restore',
      'ownershipIdentity',
      'OutputProfile',
      'StringSink',
    ]) {
      expect(source, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test('modal help restores a complete task snapshot rather than only the changed row', () async {
    final input = StreamController<String>();
    final output = StringBuffer();
    final owner = ThemeSession(
      environment: IoEnvironment.scripted(
        input: input.stream,
        output: output,
        profile: OutputProfile(
          cursor: CapabilitySupport.supported,
          alternateScreen: CapabilitySupport.supported,
          styles: CapabilitySupport.supported,
          colorDepth: ColorDepth.none,
          glyphs: GlyphSet.ascii,
          geometry: OutputGeometry.fixed(columns: 60, rows: 8),
        ),
        supportsRich: true,
      ),
      interaction: const InteractionPreferences(mode: PromptMode.rich),
      colors: const ColorPreferences(allowBackgroundQuery: false),
    );
    late final ThemeFeedbackProjectionSurface surface;
    final feedback = await owner.startFeedback((handle) {
      surface = ThemeFeedbackProjectionSurface(
        renderer: ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle),
        region: handle.session.startFeedbackRegion(),
      );
      surface.present(
        FeedbackTaskGroupProjection([
          FeedbackTaskState.waiting(name: 'build'),
          FeedbackTaskState.running(name: 'test', phase: 'compile', frame: 0),
        ]),
      );
    }, stop: () {});
    final prompt = owner.prompt(
      (handle) =>
          projectionTextInput('Project').prompt(session: handle.session),
    );

    await _pump();
    input.add('de\x1bOP');
    await _pump();
    surface.present(
      FeedbackTaskGroupProjection([
        FeedbackTaskState.waiting(name: 'build'),
        FeedbackTaskState.running(name: 'test', phase: 'link', frame: 1),
      ]),
    );
    input.add('\x1bmo\r');
    await input.close();

    expect((await prompt as Accepted<String>).value, 'demo');
    surface.complete();
    await feedback.finish();

    final text = output.toString();
    final dismissal = text.indexOf('\x1b[?1049l');
    expect(dismissal, greaterThanOrEqualTo(0));
    expect(text.indexOf('build: waiting', dismissal), greaterThan(dismissal));
    expect(
      text.indexOf('test: running, link', dismissal),
      greaterThan(dismissal),
    );
  });

  test('completion is exact once and retires the output lifecycle', () async {
    final output = StringBuffer();
    final owner = ThemeSession(
      environment: IoEnvironment.scripted(
        input: const Stream<String>.empty(),
        output: output,
      ),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );
    late final ThemeFeedbackProjectionSurface surface;

    await owner.feedback((handle) {
      surface = ThemeFeedbackProjectionSurface(
        renderer: ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle),
        region: handle.session.startFeedbackRegion(),
      );
      surface.present(
        FeedbackMessageProjection(message: 'Done', kind: TextKind.success),
      );
      surface.complete();
    });

    expect(output.toString(), '+ Success: Done\n');
    expect(surface.complete, throwsStateError);
    expect(
      () => surface.present(
        FeedbackMessageProjection(message: 'Late', kind: TextKind.ordinary),
      ),
      throwsStateError,
    );
    expect(output.toString(), '+ Success: Done\n');
  });

  test(
    'modal help defers projection output and restores it in order',
    () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final owner = ThemeSession(
        environment: IoEnvironment.scripted(
          input: input.stream,
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            alternateScreen: CapabilitySupport.supported,
            styles: CapabilitySupport.supported,
            colorDepth: ColorDepth.none,
            glyphs: GlyphSet.ascii,
            geometry: OutputGeometry.fixed(columns: 60, rows: 8),
          ),
          supportsRich: true,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        colors: const ColorPreferences(allowBackgroundQuery: false),
      );
      late final ThemeFeedbackProjectionSurface surface;
      final feedback = await owner.startFeedback((handle) {
        surface = ThemeFeedbackProjectionSurface(
          renderer: ThemeFeedbackRenderer(
            PromptStructure.plain,
            const ComponentColors(),
          )..attach(handle),
          region: handle.session.startFeedbackRegion(),
        );
        surface.present(
          FeedbackSpinnerProjection.running(
            label: 'Index',
            activity: 'before help',
            frame: 0,
          ),
        );
      }, stop: () {});
      final prompt = owner.prompt(
        (handle) =>
            projectionTextInput('Project').prompt(session: handle.session),
      );

      await _pump();
      input.add('de\x1bOP');
      await _pump();
      surface.present(
        FeedbackSpinnerProjection.running(
          label: 'Index',
          activity: 'modal frame',
          frame: 1,
        ),
      );
      input.add('\x1bmo\r');
      await input.close();

      expect((await prompt as Accepted<String>).value, 'demo');
      surface.complete();
      await feedback.finish();

      final text = output.toString();
      expect(text, contains('\x1b[?1049h'));
      expect(text, contains('\x1b[?1049l'));
      expect(
        text.indexOf('\x1b[?1049l'),
        lessThan(text.indexOf('- Index: modal frame')),
      );
    },
  );
}

final class _OutputOnlySurfaceShape implements FeedbackSurface {
  final occurrences = <String>[];

  @override
  void present(FeedbackProjection projection) {
    occurrences.add('present');
  }

  @override
  void complete() {
    occurrences.add('complete');
  }
}

Future<void> _pump([int rounds = 4]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
