import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection secret input transcript evidence', () {
    Future<PromptResult<String>> run(
      String input,
      TextInputTranscript transcript, {
      String initialValue = '',
      bool mask = false,
      bool required = false,
      String? Function(String)? validate,
      StringBuffer? output,
    }) => TerminalSession.run(
      (session) => promptProjectionSecretInputWithSession(
        session,
        label: 'Password',
        initialValue: initialValue,
        mask: mask,
        required: required,
        validate: validate,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value(input),
        output ?? StringBuffer(),
        transcript: transcript,
      ),
      mode: PromptMode.linear,
    );

    test(
      'records opening and submissions without disclosing the secret',
      () async {
        const canary = 'transcript-canary-73';
        final transcript = TextInputTranscript();

        final result = await run('$canary\rsubmit\r', transcript);

        expect((result as Accepted<String>).value, canary);
        expect(transcript.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
          TextInputPresentationEventKind.submitted,
        ]);
        // Submission evidence never carries the secret, literal status or
        // paste provenance for private entry.
        for (final event in transcript.events) {
          expect(event.text, isNot(canary));
        }
        expect(
          transcript.events
              .where(
                (event) =>
                    event.kind == TextInputPresentationEventKind.submitted,
              )
              .map((event) => event.text),
          everyElement(isNull),
        );
      },
    );

    test('the current view shape is the safe private marker', () async {
      const canary = 'view-canary-73';
      final transcript = TextInputTranscript();

      await run('$canary\rsubmit\r', transcript);

      expect(transcript.currentView?.text, '<private entry>');
      expect(transcript.currentView?.caret, 0);
      expect(transcript.currentView?.containsPaste, isFalse);
    });

    test('masking does not leak length into the transcript view', () async {
      final transcript = TextInputTranscript();

      await run('abcdef\rsubmit\r', transcript, mask: true);

      expect(transcript.currentView?.text, '<private entry>');
      expect(transcript.currentView?.caret, 0);
    });

    test(
      'records validation occurrences without the secret or caller message',
      () async {
        const canary = 'validation-canary-73';
        final transcript = TextInputTranscript();

        await run(
          'x\rsubmit\redit\ry\rsubmit\r',
          transcript,
          validate: (v) => v == 'xy' ? null : 'canary: $canary',
        );

        final kinds = transcript.events.map((event) => event.kind).toList();
        expect(kinds, contains(TextInputPresentationEventKind.validation));
        for (final event in transcript.events) {
          expect(event.text ?? '', isNot(contains(canary)));
        }
      },
    );

    test('records help occurrences', () async {
      final transcript = TextInputTranscript();

      await run('\x1bOP\x1bx\rsubmit\r', transcript);

      expect(
        transcript.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.help),
      );
    });

    test('records cancellation, interruption and input end', () async {
      final cancelled = TextInputTranscript();
      final resultCancel = await run('x\x1bz', cancelled);
      expect(resultCancel, isA<Cancelled<String>>());
      expect(
        cancelled.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.cancelled),
      );

      final interrupted = TextInputTranscript();
      final resultInterrupt = await run('x\x03', interrupted);
      expect(resultInterrupt, isA<Interrupted<String>>());
      expect(
        interrupted.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.interrupted),
      );

      final ended = TextInputTranscript();
      final resultEnd = await run('x', ended);
      expect(resultEnd, isA<InputEnded<String>>());
      expect(
        ended.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.inputEnded),
      );
    });

    test(
      'output and transcript never disclose the secret across the workflow',
      () async {
        const canary = 'workflow-canary-73';
        final transcript = TextInputTranscript();
        final output = StringBuffer();

        final result = await run(
          '$canary\x1bOP\x1b\redit\rx\rsubmit\r',
          transcript,
          initialValue: 'zzq',
          mask: true,
          output: output,
        );

        expect((result as Accepted<String>).value, 'zzq${canary}x');
        expect(output.toString(), isNot(contains(canary)));
        expect(output.toString(), isNot(contains('zzq')));
        for (final event in transcript.events) {
          expect(event.text ?? '', isNot(contains(canary)));
        }
      },
    );
  });
}
