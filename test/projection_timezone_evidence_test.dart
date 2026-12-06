import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/presentation.dart';
import 'package:trelis/src/prompt_surface.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : _events = List.of(events);

  final List<PromptInputEvent> _events;
  final projections = <PresentationProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (_events.isEmpty) return const PromptInputEndedEvent();
    return _events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

void main() {
  group('projection TimezoneSelect behavior evidence', () {
    test('rich behavior consumes decoded events and submits typed timezone projections', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('US/Eastern'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await createProjectionTimezoneSelectBehavior(label: 'Zone')
          .prompt(surface);

      expect((result as Accepted<String>).value, 'America/New_York');
      final frames = surface.projections.whereType<QueryProjection<String>>();
      expect(frames, isNotEmpty);
      expect(
        frames.every((frame) => frame.component == 'TimezoneSelect'),
        isTrue,
      );
      expect(
        frames.any((frame) => frame.query.value == 'US/Eastern'),
        isTrue,
        reason: 'filter text is typed projection state',
      );
      expect(
        frames.any(
          (frame) => frame.rows.any(
            (row) =>
                row.reference == 105 && row.label.value == 'America/New York',
          ),
        ),
        isTrue,
        reason: 'candidate rows carry canonical source-stable identity',
      );
      final submission = frames.last.submission;
      expect(submission?.accepted, isTrue);
      expect(submission?.reference, 105);
      expect(submission?.value, 'America/New_York');
    });

    test('linear rejection recovery is typed submission evidence before acceptance', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('US/Eastern'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptTextEvent('1'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptTextEvent('105'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await createProjectionTimezoneSelectBehavior(label: 'Zone')
          .prompt(surface);

      expect((result as Accepted<String>).value, 'America/New_York');
      final submissions = surface.projections
          .whereType<QueryProjection<String>>()
          .map((frame) => frame.submission)
          .whereType<QuerySubmission<String>>()
          .toList();
      expect(submissions.length, greaterThanOrEqualTo(2));
      expect(submissions.first.accepted, isFalse);
      expect(submissions.first.reference, 1);
      expect(submissions.last.accepted, isTrue);
      expect(submissions.last.reference, 105);
      expect(submissions.last.value, 'America/New_York');
    });

    test('canonical alias defaults and unavailable reasons remain semantic projection state', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.escape),
      ]);
      final result = await createProjectionTimezoneSelectBehavior(
        label: 'Zone',
        defaultValue: 'US/Eastern',
        unavailable: const {'EST5EDT': 'not supported'},
      ).prompt(surface);

      expect(result, isA<Cancelled<String>>());
      final frame = surface.projections
          .whereType<QueryProjection<String>>()
          .first;
      final zone = frame.rows.firstWhere((row) => row.reference == 105);
      expect(zone.isDefault, isTrue);
      expect(zone.unavailableReason?.value, 'not supported');
      expect(frame.component, 'TimezoneSelect');
    });

    test(
      'help is typed timezone guidance and outcomes stay distinct',
      () async {
        final helpSurface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.help),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.escape),
        ]);
        final result = await createProjectionTimezoneSelectBehavior(
          label: 'Zone',
        ).prompt(helpSurface);

        expect(result, isA<Cancelled<String>>());
        final help = helpSurface.projections
            .whereType<QueryProjection<String>>()
            .firstWhere((frame) => frame.helpActive)
            .help!
            .map((line) => line.value)
            .join(' ');
        expect(help, contains('Help: TimezoneSelect — Query'));
        expect(help, contains('city names and aliases'));
        expect(help, contains('canonical identity'));
        expect(help, contains('no offset or current time'));

        final interrupted =
            await createProjectionTimezoneSelectBehavior(label: 'Zone').prompt(
              _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
            );
        expect(interrupted, isA<Interrupted<String>>());
        final ended = await createProjectionTimezoneSelectBehavior(
          label: 'Zone',
        ).prompt(_FakeSurface(const []));
        expect(ended, isA<InputEnded<String>>());
      },
    );

    test(
      'configuration rejects unknown and duplicate canonical identities',
      () {
        expect(
          () => createProjectionTimezoneSelectBehavior(
            label: 'Zone',
            defaultValue: 'Not/AZone',
          ),
          throwsArgumentError,
        );
        expect(
          () => createProjectionTimezoneSelectBehavior(
            label: 'Zone',
            unavailable: const {'America/New_York': 'one', 'US/Eastern': 'two'},
          ),
          throwsArgumentError,
        );
        expect(
          () => createProjectionTimezoneSelectBehavior(label: '  '),
          throwsArgumentError,
        );
      },
    );
  });

  group('projection TimezoneSelect session evidence', () {
    Future<PromptResult<String>> timezonePrompt(TerminalSession session) {
      return promptProjectionTimezoneSelectWithSession(
        session,
        label: 'Zone',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
    }

    test('transcript records timezone results, reference submission and acceptance', () async {
      final transcript = TextInputTranscript();
      final result = await TerminalSession.run(
        (session) => promptProjectionTimezoneSelectWithSession(
          session,
          label: 'Zone',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('US/Eastern\r105\r'),
          StringBuffer(),
          transcript: transcript,
        ),
        mode: PromptMode.linear,
      );

      expect((result as Accepted<String>).value, 'America/New_York');
      final kinds = transcript.events.map((event) => event.kind).toList();
      expect(kinds.first, TextInputPresentationEventKind.opened);
      expect(kinds, contains(TextInputPresentationEventKind.results));
      expect(kinds, contains(TextInputPresentationEventKind.resultsFocused));
      expect(kinds, contains(TextInputPresentationEventKind.submitted));
      expect(kinds, contains(TextInputPresentationEventKind.candidateAccepted));
      final results = transcript.events
          .where(
            (event) => event.kind == TextInputPresentationEventKind.results,
          )
          .last
          .results;
      expect(results?.component, 'TimezoneSelect');
      expect(
        results?.identityModel,
        QueryResultsIdentityModel.sourceStableChoice,
      );
      expect(results?.rows.single.reference, 105);
      final accepted = transcript.events.lastWhere(
        (event) =>
            event.kind == TextInputPresentationEventKind.candidateAccepted,
      );
      expect(accepted.reference, 105);
      expect(accepted.text, 'America/New York');
    });

    test('rich resize repaint uses centralized machinery', () async {
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 40, rows: 10),
      );

      Future<String> runResize() async {
        final input = StreamController<String>();
        final resized = StreamController<void>();
        final output = StringBuffer();
        final observer = _ResizeObserver(
          resized.stream,
          () => (columns: 32, rows: 8),
        );
        await TerminalSession.run(
          (session) async {
            final prompt = timezonePrompt(session);
            await pumpEventQueue();
            resized.add(null);
            await pumpEventQueue();
            input.add('US/Eastern\r\r');
            await input.close();
            await prompt;
          },
          source: ScriptedInput(
            input.stream,
            output,
            outputProfile: profile,
            resizeObserver: observer,
          ),
          mode: PromptMode.rich,
        );
        await resized.close();
        return output.toString();
      }

      final output = await runResize();
      expect(
        'America/New York'.allMatches(output).length,
        greaterThan(1),
        reason: 'the resize observation repaints through the shared renderer',
      );
    });

    test('linear modal help defers feedback until help is dismissed', () async {
      Future<String> runModal() async {
        final input = StreamController<String>();
        final output = StringBuffer();
        await TerminalSession.run(
          (session) async {
            final spinner = Spinner('Index')..start(session: session);
            final prompt = timezonePrompt(session);
            await Future<void>.delayed(Duration.zero);
            input.add('\x1bOP');
            await Future<void>.delayed(Duration.zero);
            spinner.update('reading cache');
            input.add('\x1bUS/Eastern\r105\r');
            await input.close();
            final result = await prompt;
            expect((result as Accepted<String>).value, 'America/New_York');
            spinner.finish(FeedbackOutcome.completed);
          },
          source: ScriptedInput(
            input.stream,
            output,
            outputProfile: const OutputProfile(),
          ),
          mode: PromptMode.linear,
        );
        return output.toString();
      }

      final output = await runModal();
      final help = output.indexOf('Help:');
      final dismissed = output.indexOf('Help dismissed.');
      final update = output.indexOf('Index: reading cache');
      final completed = output.indexOf('Index: completed');
      expect(help, isNonNegative);
      expect(dismissed, greaterThan(help));
      expect(update, greaterThan(dismissed));
      expect(completed, greaterThan(update));
    });

    test(
      'rich feedback coexistence repaints the timezone frame in session order',
      () async {
        Future<String> runRichFeedback() async {
          final input = StreamController<String>();
          final output = StringBuffer();
          final profile = OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          );
          await TerminalSession.run(
            (session) async {
              final spinner = Spinner('Index')..start(session: session);
              final prompt = timezonePrompt(session);
              await Future<void>.delayed(Duration.zero);
              input.add('US/Eastern\r');
              await Future<void>.delayed(Duration.zero);
              spinner.update('checking');
              input.add('\r');
              await input.close();
              final result = await prompt;
              expect((result as Accepted<String>).value, 'America/New_York');
              spinner.finish(FeedbackOutcome.completed);
            },
            source: ScriptedInput(input.stream, output, outputProfile: profile),
            mode: PromptMode.rich,
          );
          return output.toString();
        }

        final output = await runRichFeedback();
        expect(output, contains('America/New York'));
        expect(output, contains('[status] - Index: checking'));
        expect(
          output.indexOf('America/New York'),
          lessThan(output.indexOf('[status] - Index: checking')),
        );
      },
    );
  });
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._read);

  @override
  final Stream<void> notifications;

  @override
  final Duration fallbackInterval = const Duration(days: 1);

  final ({int columns, int rows})? Function() _read;

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
