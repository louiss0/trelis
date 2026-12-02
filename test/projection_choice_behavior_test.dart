import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/projection_choice.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

final class _FakeSurface<T> implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <ChoiceProjection<T>>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection as ChoiceProjection<T>);
  }
}

const _letters = [
  (value: 'a', label: 'Alpha', disabledReason: null),
  (value: 'b', label: 'Beta', disabledReason: null),
  (value: 'c', label: 'Gamma', disabledReason: null),
];

void main() {
  group('supplemental internal prompt-surface evidence: projection choice behavior', () {
    test(
      'single choice consumes decoded vertical events without terminal facts',
      () async {
        final surface = _FakeSurface<String>(const [
          PromptKeyEvent(PromptSurfaceKey.arrowDown),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionSingleChoice<String>(
          'Pick',
          _letters,
          kind: ChoiceProjectionKind.select,
        ).prompt(surface);

        expect((result as Accepted<String>).value, 'b');
        expect(surface.projections.last.submission?.references, [2]);
        expect(surface.projections.last.submission?.accepted, isTrue);
        expect(
          surface.projections.any((projection) => projection.redrawFrame),
          isTrue,
        );
      },
    );

    test(
      'single choice preserves restriction validation and correction',
      () async {
        final surface = _FakeSurface<String>(const [
          PromptTextEvent('1'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptTextEvent('2'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);
        final result = await ProjectionSingleChoice<String>('Pick', [
          (value: 'a', label: 'Alpha', disabledReason: 'offline'),
          (value: 'b', label: 'Beta', disabledReason: null),
        ], kind: ChoiceProjectionKind.radio).prompt(surface);

        expect((result as Accepted<String>).value, 'b');
        expect(
          surface.projections.any(
            (projection) =>
                projection.validation?.value ==
                    'Unavailable: offline. Choose an enabled reference.' &&
                projection.submission?.accepted == false,
          ),
          isTrue,
        );
      },
    );

    test(
      'multi choice owns toggle, filter, bounds and review semantics',
      () async {
        final surface = _FakeSurface<String>(const [
          PromptTextEvent('/filter'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('Al'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('/select-visible'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('/done'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionMultiSelect<String>(
          'Pick',
          _letters,
          max: 1,
        ).prompt(surface);

        expect((result as Accepted<List<String>>).value, ['a']);
        final filtered = surface.projections.firstWhere(
          (projection) => projection.filter == 'Al' && projection.redrawFrame,
        );
        expect(filtered.visibleReferences, [1]);
        expect(
          surface.projections.any((projection) => projection.reviewRequested),
          isFalse,
        );
        expect(surface.projections.last.submission?.accepted, isTrue);
      },
    );

    test(
      'multi choice rich chords are decoded gestures rather than bytes',
      () async {
        final surface = _FakeSurface<String>(const [
          PromptGestureEvent('A', modifiers: {PromptKeyModifier.control}),
          PromptGestureEvent('R', modifiers: {PromptKeyModifier.control}),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionMultiSelect<String>(
          'Pick',
          _letters,
        ).prompt(surface);

        expect((result as Accepted<List<String>>).value, ['a', 'b', 'c']);
        expect(
          surface.projections.any((projection) => projection.reviewRequested),
          isTrue,
        );
        expect(surface.projections.last.submission?.references, [1, 2, 3]);
      },
    );

    test(
      'minimum validation is a submission attempt and preserves the draft',
      () async {
        final surface = _FakeSurface<String>(const [
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent(' '),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionMultiSelect<String>(
          'Pick',
          _letters,
          min: 1,
        ).prompt(surface);

        expect((result as Accepted<List<String>>).value, ['a']);
        expect(
          surface.projections.any(
            (projection) =>
                projection.validation?.value ==
                    'Minimum 1 selections required.' &&
                projection.submission?.accepted == false,
          ),
          isTrue,
        );
      },
    );

    test('paste provenance makes command-shaped entry literal data', () async {
      final surface = _FakeSurface<String>(const [
        PromptTextEvent('/cancel', paste: true),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptTextEvent('2'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionSingleChoice<String>(
        'Pick',
        _letters,
        kind: ChoiceProjectionKind.select,
      ).prompt(surface);

      expect((result as Accepted<String>).value, 'b');
      expect(
        surface.projections.any(
          (projection) =>
              projection.submission?.entry == '/cancel' &&
              projection.submission?.containsPaste == true &&
              projection.submission?.isLiteral == true,
        ),
        isTrue,
      );
    });

    test(
      'distinct cancellation interruption and input-end outcomes are preserved',
      () async {
        final cancelled = await ProjectionSingleChoice<String>(
          'Pick',
          _letters,
          kind: ChoiceProjectionKind.select,
        ).prompt(_FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]));
        expect(cancelled, isA<Cancelled<String>>());

        final interrupted =
            await ProjectionMultiSelect<String>('Pick', _letters).prompt(
              _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
            );
        expect(interrupted, isA<Interrupted<List<String>>>());

        final ended = await ProjectionSingleChoice<String>(
          'Pick',
          _letters,
          kind: ChoiceProjectionKind.select,
        ).prompt(_FakeSurface(const []));
        expect(ended, isA<InputEnded<String>>());
      },
    );

    test('constructor validation preserves the legacy choice contracts', () {
      final choices = [
        (value: 'a', label: 'Alpha', disabledReason: null),
        (value: 'b', label: 'Beta', disabledReason: 'offline'),
      ];

      expect(
        () => ProjectionSingleChoice<String>(
          'Pick',
          choices,
          kind: ChoiceProjectionKind.select,
          defaultValue: 'missing',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProjectionSingleChoice<String>('Pick', [
          choices.first,
          choices.first,
        ], kind: ChoiceProjectionKind.radio),
        throwsArgumentError,
      );
      expect(
        () => ProjectionMultiSelect<String>(
          'Pick',
          choices,
          defaultValues: const ['b'],
        ),
        throwsArgumentError,
      );
      expect(
        () => ProjectionMultiSelect<String>(
          'Pick',
          choices,
          defaultValues: const ['b'],
          allowDisabledDefaults: true,
        ),
        throwsArgumentError,
        reason:
            'without an explicit initial selection the fallback initial draft '
            'still cannot contain a disabled choice',
      );
      expect(
        () => ProjectionMultiSelect<String>(
          'Pick',
          choices,
          defaultValues: const ['b'],
          initialSelection: const [],
          allowDisabledDefaults: true,
        ),
        returnsNormally,
      );
      expect(
        () => ProjectionMultiSelect<String>(
          'Pick',
          choices,
          initialSelection: const ['b'],
          allowDisabledDefaults: true,
        ),
        throwsArgumentError,
      );
    });

    test('behavior and projection vocabulary do not import terminal ownership machinery', () {
      for (final path in [
        'lib/src/projection_choice.dart',
        'lib/src/prompt_surface.dart',
      ]) {
        final source = File(path).readAsStringSync();

        expect(source, isNot(contains('terminal_io.dart')), reason: path);
        expect(source, isNot(contains('text_input.dart')), reason: path);
        expect(source, isNot(contains('theme_session.dart')), reason: path);
        expect(source, isNot(contains('shared_terminal.dart')), reason: path);
        expect(source, isNot(contains('output_profile.dart')), reason: path);
      }
    });
  });
}
