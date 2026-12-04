import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection masked input transcript evidence', () {
    bool digit(String s) => '0123456789'.contains(s);
    final templates = [
      MaskTemplate('code', [
        MaskSlot('digit', digit),
        MaskLiteral('-'),
        MaskSlot('digit', digit),
      ]),
    ];

    Future<(PromptResult<MaskedValue>, TextInputTranscript)> run(
      String input, {
      PromptMode mode = PromptMode.linear,
      OutputProfile profile = const OutputProfile(),
    }) async {
      final transcript = TextInputTranscript();
      final result = await TerminalSession.run(
        (session) => promptProjectionMaskedInputWithSession(
          session,
          label: 'Code',
          templates: templates,
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          input.isEmpty ? const Stream<String>.empty() : Stream.value(input),
          StringBuffer(),
          outputProfile: profile,
          transcript: transcript,
        ),
        mode: mode,
      );
      return (result, transcript);
    }

    test('records opening, editable views, submission attempts, validation, paste provenance and help', () async {
      final (result, transcript) = await run(
        '/help\r/done\r9-x\r\x1b[200~1-2\x1b[201~\r/done\r',
      );

      expect(result, isA<Accepted<MaskedValue>>());
      expect(
        transcript.events.first.kind,
        TextInputPresentationEventKind.opened,
      );
      expect(
        transcript.events
            .where((event) => event.kind == TextInputPresentationEventKind.help)
            .length,
        greaterThanOrEqualTo(1),
      );
      expect(
        transcript.events.any(
          (event) => event.kind == TextInputPresentationEventKind.validation,
        ),
        isTrue,
      );
      final submissions = transcript.events
          .where(
            (event) => event.kind == TextInputPresentationEventKind.submitted,
          )
          .toList();
      expect(submissions.length, greaterThanOrEqualTo(2));
      expect(submissions.first.text, '9-x');
      final pasted = submissions.firstWhere((event) => event.containsPaste);
      expect(pasted.text, '1-2');
      expect(pasted.isLiteral, isTrue);
      expect(transcript.currentView, isNotNull);
    });

    test('records rich component help', () async {
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      final (_, transcript) = await run(
        '\x1bOP\x1b12\r',
        mode: PromptMode.rich,
        profile: profile,
      );
      expect(
        transcript.events.any(
          (event) => event.kind == TextInputPresentationEventKind.help,
        ),
        isTrue,
      );
    });

    test(
      'rich slot paste provenance reaches the current editable view',
      () async {
        final profile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        );
        final (result, transcript) = await run(
          '\x1b[200~1-2\x1b[201~\r',
          mode: PromptMode.rich,
          profile: profile,
        );
        expect(result, isA<Accepted<MaskedValue>>());
        expect(transcript.currentView?.containsPaste, isTrue);
      },
    );

    test('records cancellation, interruption and input end', () async {
      for (final (input, kind) in [
        ('/cancel\r', TextInputPresentationEventKind.cancelled),
        ('\x03', TextInputPresentationEventKind.interrupted),
        ('', TextInputPresentationEventKind.inputEnded),
      ]) {
        final (_, transcript) = await run(input);
        expect(transcript.events.last.kind, kind);
      }
    });
  });
}
