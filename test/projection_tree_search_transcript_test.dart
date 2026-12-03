import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/presentation.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection tree/search transcript evidence', () {
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );

    List<TreeNode<String>> nodes() => [
      TreeNode(
        'branch',
        'Branch',
        children: [TreeNode('child', 'Child')],
        selectable: true,
      ),
      TreeNode('blocked', 'Blocked', disabledReason: 'offline'),
    ];

    final orderChoices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];

    final searchChoices = [
      Choice('a', 'Apple', disabledReason: 'offline'),
      Choice('b', 'Banana'),
    ];

    Future<PromptResult<T>> runTree<T>(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionTreeSelectWithSession<T>(
        session,
        label: 'Pick',
        nodes: nodes().cast<TreeNode<T>>(),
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

    Future<PromptResult<List<String>>> runOrder(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionOrderWithSession<String>(
        session,
        label: 'Order',
        choices: orderChoices,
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

    Future<PromptResult<String>> runSearch(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionSearchWithSession<String>(
        session,
        label: 'Fruit',
        choices: searchChoices,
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

    Future<PromptResult<String>> runAutocomplete(
      String input, {
      required TextInputTranscript transcript,
      PromptMode mode = PromptMode.linear,
      OutputProfile outputProfile = const OutputProfile(),
    }) => TerminalSession.run(
      (session) => promptProjectionAutocompleteWithSession(
        session,
        label: 'Name',
        suggestions: (_) => ['Ada', 'Grace'],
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

    test('tree records opening, submission attempts with source-stable references and acceptance', () async {
      final transcript = TextInputTranscript();
      final result = await runTree<String>(
        '/choose\r3\r/choose\r1\r',
        transcript: transcript,
      );
      expect((result as Accepted<String>).value, 'branch');
      final kinds = transcript.events.map((event) => event.kind).toList();
      expect(kinds.first, TextInputPresentationEventKind.opened);
      expect(
        kinds
            .where((kind) => kind == TextInputPresentationEventKind.submitted)
            .length,
        greaterThanOrEqualTo(2),
        reason: 'the refused attempt and the correction are both recorded',
      );
      final submitted = transcript.events.where(
        (event) => event.kind == TextInputPresentationEventKind.submitted,
      );
      expect(
        submitted.any((event) => event.reference == 1),
        isTrue,
        reason: 'submission evidence carries the source-stable reference',
      );
    });

    test(
      'tree records help, cancellation, interruption and input end',
      () async {
        final helped = TextInputTranscript();
        await runTree<String>('/help\r/choose\r1\r', transcript: helped);
        expect(
          helped.events.map((event) => event.kind),
          contains(TextInputPresentationEventKind.help),
        );

        final cancelled = TextInputTranscript();
        expect(
          await runTree<String>('/cancel\r', transcript: cancelled),
          isA<Cancelled<String>>(),
        );
        expect(
          cancelled.events.last.kind,
          TextInputPresentationEventKind.cancelled,
        );

        final interrupted = TextInputTranscript();
        expect(
          await runOrder('\x03', transcript: interrupted),
          isA<Interrupted<List<String>>>(),
        );
        expect(
          interrupted.events.last.kind,
          TextInputPresentationEventKind.interrupted,
        );

        final ended = TextInputTranscript();
        expect(
          await runOrder('', transcript: ended),
          isA<InputEnded<List<String>>>(),
        );
        expect(
          ended.events.last.kind,
          TextInputPresentationEventKind.inputEnded,
        );
      },
    );

    test('order records opening, reordering submission and rich acceptance evidence', () async {
      final linear = TextInputTranscript();
      final result = await runOrder('/move\r1\r2\r/done\r', transcript: linear);
      expect((result as Accepted<List<String>>).value, ['b', 'a']);
      expect(linear.events.first.kind, TextInputPresentationEventKind.opened);
      expect(
        linear.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.submitted),
      );

      final rich = TextInputTranscript();
      final richResult = await runOrder(
        ' \x1b[B \r',
        transcript: rich,
        mode: PromptMode.rich,
        outputProfile: richProfile,
      );
      expect((richResult as Accepted<List<String>>).value, ['b', 'a']);
      expect(
        rich.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.submitted),
      );
    });

    test('search records typed results phases, references, focus and rejection evidence', () async {
      final transcript = TextInputTranscript();
      final result = await runSearch('banana\r1\r2\r', transcript: transcript);
      expect((result as Accepted<String>).value, 'b');
      final results = transcript.events
          .where(
            (event) => event.kind == TextInputPresentationEventKind.results,
          )
          .map((event) => event.results!)
          .toList();
      expect(results, isNotEmpty);
      expect(
        results.any(
          (presentation) =>
              presentation.phase == QueryResultsPhase.ready &&
              presentation.identityModel ==
                  QueryResultsIdentityModel.sourceStableChoice &&
              presentation.rows.any((row) => row.reference == 2),
        ),
        isTrue,
        reason: 'source-stable results keep their choice references',
      );
      expect(
        transcript.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.rejected),
        reason: 'accepting the unavailable Apple is recorded as a rejection',
      );
      final rejected = transcript.events.firstWhere(
        (event) => event.kind == TextInputPresentationEventKind.rejected,
      );
      expect(rejected.reference, 1);
    });

    test(
      'search distinguishes candidate acceptance from outcome submission',
      () async {
        final transcript = TextInputTranscript();
        await runSearch('banana\r2\r', transcript: transcript);
        final acceptance = transcript.events.where(
          (event) =>
              event.kind == TextInputPresentationEventKind.candidateAccepted,
        );
        expect(acceptance, isNotEmpty);
        expect(
          acceptance.first.reference,
          2,
          reason: 'a source-stable acceptance names its choice reference',
        );
        final submitted = transcript.events.where(
          (event) => event.kind == TextInputPresentationEventKind.submitted,
        );
        expect(submitted, isNotEmpty);
      },
    );

    test('autocomplete records response-local acceptance without a reference and literal paste provenance', () async {
      final transcript = TextInputTranscript();
      final result = await runAutocomplete(
        'ad\r1\r/submit\r',
        transcript: transcript,
      );
      expect((result as Accepted<String>).value, 'Ada');
      final acceptance = transcript.events.firstWhere(
        (event) =>
            event.kind == TextInputPresentationEventKind.candidateAccepted,
      );
      expect(acceptance.text, 'Ada');
      expect(
        acceptance.reference,
        isNull,
        reason: 'response-local candidates never expose a source reference',
      );
      final results = transcript.events
          .where(
            (event) => event.kind == TextInputPresentationEventKind.results,
          )
          .map((event) => event.results!)
          .toList();
      expect(
        results.any(
          (presentation) =>
              presentation.identityModel ==
              QueryResultsIdentityModel.responseLocalCandidate,
        ),
        isTrue,
      );

      final pasted = TextInputTranscript();
      await runAutocomplete(
        '\r\x1b[200~/cancel\x1b[201~\r/cancel\r',
        transcript: pasted,
      );
      final pasteSubmission = pasted.events.firstWhere(
        (event) =>
            event.kind == TextInputPresentationEventKind.submitted &&
            event.text == '/cancel',
      );
      expect(pasteSubmission.isLiteral, isTrue);
      expect(pasteSubmission.containsPaste, isTrue);
      expect(
        pasted.events.last.kind,
        TextInputPresentationEventKind.cancelled,
        reason: 'only the typed exact command cancels',
      );
    });
  });
}
