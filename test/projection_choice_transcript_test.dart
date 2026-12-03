import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show ChoiceProjectionKind;
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection choice transcript evidence', () {
    final choices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );

    Future<PromptResult<T>> runSingle<T>(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionSingleChoiceWithSession<T>(
        session,
        label: 'Pick',
        kind: ChoiceProjectionKind.select,
        choices: choices.cast<Choice<T>>(),
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value(input),
        StringBuffer(),
        transcript: transcript,
        outputProfile: outputProfile,
      ),
      mode: mode,
    );

    Future<PromptResult<List<String>>> runMulti(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
      int min = 0,
    }) => TerminalSession.run(
      (session) => promptProjectionMultiSelectWithSession<String>(
        session,
        label: 'Pick',
        choices: choices,
        min: min,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value(input),
        StringBuffer(),
        transcript: transcript,
        outputProfile: outputProfile,
      ),
      mode: mode,
    );

    test('records opening, submission attempts, validation and acceptance evidence', () async {
      final transcript = TextInputTranscript();
      final result = await runSingle<String>(
        '9\r\x7f2\r',
        transcript: transcript,
      );
      expect((result as Accepted<String>).value, 'b');
      expect(transcript.events.map((event) => event.kind), [
        TextInputPresentationEventKind.opened,
        TextInputPresentationEventKind.submitted,
        TextInputPresentationEventKind.validation,
        TextInputPresentationEventKind.submitted,
      ]);
      expect(transcript.events[1].text, '9');
      expect(transcript.events[3].text, '2');
    });

    test(
      'records literal paste provenance and current editable view',
      () async {
        final transcript = TextInputTranscript();
        await runSingle<String>(
          '\x1b[200~2\x1b[201~\r',
          transcript: transcript,
        );
        final submitted = transcript.events.firstWhere(
          (event) => event.kind == TextInputPresentationEventKind.submitted,
        );
        expect(submitted.text, '2');
        expect(submitted.isLiteral, isTrue);
        expect(submitted.containsPaste, isTrue);
        expect(transcript.currentView?.text, '2');
        expect(transcript.currentView?.containsPaste, isTrue);
      },
    );

    test('records help, cancellation, interruption and input end', () async {
      final helped = TextInputTranscript();
      await runSingle<String>('/help\r1\r', transcript: helped);
      expect(
        helped.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.help),
      );

      final cancelled = TextInputTranscript();
      expect(
        await runSingle<String>('/cancel\r', transcript: cancelled),
        isA<Cancelled<String>>(),
      );
      expect(
        cancelled.events.last.kind,
        TextInputPresentationEventKind.cancelled,
      );

      final interrupted = TextInputTranscript();
      expect(
        await runMulti('\x03', transcript: interrupted),
        isA<Interrupted<List<String>>>(),
      );
      expect(
        interrupted.events.last.kind,
        TextInputPresentationEventKind.interrupted,
      );

      final ended = TextInputTranscript();
      expect(
        await runMulti('', transcript: ended),
        isA<InputEnded<List<String>>>(),
      );
      expect(ended.events.last.kind, TextInputPresentationEventKind.inputEnded);
    });

    test(
      'records multi-select bounds validation and rich submission evidence',
      () async {
        final linear = TextInputTranscript();
        await runMulti('/done\r1\r/done\r', transcript: linear, min: 1);
        expect(
          linear.events.map((event) => event.kind),
          contains(TextInputPresentationEventKind.validation),
        );
        expect(
          linear.events
              .where(
                (event) =>
                    event.kind == TextInputPresentationEventKind.submitted,
              )
              .length,
          greaterThanOrEqualTo(2),
        );

        final rich = TextInputTranscript();
        final result = await runMulti(
          ' \r',
          transcript: rich,
          mode: PromptMode.rich,
          outputProfile: richProfile,
        );
        expect((result as Accepted<List<String>>).value, ['a']);
        expect(rich.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
        ]);
        expect(rich.currentView?.text, 'Alpha');
      },
    );
  });
}
