import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show BooleanProjectionKind;
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection boolean transcript evidence', () {
    Future<PromptResult<bool>> run(
      String input, {
      required TextInputTranscript transcript,
      BooleanProjectionKind kind = BooleanProjectionKind.confirm,
      bool initialValue = false,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionBooleanWithSession(
        session,
        label: 'Proceed',
        kind: kind,
        initialValue: initialValue,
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

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );

    test('records opening, submission and acceptance evidence', () async {
      final transcript = TextInputTranscript();
      final result = await run('yes\r', transcript: transcript);
      expect((result as Accepted<bool>).value, isTrue);
      expect(transcript.events.map((event) => event.kind), [
        TextInputPresentationEventKind.opened,
        TextInputPresentationEventKind.submitted,
      ]);
      final submitted = transcript.events.last;
      expect(submitted.text, 'yes');
      expect(submitted.isLiteral, isFalse);
      expect(transcript.currentView?.text, 'yes');
    });

    test(
      'records validation and repeated submission attempts distinctly',
      () async {
        final transcript = TextInputTranscript();
        await run('maybe\r\x7f\x7f\x7f\x7f\x7fno\r', transcript: transcript);
        expect(transcript.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
          TextInputPresentationEventKind.validation,
          TextInputPresentationEventKind.submitted,
        ]);
      },
    );

    test('records help, cancellation, interruption and input end', () async {
      final helped = TextInputTranscript();
      await run('/help\ry\r', transcript: helped);
      expect(
        helped.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.help),
      );

      final cancelled = TextInputTranscript();
      expect(
        await run('/cancel\r', transcript: cancelled),
        isA<Cancelled<bool>>(),
      );
      expect(
        cancelled.events.map((event) => event.kind).last,
        TextInputPresentationEventKind.cancelled,
      );

      final interrupted = TextInputTranscript();
      expect(
        await run('\x03', transcript: interrupted),
        isA<Interrupted<bool>>(),
      );
      expect(
        interrupted.events.map((event) => event.kind).last,
        TextInputPresentationEventKind.interrupted,
      );

      final ended = TextInputTranscript();
      expect(await run('', transcript: ended), isA<InputEnded<bool>>());
      expect(
        ended.events.map((event) => event.kind).last,
        TextInputPresentationEventKind.inputEnded,
      );
    });

    test('records literal paste provenance at submission', () async {
      final transcript = TextInputTranscript();
      await run('\x1b[200~no\x1b[201~\r', transcript: transcript);
      final submitted = transcript.events.firstWhere(
        (event) => event.kind == TextInputPresentationEventKind.submitted,
      );
      expect(submitted.text, 'no');
      expect(submitted.isLiteral, isTrue);
      expect(submitted.containsPaste, isTrue);
    });

    test('records rich draft state as the current view', () async {
      final transcript = TextInputTranscript();
      final result = await run(
        ' \r',
        transcript: transcript,
        kind: BooleanProjectionKind.toggle,
        mode: PromptMode.rich,
        outputProfile: richProfile,
      );
      expect((result as Accepted<bool>).value, isTrue);
      expect(transcript.events.map((event) => event.kind), [
        TextInputPresentationEventKind.opened,
        TextInputPresentationEventKind.submitted,
      ]);
      expect(transcript.currentView?.text, 'on');
    });
  });
}
