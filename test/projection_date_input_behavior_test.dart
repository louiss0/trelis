import 'package:characters/characters.dart';
import 'package:test/test.dart';
import 'package:trelis/src/date_value.dart';
import 'package:trelis/src/projection_date_input.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <DateInputProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection as DateInputProjection);
  }
}

List<PromptInputEvent> typed(String input) => [
  for (final character in input.characters)
    character == '\r'
        ? const PromptKeyEvent(PromptSurfaceKey.enter)
        : PromptTextEvent(character),
];

ProjectionDateInput behavior() => ProjectionDateInput(
  'Date',
  order: DateFieldOrder.dayMonthYear,
  calendar: DateCalendar.gregorian,
  digits: DateDigits.ascii,
);

void main() {
  group('supplemental internal prompt-surface evidence: ProjectionDateInput behavior', () {
    test(
      'rich decoded events advance typed segment and review projections',
      () async {
        final surface = _FakeSurface([
          ...typed('29'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('2'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('2024'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptKeyEvent(PromptSurfaceKey.tab),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await behavior().prompt(surface);

        expect((result as Accepted<CivilDate>).value.year, 2024);
        expect(surface.projections.first.stage, DateInputStage.entry);
        expect(surface.projections.first.focusLabel, 'day');
        final reviewOpening = surface.projections.firstWhere(
          (projection) => projection.stage == DateInputStage.review,
        );
        expect(reviewOpening.calendarState.isoDate, '2024-02-29');
        expect(reviewOpening.reviewAction, DateInputReviewAction.edit);
        expect(surface.projections.last.submission?.value, '29/2/2024');
        expect(
          surface.projections.last.reviewAction,
          DateInputReviewAction.submit,
        );
      },
    );

    test(
      'linear validation recovery preserves the retained draft in projections',
      () async {
        final surface = _FakeSurface([
          ...typed('31/2/2024'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          for (var i = 0; i < 10; i++)
            const PromptKeyEvent(PromptSurfaceKey.backspace),
          ...typed('29/2/2024'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('/submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await behavior().prompt(surface);

        expect((result as Accepted<CivilDate>).value.day, 29);
        final failure = surface.projections.firstWhere(
          (projection) => projection.validation != null,
        );
        expect(failure.draftText, '31/2/2024');
        expect(
          failure.validation!.value,
          contains('Correct the retained draft.'),
        );
        expect(failure.submission?.value, '31/2/2024');
      },
    );

    test('pasted review commands remain literal submission evidence', () async {
      final surface = _FakeSurface([
        ...typed('29/2/2024'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('/submit', paste: true),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        // The first Escape returns to entry; the second cancels.
        const PromptKeyEvent(PromptSurfaceKey.escape),
        const PromptKeyEvent(PromptSurfaceKey.escape),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await behavior().prompt(surface);

      expect(result, isA<Cancelled<CivilDate>>());
      final literal = surface.projections.firstWhere(
        (projection) => projection.submission?.containsPaste == true,
      );
      expect(literal.submission?.value, '/submit');
      expect(literal.submission?.isLiteral, isTrue);
      expect(
        literal.validation?.value,
        'Use /submit, or press Escape to return.',
      );
    });

    test(
      'rich submissions retain paste provenance across segment focus movement',
      () async {
        final surface = _FakeSurface([
          const PromptTextEvent('29', paste: true),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('2'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('2024'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          ...typed('/submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await behavior().prompt(surface);

        expect(result, isA<Accepted<CivilDate>>());
        expect(surface.projections.last.submission?.containsPaste, isTrue);
      },
    );

    test(
      'decoded Ctrl+B gestures move rich focus without terminal bytes',
      () async {
        final surface = _FakeSurface([
          ...typed('29'),
          const PromptKeyEvent(PromptSurfaceKey.tab),
          const PromptGestureEvent('B', modifiers: {PromptKeyModifier.control}),
        ]);

        await behavior().prompt(surface);

        expect(surface.projections.last.stage, DateInputStage.entry);
        expect(surface.projections.last.focusLabel, 'day');
        expect(surface.projections.last.draftText, '29//');
      },
    );

    test(
      'escape, interruption and input end keep their typed results',
      () async {
        final cancelled = await behavior().prompt(
          _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]),
        );
        final interrupted = await behavior().prompt(
          _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
        );
        final ended = await behavior().prompt(_FakeSurface(const []));

        expect(cancelled, isA<Cancelled<CivilDate>>());
        expect(interrupted, isA<Interrupted<CivilDate>>());
        expect(ended, isA<InputEnded<CivilDate>>());
      },
    );
  });
}
