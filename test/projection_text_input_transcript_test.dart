import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('supplemental internal prompt-session evidence: projection TextInput transcript', () {
    test(
      'records opening, submission, and the current editable view',
      () async {
        final transcript = TextInputTranscript();
        final output = StringBuffer();

        final result = await TerminalSession.run(
          (session) => promptProjectionTextInputWithSession(
            session,
            label: 'Name',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('ab\x1b[D\r'),
            output,
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );

        expect((result as Accepted<String>).value, 'ab');
        expect(transcript.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
        ]);
        expect(transcript.currentView?.text, 'ab');
        expect(transcript.currentView?.caret, 1);
      },
    );

    test('records distinct submission validation occurrences', () async {
      final transcript = TextInputTranscript();

      await TerminalSession.run(
        (session) => promptProjectionTextInputWithSession(
          session,
          label: 'Name',
          validate: (value) => value == 'abc' ? null : 'Enter abc',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('a\rb\rc\r'),
          StringBuffer(),
          transcript: transcript,
        ),
        mode: PromptMode.linear,
      );

      expect(transcript.events.map((event) => event.kind), [
        TextInputPresentationEventKind.opened,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.validation,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.validation,
        TextInputPresentationEventKind.submitted,
      ]);
    });

    test('records literal paste provenance at submission', () async {
      final transcript = TextInputTranscript();

      await TerminalSession.run(
        (session) => promptProjectionTextInputWithSession(
          session,
          label: 'Name',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('\x1b[200~/cancel\x1b[201~\r'),
          StringBuffer(),
          transcript: transcript,
        ),
        mode: PromptMode.linear,
      );

      final submission = transcript.events.last;
      expect(submission.kind, TextInputPresentationEventKind.submitted);
      expect(submission.text, '/cancel');
      expect(submission.isLiteral, isTrue);
      expect(submission.containsPaste, isTrue);
    });

    test(
      'records help, cancellation, interruption, and input end outcomes',
      () async {
        Future<List<TextInputPresentationEventKind>> run(String input) async {
          final transcript = TextInputTranscript();
          await TerminalSession.run(
            (session) => promptProjectionTextInputWithSession(
              session,
              label: 'Name',
              colors: ColorThemes.terminalDefault,
              structure: PromptStructure.plain,
            ),
            source: ScriptedInput(
              Stream.value(input),
              StringBuffer(),
              transcript: transcript,
            ),
            mode: PromptMode.linear,
          );
          return transcript.events.map((event) => event.kind).toList();
        }

        expect(await run('\x1bOP\x1babc\r'), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.help,
          TextInputPresentationEventKind.submitted,
        ]);
        expect(await run('/help\rabc\r'), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.help,
          TextInputPresentationEventKind.submitted,
        ]);
        expect(await run('\x1bx'), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.cancelled,
        ]);
        expect(await run('\x03'), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.interrupted,
        ]);
        expect(await run(''), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.inputEnded,
        ]);
      },
    );
  });
}
