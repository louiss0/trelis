import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection Multiline transcript evidence', () {
    test(
      'records opening, submission, and the current editable view',
      () async {
        final transcript = TextInputTranscript();

        final result = await TerminalSession.run(
          (session) => promptProjectionMultilineWithSession(
            session,
            label: 'Notes',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('one\rtwo\r/done\r'),
            StringBuffer(),
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );

        expect((result as Accepted<String>).value, 'one\ntwo');
        expect(transcript.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
          TextInputPresentationEventKind.submitted,
          TextInputPresentationEventKind.submitted,
        ]);
        expect(transcript.currentView, isNotNull);
      },
    );

    test('records validation occurrences for refused finishes', () async {
      final transcript = TextInputTranscript();

      await TerminalSession.run(
        (session) => promptProjectionMultilineWithSession(
          session,
          label: 'Notes',
          validate: (value) => value.contains('good') ? null : 'not good',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('bad\r/done\rgood\r/done\r'),
          StringBuffer(),
          transcript: transcript,
        ),
        mode: PromptMode.linear,
      );

      expect(transcript.events.map((event) => event.kind), [
        TextInputPresentationEventKind.opened,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.validation,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.submitted,
      ]);
    });

    test('records help, cancellation, interruption, and input end', () async {
      Future<List<TextInputPresentationEventKind>> run(String input) async {
        final transcript = TextInputTranscript();
        await TerminalSession.run(
          (session) => promptProjectionMultilineWithSession(
            session,
            label: 'Notes',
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

      expect(await run('/help\r/done\r'), [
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
    });

    test('records paste provenance on submission', () async {
      final transcript = TextInputTranscript();

      await TerminalSession.run(
        (session) => promptProjectionMultilineWithSession(
          session,
          label: 'Notes',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('\x1b[200~one\ntwo\x1b[201~\r/done\r'),
          StringBuffer(),
          transcript: transcript,
        ),
        mode: PromptMode.linear,
      );

      final submissions = transcript.events
          .where(
            (event) => event.kind == TextInputPresentationEventKind.submitted,
          )
          .toList();
      expect(submissions, isNotEmpty);
      expect(submissions.first.containsPaste, isTrue);
    });
  });
}
