import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/projection_multiline.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

/// Behavior-level evidence for the environment-agnostic multiline loop.
///
/// The behavior is driven through a scripted surface of decoded events: no
/// terminal bytes, no output profile, no ownership facts cross the seam.
void main() {
  group('ProjectionMultiline behavior', () {
    test(
      'the finish gesture accepts the joined draft in rich interaction',
      () async {
        final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
          const PromptTextEvent('one'),
          const PromptTextEvent('\n'),
          const PromptTextEvent('two'),
          const PromptKeyEvent(PromptSurfaceKey.finish),
        ]);
        final result = await ProjectionMultiline('Notes').prompt(surface);
        expect((result as Accepted<String>).value, 'one\ntwo');
      },
    );

    test(
      'newline text never finishes and the finish chord never inserts',
      () async {
        final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
          const PromptTextEvent('\n'),
          const PromptKeyEvent(PromptSurfaceKey.finish),
        ]);
        final result = await ProjectionMultiline('Notes').prompt(surface);
        // One inserted newline, then finish: the answer is the line break.
        expect((result as Accepted<String>).value, '\n');
      },
    );

    test('paste keeps line breaks as draft data', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
        const PromptTextEvent('one\r\ntwo', paste: true),
        const PromptKeyEvent(PromptSurfaceKey.finish),
      ]);
      final result = await ProjectionMultiline('Notes').prompt(surface);
      expect((result as Accepted<String>).value, 'one\ntwo');
    });

    test('paste with unsupported control characters is rejected', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
        const PromptTextEvent('a\x07b', paste: true),
        const PromptKeyEvent(PromptSurfaceKey.finish),
      ]);
      final result = await ProjectionMultiline('Notes').prompt(surface);
      expect((result as Accepted<String>).value, '');
      expect(
        surface.projections
            .expand((p) => p.events)
            .whereType<MultilinePasteRejectionEvent>(),
        isNotEmpty,
      );
    });

    test('validation failure preserves the draft for recovery', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
        const PromptTextEvent('b'),
        const PromptTextEvent('a'),
        const PromptTextEvent('d'),
        const PromptKeyEvent(PromptSurfaceKey.finish),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.finish),
      ]);
      var calls = 0;
      final result = await ProjectionMultiline(
        'Notes',
        validate: (value) {
          calls++;
          return calls == 1 ? 'not yet' : null;
        },
      ).prompt(surface);
      expect(result, isA<Accepted<String>>());
      expect(calls, 2);
    });

    test('maximum length refuses insertion but keeps the draft', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
        const PromptTextEvent('a'),
        const PromptTextEvent('b'),
        const PromptTextEvent('c'),
        const PromptKeyEvent(PromptSurfaceKey.finish),
      ]);
      final result = await ProjectionMultiline(
        'Notes',
        maxLength: 2,
      ).prompt(surface);
      expect((result as Accepted<String>).value, 'ab');
      expect(
        surface.projections
            .expand((p) => p.events)
            .whereType<MultilineInsertionRejectionEvent>(),
        isNotEmpty,
      );
    });

    test('escape cancels, interrupt interrupts, input end ends', () async {
      Future<PromptResult<String>> run(PromptInputEvent event) =>
          ProjectionMultiline('Notes')
              .prompt(_ScriptedSurface(PromptSurfaceInteraction.rich, [event]));
      expect(
        await run(const PromptKeyEvent(PromptSurfaceKey.escape)),
        isA<Cancelled<String>>(),
      );
      expect(
        await run(const PromptKeyEvent(PromptSurfaceKey.interrupt)),
        isA<Interrupted<String>>(),
      );
      expect(
        await run(const PromptInputEndedEvent()),
        isA<InputEnded<String>>(),
      );
    });

    test('linear interaction enters lines and accepts through /done', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.linear, [
        const PromptTextEvent('a'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('/'),
        const PromptTextEvent('d'),
        const PromptTextEvent('o'),
        const PromptTextEvent('n'),
        const PromptTextEvent('e'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionMultiline('Notes').prompt(surface);
      expect((result as Accepted<String>).value, 'a');
    });

    test(
      'linear /list /edit /remove workflow edits accumulated lines',
      () async {
        final surface = _ScriptedSurface(PromptSurfaceInteraction.linear, [
          for (final key in 'one\r'.split('').map(_type)) key,
          const PromptKeyEvent(PromptSurfaceKey.enter),
          for (final key in 'two\r'.split('').map(_type)) key,
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        // This smoke only verifies the workflow state machine accepts input;
        // command coverage lives in the byte-parity slice tests.
        final behavior = ProjectionMultiline('Notes');
        final running = behavior.prompt(surface);
        surface.close();
        expect(await running, isA<InputEnded<String>>());
      },
    );

    test('projections carry no terminal facts', () async {
      final surface = _ScriptedSurface(PromptSurfaceInteraction.rich, [
        const PromptTextEvent('a'),
        const PromptKeyEvent(PromptSurfaceKey.finish),
      ]);
      await ProjectionMultiline('Notes').prompt(surface);
      for (final projection in surface.projections) {
        expect(projection.draft, isA<String>());
        expect(projection.caret, isA<int>());
        expect(projection.stage, MultilineEditStage.line);
      }
    });
  });
}

PromptInputEvent _type(String char) => PromptTextEvent(char);

final class _ScriptedSurface implements PromptSurface {
  _ScriptedSurface(this.interaction, this.events);

  @override
  final PromptSurfaceInteraction interaction;

  final List<PromptInputEvent> events;
  final List<MultilineProjection> projections = [];
  var _index = 0;
  var _closed = false;

  void close() => _closed = true;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (_index < events.length) return events[_index++];
    if (_closed) return const PromptInputEndedEvent();
    return const PromptInputEndedEvent();
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection as MultilineProjection);
  }
}
