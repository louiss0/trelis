import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/presentation.dart';
import 'package:trelis/src/prompt_surface.dart';
import 'package:trelis/src/testing/compat_api.dart';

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
        expect(help, contains('Help: TimezoneSelect query'));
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
    Future<PromptResult<String>> timezonePrompt(
      TerminalSession session, {
      required bool projection,
    }) {
      if (projection) {
        return promptProjectionTimezoneSelectWithSession(
          session,
          label: 'Zone',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        );
      }
      return TimezoneSelect(
        'Zone',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ).prompt(session: session);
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

    test('rich resize repaint is byte-parity with legacy through centralized machinery', () async {
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 40, rows: 10),
      );

      Future<String> runResize({required bool projection}) async {
        final input = StreamController<String>();
        final resized = StreamController<void>();
        final output = StringBuffer();
        final observer = _ResizeObserver(
          resized.stream,
          () => (columns: 32, rows: 8),
        );
        await TerminalSession.run(
          (session) async {
            final prompt = timezonePrompt(session, projection: projection);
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

      final legacy = await runResize(projection: false);
      final projection = await runResize(projection: true);
      expect(projection, legacy);
      expect(
        'America/New York'.allMatches(projection).length,
        greaterThan(1),
        reason: 'the resize observation repaints through the shared renderer',
      );
    });

    test(
      'linear modal help coordinates deferred feedback in legacy order',
      () async {
        Future<String> runModal({required bool projection}) async {
          final input = StreamController<String>();
          final output = StringBuffer();
          await TerminalSession.run(
            (session) async {
              final spinner = Spinner('Index')..start(session: session);
              final prompt = timezonePrompt(session, projection: projection);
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

        final legacy = await runModal(projection: false);
        final projection = await runModal(projection: true);
        expect(projection, legacy);
        expect(projection, contains('Index: reading cache'));
      },
    );

    test(
      'rich feedback coexistence repaints the timezone frame in legacy order',
      () async {
        Future<String> runRichFeedback({required bool projection}) async {
          final input = StreamController<String>();
          final output = StringBuffer();
          final profile = OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          );
          await TerminalSession.run(
            (session) async {
              final spinner = Spinner('Index')..start(session: session);
              final prompt = timezonePrompt(session, projection: projection);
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

        final legacy = await runRichFeedback(projection: false);
        final projection = await runRichFeedback(projection: true);
        expect(projection, legacy);
        expect(projection, contains('America/New York'));
        expect(projection, contains('[status] - Index: checking'));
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
