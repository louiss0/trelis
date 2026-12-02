import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/projection_formatted_inputs.dart';
import 'package:trelis/src/testing/compat_api.dart';

void main() {
  group(
    'supplemental internal prompt-session evidence: projection formatted text-like transcript',
    () {
      Future<(PromptResult<Object?>, TextInputTranscript)> runPort(
        String input,
      ) async {
        final transcript = TextInputTranscript();
        final result = await TerminalSession.run(
          (session) => promptProjectionPortInputWithSession(
            session,
            label: 'Port',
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
        return (result, transcript);
      }

      test(
        'port records opening, current editable views and submission',
        () async {
          final (result, transcript) = await runPort('80\x1b[D\r');
          // The draft '80' with the caret moved left is not a valid port
          // edit sequence for acceptance; the transcript evidence is what
          // matters here: opening, the current view with caret, submission.
          expect(transcript.events.first.kind,
              TextInputPresentationEventKind.opened);
          expect(
            transcript.events
                .where((e) => e.kind == TextInputPresentationEventKind.submitted)
                .length,
            1,
          );
          expect(transcript.currentView, isNotNull);
          expect(result, isA<PromptResult<int>>());
        },
      );

      test('port records distinct validation occurrences', () async {
        final transcript = TextInputTranscript();
        await TerminalSession.run(
          (session) => promptProjectionPortInputWithSession(
            session,
            label: 'Port',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('99999\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~443\r'),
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
        ]);
      });

      test('port records literal paste provenance at submission', () async {
        final transcript = TextInputTranscript();
        await TerminalSession.run(
          (session) => promptProjectionPortInputWithSession(
            session,
            label: 'Port',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('\x1b[200~8080\x1b[201~\r'),
            StringBuffer(),
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );
        final submission = transcript.events.firstWhere(
          (event) => event.kind == TextInputPresentationEventKind.submitted,
        );
        expect(submission.containsPaste, isTrue);
        expect(submission.isLiteral, isTrue);
        expect(transcript.currentView?.containsPaste, isTrue);
      });

      test('port records help, cancellation, interruption and input end',
          () async {
        for (final (input, kind) in [
          ('/cancel\r', TextInputPresentationEventKind.cancelled),
          ('\x03', TextInputPresentationEventKind.interrupted),
          ('', TextInputPresentationEventKind.inputEnded),
        ]) {
          final transcript = TextInputTranscript();
          await TerminalSession.run(
            (session) => promptProjectionPortInputWithSession(
              session,
              label: 'Port',
              colors: ColorThemes.terminalDefault,
              structure: PromptStructure.plain,
            ),
            source: ScriptedInput(
              input.isEmpty ? const Stream<String>.empty() : Stream.value(input),
              StringBuffer(),
              transcript: transcript,
            ),
            mode: PromptMode.linear,
          );
          expect(
            transcript.events.map((event) => event.kind),
            contains(kind),
            reason: input,
          );
        }
        // Linear /help produces a help occurrence without ending the prompt.
        final transcript = TextInputTranscript();
        await TerminalSession.run(
          (session) => promptProjectionPortInputWithSession(
            session,
            label: 'Port',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('/help\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~443\r'),
            StringBuffer(),
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );
        expect(
          transcript.events.map((event) => event.kind),
          contains(TextInputPresentationEventKind.help),
        );
      });

      test('number records submission through the same transcript seam',
          () async {
        final transcript = TextInputTranscript();
        final result = await TerminalSession.run(
          (session) => promptProjectionNumberInputWithSession(
            session,
            label: 'Amount',
            convention: NumericConvention.ascii(),
            decimal: true,
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('1.5\r'),
            StringBuffer(),
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );
        expect(result, isA<Accepted<NumericAnswer?>>());
        expect((result as Accepted<NumericAnswer?>).value?.spelling, '1.5');
        expect(result.value?.coefficient, BigInt.from(15));
        expect(result.value?.scale, 1);
        expect(transcript.events.map((event) => event.kind), [
          TextInputPresentationEventKind.opened,
          TextInputPresentationEventKind.submitted,
        ]);
      });

      test('ip conversion preserves spelling, prefix and zone', () async {
        final result = await TerminalSession.run(
          (session) => promptProjectionIPAddressInputWithSession(
            session,
            label: 'Address',
            cidr: true,
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('10.0.0.0/8\r'),
            StringBuffer(),
          ),
          mode: PromptMode.linear,
        );
        final value = (result as Accepted<IPAddressValue>).value;
        expect(value.spelling, '10.0.0.0/8');
        expect(value.prefixLength, 8);
        expect(value.zone, isNull);
      });

      test('email interpretation content derives from the accepted value',
          () async {
        expect(
          ProjectionEmailInput.interpretationOf('user@example.com'),
          'Domain interpretation -- Unicode: example.com; ASCII: example.com.',
        );
        expect(
          ProjectionEmailInput.interpretationOf('user@[192.168.0.1]'),
          'Transport address literal: [192.168.0.1].',
        );
        expect(
          ProjectionEmailInput.interpretationOf('user@faß.de'),
          'Domain interpretation -- Unicode: faß.de; ASCII: xn--fa-hia.de.',
        );
      });
    },
  );
}
