import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/interaction_resolution.dart';
import 'package:trelis/src/theme_tree_search_components.dart';
import 'package:trelis/src/testing/compat_api.dart';

/// Broader edge verification for the tree/search/order/autocomplete
/// projection migration: screen-reader interaction, narrow widths,
/// enclosing and heading structures, and asynchronous non-sync Future
/// timing — each byte-compared between the legacy implementation and the
/// projection implementation through the public structural themes.
void main() {
  group('projection tree/search edge parity', () {
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      glyphs: GlyphSet.unicode,
      geometry: OutputGeometry.fixed(columns: 200, rows: 20),
    );
    final narrowRichProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      glyphs: GlyphSet.unicode,
      geometry: OutputGeometry.fixed(columns: 24, rows: 10),
    );

    List<TreeNode<String>> nodes() => [
      TreeNode(
        'branch',
        'Branch',
        children: [TreeNode('child', 'Child')],
        selectable: true,
      ),
      TreeNode('blocked', 'Blocked', disabledReason: 'offline'),
      TreeNode(
        'branchOnly',
        'Branch only',
        children: [TreeNode('leaf', 'Leaf')],
        selectable: false,
      ),
    ];

    List<Choice<String>> orderChoices() => [
      Choice('a', 'Alpha'),
      Choice('b', 'Beta'),
      Choice('anchor', 'Anchor', disabledReason: 'protected'),
    ];

    List<Choice<String>> searchChoices() => [
      Choice('a', 'Apple', disabledReason: 'offline'),
      Choice('b', 'Banana'),
      Choice('c', 'Cherry'),
    ];

    Future<(PromptResult<Object?>, String)> runFor({
      required bool projection,
      required String family,
      required Stream<String> input,
      InteractionPreferences interaction = const InteractionPreferences(),
      OutputProfile profile = const OutputProfile(),
      PromptStructure structure = PromptStructure.plain,
      FutureOr<List<Choice<String>>> Function(String query)? search,
      FutureOr<List<String>> Function(String query)? suggestions,
    }) async {
      projectionTreeSearchSliceEnabled = projection;
      final output = StringBuffer();
      TerminalEnvironment io() => TerminalEnvironment.scripted(
        input: input,
        output: output,
        profile: profile,
        supportsRich: profile.supportsRichInteraction,
      );
      final result = switch (family) {
        'tree' => await ThemeTreeSelectPrompt<String>(
          'Pick',
          nodes(),
          io: io(),
          interaction: interaction,
          instructions: InstructionDisplay.hidden,
          structure: structure,
        ).prompt(),
        'order' => await ThemeOrderPrompt<String>(
          'Order',
          orderChoices(),
          io: io(),
          interaction: interaction,
          instructions: InstructionDisplay.hidden,
          structure: structure,
        ).prompt(),
        'autocomplete' => await ThemeAutocompletePrompt(
          'Name',
          suggestions: suggestions ?? (_) => ['Ada', 'Grace'],
          io: io(),
          interaction: interaction,
          instructions: InstructionDisplay.hidden,
          structure: structure,
        ).prompt(),
        _ => await ThemeSearchPrompt<String>(
          'Fruit',
          searchChoices(),
          search: search,
          io: io(),
          interaction: interaction,
          instructions: InstructionDisplay.hidden,
          structure: structure,
        ).prompt(),
      };
      projectionTreeSearchSliceEnabled = true;
      return (result, output.toString());
    }

    Future<void> expectParity({
      required String input,
      required String family,
      PromptMode mode = PromptMode.linear,
      OutputProfile? profile,
      PromptStructure structure = PromptStructure.plain,
      bool screenReader = false,
      FutureOr<List<Choice<String>>> Function(String query)? search,
      FutureOr<List<String>> Function(String query)? suggestions,
    }) async {
      final effectiveProfile = profile ?? const OutputProfile();
      final interaction = InteractionPreferences(
        mode: mode,
        screenReader: screenReader
            ? ScreenReaderPreference.on
            : ScreenReaderPreference.off,
      );
      final projection = await runFor(
        projection: true,
        family: family,
        input: Stream.value(input),
        interaction: interaction,
        profile: effectiveProfile,
        structure: structure,
        search: search,
        suggestions: suggestions,
      );
      final legacy = await runFor(
        projection: false,
        family: family,
        input: Stream.value(input),
        interaction: interaction,
        profile: effectiveProfile,
        structure: structure,
        search: search,
        suggestions: suggestions,
      );
      expect(
        projection.$1.runtimeType,
        legacy.$1.runtimeType,
        reason: '$family outcome type for ${input.codeUnits}',
      );
      if (projection.$1 is Accepted && legacy.$1 is Accepted) {
        expect(
          (projection.$1 as Accepted).value,
          (legacy.$1 as Accepted).value,
          reason: '$family accepted value',
        );
      }
      expect(
        projection.$2,
        legacy.$2,
        reason: '$family output bytes for input ${input.codeUnits}',
      );
    }

    // -- Screen-reader interaction -----------------------------------------
    for (final (family, input) in [
      ('tree', '/open\n1\n/choose\n2\n'),
      ('tree', '/help\n/cancel\n'),
      ('order', '/move\n1\n2\n/done\n'),
      ('order', '/help\n/cancel\n'),
      ('search', 'banana\n2\n'),
      ('search', 'banana\n/help\n2\n'),
      ('autocomplete', 'ad\n1\n/submit\n'),
      ('autocomplete', 'ad\n/help\n/cancel\n'),
    ]) {
      test('$family screen-reader ${input.codeUnits}', () async {
        await expectParity(family: family, input: input, screenReader: true);
      });
    }

    // -- Narrow widths -------------------------------------------------------
    for (final (family, input) in [
      ('tree', '/open\n1\n/choose\n2\n'),
      ('order', '/move\n1\n2\n/done\n'),
      ('search', 'banana\n2\n'),
      ('autocomplete', 'ad\n1\n/submit\n'),
    ]) {
      test('$family narrow linear ${input.codeUnits}', () async {
        await expectParity(
          family: family,
          input: input,
          profile: OutputProfile(
            geometry: OutputGeometry.fixed(columns: 24, rows: 10),
          ),
        );
      });
    }

    for (final (family, input) in [
      ('tree', '\x1b[C\x1b[B\r'),
      ('order', ' \x1b[B \r'),
      ('search', 'banana\r\x1b[B\r'),
      ('autocomplete', 'ad\t\r'),
    ]) {
      test('$family narrow rich ${input.codeUnits}', () async {
        await expectParity(
          family: family,
          input: input,
          mode: PromptMode.rich,
          profile: narrowRichProfile,
        );
      });
    }

    // -- Enclosing and heading structures ------------------------------------
    for (final structure in [
      PromptStructure.box,
      PromptStructure.block,
      PromptStructure.branch,
      PromptStructure.rail,
      PromptStructure.round,
    ]) {
      for (final (family, input) in [
        ('tree', '/open\n1\n/choose\n2\n'),
        ('order', '/move\n1\n2\n/done\n'),
        ('search', 'banana\n2\n'),
        ('autocomplete', 'ad\n1\n/submit\n'),
      ]) {
        test('$family linear $structure ${input.codeUnits}', () async {
          await expectParity(
            family: family,
            input: input,
            structure: structure,
          );
        });
      }
      for (final (family, input) in [
        ('tree', '\x1b[C\x1b[B\r'),
        ('order', ' \x1b[B \r'),
        ('search', 'banana\r\x1b[B\r'),
        ('autocomplete', 'ad\t\r'),
      ]) {
        test('$family rich $structure ${input.codeUnits}', () async {
          await expectParity(
            family: family,
            input: input,
            mode: PromptMode.rich,
            profile: richProfile,
            structure: structure,
          );
        });
      }
    }

    // -- Asynchronous non-sync Future timing --------------------------------

    /// Drives one asynchronous search scenario with controlled input timing
    /// so a pending non-sync Future resolves while the prompt is live.
    Future<(PromptResult<Object?>, String)> runTimed({
      required bool projection,
      required String family,
    }) async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final profile = const OutputProfile();
      projectionTreeSearchSliceEnabled = projection;
      TerminalEnvironment io() => TerminalEnvironment.scripted(
        input: input.stream,
        output: output,
        profile: profile,
        supportsRich: false,
      );
      Future<List<Choice<String>>> search(String query) async {
        // A genuinely asynchronous response: never a sync completion.
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        return [
          for (final choice in searchChoices())
            if (choice.label.toLowerCase().contains(query.toLowerCase()))
              choice,
        ];
      }

      Future<List<String>> suggestions(String query) async {
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        return ['Ada', 'Grace'];
      }

      final prompt = family == 'search'
          ? ThemeSearchPrompt<String>(
              'Fruit',
              searchChoices(),
              search: search,
              io: io(),
              interaction: const InteractionPreferences(
                mode: PromptMode.linear,
              ),
              instructions: InstructionDisplay.hidden,
            ).prompt()
          : ThemeAutocompletePrompt(
              'Name',
              suggestions: suggestions,
              io: io(),
              interaction: const InteractionPreferences(
                mode: PromptMode.linear,
              ),
              instructions: InstructionDisplay.hidden,
            ).prompt();
      await pumpEventQueue();
      // The query is committed while the response is still pending; the
      // reference input arrives only after the response lands.
      input.add(family == 'search' ? 'banana\n' : 'ad\n');
      for (var i = 0; i != 8; i++) {
        await pumpEventQueue();
      }
      input.add(family == 'search' ? '2\n' : '1\n/submit\n');
      await input.close();
      final result = await prompt;
      projectionTreeSearchSliceEnabled = true;
      return (result, output.toString());
    }

    test('search synchronous callback initial-request parity', () async {
      List<Choice<String>> syncSearch(String query) => [
        for (final choice in searchChoices())
          if (choice.label.toLowerCase().contains(query.toLowerCase())) choice,
      ];
      await expectParity(
        family: 'search',
        input: 'banana\n2\n',
        search: syncSearch,
      );
      await expectParity(
        family: 'search',
        input: 'banana\n/help\n2\n',
        search: syncSearch,
      );
    });

    for (final family in ['search', 'autocomplete']) {
      test('$family asynchronous non-sync future timing parity', () async {
        final projection = await runTimed(projection: true, family: family);
        final legacy = await runTimed(projection: false, family: family);

        expect(projection.$1.runtimeType, legacy.$1.runtimeType);
        if (projection.$1 is Accepted && legacy.$1 is Accepted) {
          expect(
            (projection.$1 as Accepted).value,
            (legacy.$1 as Accepted).value,
          );
        }
        expect(projection.$2, legacy.$2);
        expect(
          projection.$2,
          contains(family == 'search' ? 'Searching' : 'suggestions'),
          reason: 'the pending asynchronous phase is visible in the output',
        );
      });
    }
  });
}
