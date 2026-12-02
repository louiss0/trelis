import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/projection_text_input.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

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

String _text(TextInputProjection projection) =>
    projection.editable.beforeCaret.value +
    projection.editable.afterCaret.value;

void main() {
  group('supplemental internal prompt-surface evidence: ProjectionTextInput behavior', () {
    test('edits printable input at the caret', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('a'),
        PromptTextEvent('c'),
        PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        PromptTextEvent('b'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionTextInput('Name').prompt(surface);

      expect((result as Accepted<String>).value, 'abc');
      expect(_text(surface.projections.last), 'abc');
      expect(surface.projections.last.caret, 2);
    });

    test('preserves the draft through validation recovery', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('bad'),
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.backspace),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionTextInput(
        'Name',
        validate: (value) => value == 'ba' ? null : 'not ok',
      ).prompt(surface);

      expect((result as Accepted<String>).value, 'ba');
      expect(
        surface.projections.any(
          (projection) =>
              projection.validation?.value == 'not ok' &&
              _text(projection) == 'bad',
        ),
        isTrue,
      );
    });

    test(
      'treats a backslash-quoted command as literal text in linear mode',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent(r'\/cancel'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionTextInput('Name').prompt(surface);

        expect((result as Accepted<String>).value, '/cancel');
      },
    );

    test(
      'linear command help is transient and does not capture editing',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('/help'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptTextEvent('ok'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionTextInput('Name').prompt(surface);

        expect((result as Accepted<String>).value, 'ok');
        expect(
          surface.projections.any(
            (projection) => projection.help != null && !projection.helpActive,
          ),
          isTrue,
        );
      },
    );

    test(
      'linear command prefixes are exempt from the answer length limit',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('/help'),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionTextInput(
          'Name',
          maxLength: 2,
        ).prompt(surface);

        expect(result, isA<InputEnded<String>>());
        expect(_text(surface.projections.last), '/help');
      },
    );

    test('identified paste makes command-shaped text literal', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('/cancel', paste: true),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionTextInput('Name').prompt(surface);

      expect((result as Accepted<String>).value, '/cancel');
      expect(surface.projections.last.containsPaste, isTrue);
    });

    test('rejects control characters in identified paste', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('keep'),
        PromptTextEvent('bad\ntext', paste: true),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionTextInput('Name').prompt(surface);

      expect((result as Accepted<String>).value, 'keep');
      expect(
        surface.projections.any(
          (projection) =>
              projection.validation?.value ==
              'Paste rejected: single-line printable text only.',
        ),
        isTrue,
      );
    });

    test('behavior and surface do not import terminal ownership or session machinery', () {
      for (final path in [
        'lib/src/projection_text_input.dart',
        'lib/src/prompt_surface.dart',
      ]) {
        final source = File(path).readAsStringSync();

        expect(source, isNot(contains('terminal_io.dart')), reason: path);
        expect(source, isNot(contains('text_input.dart')), reason: path);
        expect(source, isNot(contains('theme_session.dart')), reason: path);
        expect(source, isNot(contains('shared_terminal.dart')), reason: path);
      }
    });
  });
}
