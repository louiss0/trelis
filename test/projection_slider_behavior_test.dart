import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/projection_slider.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <PresentationProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

void main() {
  group('ProjectionSlider behavior', () {
    test(
      'uses logical adjustment while preserving exact decimal spelling',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.arrowRight),
          PromptKeyEvent(PromptSurfaceKey.pageUp),
          PromptKeyEvent(PromptSurfaceKey.pageDown),
          PromptKeyEvent(PromptSurfaceKey.home),
          PromptKeyEvent(PromptSurfaceKey.end),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionSlider(
          'Volume',
          minimum: '0',
          maximum: '1',
          step: '0.2',
          initialValue: '0.4',
        ).prompt(surface);

        expect((result as Accepted<String>).value, '0.6');
        final projections = surface.projections.cast<SliderProjection>();
        expect(projections.first.minimum, '0');
        expect(projections.first.maximum, '1');
        expect(projections.first.step, '0.2');
        expect(projections.map((p) => p.value), contains('0.6'));
      },
    );

    test('adjustment refuses boundary crossings without clipping', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.arrowRight),
        PromptKeyEvent(PromptSurfaceKey.arrowRight),
        PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionSlider(
        'Volume',
        minimum: '0',
        maximum: '1',
        step: '0.2',
        initialValue: '0.8',
      ).prompt(surface);

      expect((result as Accepted<String>).value, '0.8');
      expect(
        surface.projections.cast<SliderProjection>().map((p) => p.value),
        contains('1.0'),
      );
      expect(
        surface.projections.cast<SliderProjection>().map((p) => p.value),
        isNot(contains('1.2')),
      );
    });

    test(
      'rich text editing uses caret keys and escape only leaves the editor',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('9'),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionSlider(
          'S',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialValue: '2',
        ).prompt(surface);

        expect((result as Accepted<String>).value, '2');
        expect(
          surface.projections.cast<SliderProjection>().any(
            (projection) => projection.editor != null,
          ),
          isTrue,
        );
      },
    );

    test('rich editor arrows move the caret rather than adjust', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptTextEvent('3'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionSlider(
        'S',
        minimum: '0',
        maximum: '99',
        step: '1',
        initialValue: '12',
      ).prompt(surface);

      expect((result as Accepted<String>).value, '32');
    });

    test('linear command help and cancellation keep legacy outcomes', () async {
      final helped = _FakeSurface(const [
        PromptTextEvent('/help'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptTextEvent('/cancel'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionSlider(
        'Level',
        minimum: '0',
        maximum: '1',
        step: '0.1',
        precision: 1,
        units: 'dB',
      ).prompt(helped);

      expect(result, isA<Cancelled<String>>());
      expect(
        helped.projections.cast<SliderProjection>().any(
          (projection) =>
              projection.help != null &&
              projection.help!
                  .map((line) => line.value)
                  .join()
                  .contains('units dB') &&
              !projection.helpActive,
        ),
        isTrue,
      );
    });

    test(
      'cancellation interruption EOF and help are distinct logical outcomes',
      () async {
        final cancelled = await ProjectionSlider(
          'S',
          minimum: '0',
          maximum: '2',
          step: '1',
        ).prompt(_FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]));
        final interrupted =
            await ProjectionSlider(
              'S',
              minimum: '0',
              maximum: '2',
              step: '1',
            ).prompt(
              _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
            );
        final ended = await ProjectionSlider(
          'S',
          minimum: '0',
          maximum: '2',
          step: '1',
        ).prompt(_FakeSurface(const [PromptInputEndedEvent()]));

        expect(cancelled, isA<Cancelled<String>>());
        expect(interrupted, isA<Interrupted<String>>());
        expect(ended, isA<InputEnded<String>>());

        final help = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.help),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.escape),
        ]);
        expect(
          await ProjectionSlider(
            'S',
            minimum: '0',
            maximum: '2',
            step: '1',
          ).prompt(help),
          isA<Cancelled<String>>(),
        );
        expect(
          help.projections.cast<SliderProjection>().any((p) => p.helpActive),
          isTrue,
        );
      },
    );

    test('linear initial value submits with its exact spelling', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionSlider(
        'Volume',
        minimum: '0',
        maximum: '1',
        step: '0.2',
        initialValue: '0.40',
        precision: 2,
      ).prompt(surface);

      expect((result as Accepted<String>).value, '0.40');
    });

    test(
      'boundary editor keys move the caret and paging keys are consumed',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.home),
          PromptKeyEvent(PromptSurfaceKey.delete),
          PromptTextEvent('3'),
          PromptKeyEvent(PromptSurfaceKey.pageUp),
          PromptKeyEvent(PromptSurfaceKey.pageDown),
          PromptKeyEvent(PromptSurfaceKey.end),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionSlider(
          'S',
          minimum: '0',
          maximum: '99',
          step: '1',
          initialValue: '12',
        ).prompt(surface);

        expect((result as Accepted<String>).value, '32');
      },
    );

    test(
      'exact decimal arithmetic avoids binary rounding across zero',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.arrowRight),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionSlider(
          'Offset',
          minimum: '-1',
          maximum: '1',
          step: '0.2',
          initialValue: '-0.2',
        ).prompt(surface);

        expect((result as Accepted<String>).value, '0.0');
      },
    );

    test('input failure propagates as the original failure', () async {
      final error = StateError('scripted input failed');
      await expectLater(
        ProjectionSlider('S', minimum: '0', maximum: '2', step: '1').prompt(
          _FakeSurface([PromptInputFailureEvent(error, StackTrace.current)]),
        ),
        throwsA(same(error)),
      );
      await expectLater(
        ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '2',
          step: '1',
        ).prompt(
          _FakeSurface([PromptInputFailureEvent(error, StackTrace.current)]),
        ),
        throwsA(same(error)),
      );
    });

    test('configuration and precision reject rounding', () {
      expect(
        () => ProjectionSlider(
          'Volume',
          minimum: '0',
          maximum: '1',
          step: '0.2',
          initialValue: '0.3',
        ),
        throwsArgumentError,
      );
      final slider = ProjectionSlider(
        'Volume',
        minimum: '0',
        maximum: '1',
        step: '0.2',
        precision: 1,
      );
      expect(slider.validateValue('0.10'), isNotNull);
      expect(slider.validateValue('0.2'), isNull);
    });
  });

  group('ProjectionRangeSlider behavior', () {
    test(
      'linear inverted endpoints remain editable without swapping roles',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('8'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('2'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptTextEvent('1'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
        ).prompt(surface);

        expect((result as Accepted<(String, String)>).value, ('1', '2'));
        expect(
          surface.projections.cast<RangeSliderProjection>().any(
            (p) => p.validation?.value.contains('must remain ordered') == true,
          ),
          isTrue,
        );
      },
    );

    test('rich adjustment respects minimum gap and endpoint roles', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.arrowRight),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.arrowRight),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.tab),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionRangeSlider(
        'Window',
        minimum: '0',
        maximum: '10',
        step: '1',
        minimumGap: '2',
        initialLower: '3',
        initialUpper: '5',
      ).prompt(surface);

      expect((result as Accepted<(String, String)>).value, ('3', '6'));
      final projections = surface.projections.cast<RangeSliderProjection>();
      expect(projections.first.minimumGap, '2');
      expect(projections.map((p) => (p.lower, p.upper)), contains(('3', '6')));
    });

    test('linear initial endpoints submit unchanged through review', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionRangeSlider(
        'R',
        minimum: '0',
        maximum: '10',
        step: '1',
        minimumGap: '2',
        initialLower: '3.0',
        initialUpper: '5.0',
        precision: 1,
      ).prompt(surface);

      expect((result as Accepted<(String, String)>).value, ('3.0', '5.0'));
    });

    test(
      'incomplete or empty endpoints remain drafts rather than submit',
      () async {
        final emptyRich = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.tab),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final emptyResult = await ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
        ).prompt(emptyRich);

        expect(emptyResult, isA<InputEnded<(String, String)>>());
        expect(
          emptyRich.projections.cast<RangeSliderProjection>().any(
            (projection) =>
                projection.validation?.value.startsWith('Lower:') == true,
          ),
          isTrue,
        );

        final partialLinear = _FakeSurface(const [
          PromptTextEvent('3'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);
        final partialResult = await ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
        ).prompt(partialLinear);

        expect(partialResult, isA<InputEnded<(String, String)>>());
        expect(
          partialLinear.projections
              .cast<RangeSliderProjection>()
              .last
              .editor
              ?.endpoint,
          SliderEditorEndpoint.upper,
        );
      },
    );

    test(
      'cancellation interruption EOF and help are distinct logical outcomes',
      () async {
        ProjectionRangeSlider component() =>
            ProjectionRangeSlider('R', minimum: '0', maximum: '2', step: '1');

        final cancelled = await component().prompt(
          _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]),
        );
        final interrupted = await component().prompt(
          _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
        );
        final ended = await component().prompt(
          _FakeSurface(const [PromptInputEndedEvent()]),
        );

        expect(cancelled, isA<Cancelled<(String, String)>>());
        expect(interrupted, isA<Interrupted<(String, String)>>());
        expect(ended, isA<InputEnded<(String, String)>>());

        final help = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.help),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.escape),
        ]);
        expect(
          await component().prompt(help),
          isA<Cancelled<(String, String)>>(),
        );
        expect(
          help.projections.cast<RangeSliderProjection>().any(
            (p) => p.helpActive,
          ),
          isTrue,
        );
      },
    );

    test('pair validation preserves grid precision and gap exactly', () {
      final range = ProjectionRangeSlider(
        'Window',
        minimum: '0',
        maximum: '1',
        step: '0.1',
        minimumGap: '0.2',
        precision: 1,
        units: 'Hz',
      );
      expect(range.validatePair('0.2', '0.4'), isNull);
      expect(range.validatePair('0.2', '0.3'), isNotNull);
      expect(range.validatePair('0.20', '0.4'), isNotNull);
      expect(
        () => ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
          minimumGap: '-1',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialLower: '5',
          initialUpper: '4',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProjectionRangeSlider(
          'R',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialLower: '2',
        ),
        throwsArgumentError,
      );
    });
  });

  test('slider behavior and projections do not import terminal ownership machinery', () {
    for (final path in [
      'lib/src/projection_slider.dart',
      'lib/src/prompt_surface.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('terminal_io.dart')), reason: path);
      expect(source, isNot(contains('text_input.dart')), reason: path);
      expect(source, isNot(contains('theme_session.dart')), reason: path);
      expect(source, isNot(contains('shared_terminal.dart')), reason: path);
    }
  });
}
