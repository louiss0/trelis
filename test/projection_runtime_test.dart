import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/projection_text_input.dart';
import 'package:trelis/src/prompt_surface.dart';
import 'package:trelis/trelis.dart';

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <TextInputProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection as TextInputProjection);
  }
}

void main() {
  group('supplemental internal prompt-surface evidence: extended key vocabulary in behavior', () {
    test(
      'keys a component does not use are ignored without dropping validation',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.arrowUp),
          PromptKeyEvent(PromptSurfaceKey.arrowDown),
          PromptKeyEvent(PromptSurfaceKey.pageUp),
          PromptKeyEvent(PromptSurfaceKey.pageDown),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.backtab),
          PromptKeyEvent(PromptSurfaceKey.insert),
          PromptTextEvent('ok'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionTextInput(
          'Name',
          required: true,
        ).prompt(surface);

        expect((result as Accepted<String>).value, 'ok');
        // Validation is an event written once for the key that produced it,
        // matching the legacy editor: keys the behavior does not use neither
        // edit the draft nor re-write the validation message, and the
        // required-field validation still rejects a later empty submission.
        final validations = surface.projections
            .where((projection) => projection.validation != null)
            .toList();
        expect(
          validations,
          hasLength(1),
          reason: 'validation is written exactly once as an event',
        );
      },
    );

    test('modifier-bearing gesture events do not capture editing', () async {
      final surface = _FakeSurface(const [
        PromptGestureEvent(
          'A',
          modifiers: {PromptKeyModifier.control},
          provenance: PromptGestureProvenance.ambiguous,
        ),
        PromptTextEvent('ok'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionTextInput('Name').prompt(surface);

      expect((result as Accepted<String>).value, 'ok');
    });

    test(
      'fragmented unicode input resegments into grapheme clusters',
      () async {
        // A base letter and its combining mark arrive as separate fragmented
        // input events; editing operates on the joined cluster, not fragments.
        final surface = _FakeSurface(const [
          PromptTextEvent('e'),
          PromptTextEvent('́'),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptTextEvent('x'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionTextInput('Name').prompt(surface);

        // Backspace removed the whole resegmented cluster in one step.
        expect((result as Accepted<String>).value, 'x');
        final lengths = surface.projections.map(
          (projection) => projection.length,
        );
        expect(lengths, contains(1));
      },
    );

    test(
      'fragmented input keeps paste provenance across resegmentation',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('e', paste: true),
          PromptTextEvent('́'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionTextInput('Name').prompt(surface);

        expect((result as Accepted<String>).value, 'é');
        expect(surface.projections.last.containsPaste, isTrue);
      },
    );
  });

  group('public recipe evidence: session adapter decoding', () {
    test('fragmented paste frames reassemble across stream chunks', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.fromIterable(const [
            '\x1b',
            '[2',
            '00~pasted',
            '\x1b[2',
            '01~',
            '\r',
          ]),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'pasted');
    });

    test('fragmented arrow sequences do not corrupt typed text', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.fromIterable(const ['\x1b', '[A', 'ok', '\r']),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'ok');
    });

    test('vertical navigation keys reach behavior without editing', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value('\x1b[A\x1b[B\x1b[5~\x1b[6~\t\x1b[Zok\r'),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'ok');
    });
  });
}
