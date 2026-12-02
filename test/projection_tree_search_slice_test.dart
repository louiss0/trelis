import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/interaction_resolution.dart';
import 'package:trelis/src/state_help_presentation.dart';
import 'package:trelis/src/theme_tree_search_components.dart';
import 'package:trelis/src/testing/compat_api.dart';

void main() {
  group('projection tree/search slice scripted parity', () {
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      glyphs: GlyphSet.unicode,
      geometry: OutputGeometry.fixed(columns: 200, rows: 20),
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
      required String input,
      InteractionPreferences interaction = const InteractionPreferences(),
      OutputProfile profile = const OutputProfile(),
      String? defaultValue,
    }) async {
      projectionTreeSearchSliceEnabled = projection;
      final output = StringBuffer();
      TerminalEnvironment io() => TerminalEnvironment.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
        supportsRich: profile.supportsRichInteraction,
      );
      final result = await switch (family) {
        'tree' =>
          await ThemeTreeSelectPrompt<String>(
            'Pick',
            nodes(),
            io: io(),
            interaction: interaction,
            instructions: InstructionDisplay.hidden,
            defaultValue: defaultValue,
          ).prompt(),
        'order' =>
          await ThemeOrderPrompt<String>(
            'Order',
            orderChoices(),
            io: io(),
            interaction: interaction,
            instructions: InstructionDisplay.hidden,
          ).prompt(),
        'autocomplete' =>
          await ThemeAutocompletePrompt(
            'Name',
            suggestions: (_) => ['Ada', 'Grace'],
            io: io(),
            interaction: interaction,
            instructions: InstructionDisplay.hidden,
          ).prompt(),
        _ =>
          await ThemeSearchPrompt<String>(
            'Fruit',
            searchChoices(),
            io: io(),
            interaction: interaction,
            instructions: InstructionDisplay.hidden,
            defaultValue: defaultValue,
          ).prompt(),
      };
      projectionTreeSearchSliceEnabled = true;
      return (result, output.toString());
    }

    Future<void> expectParity({
      required String input,
      required String family,
      PromptMode mode = PromptMode.linear,
      bool richCapable = false,
      String? defaultValue,
    }) async {
      final profile = richCapable ? richProfile : const OutputProfile();
      final interaction = InteractionPreferences(mode: mode);
      final projection = await runFor(
        projection: true,
        family: family,
        input: input,
        interaction: interaction,
        profile: profile,
        defaultValue: defaultValue,
      );
      final legacy = await runFor(
        projection: false,
        family: family,
        input: input,
        interaction: interaction,
        profile: profile,
        defaultValue: defaultValue,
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

    // -- TreeSelect linear -------------------------------------------------
    for (final input in [
      '/choose\n1\n',
      '/choose\n2\n',
      '/choose\n3\n',
      '/open\n1\n/choose\n2\n',
      '/open\n4\n/choose\n5\n',
      '/up\n/choose\n1\n',
      '/open\n9\n/choose\n1\n',
      '/choose\n99\n/choose\n1\n',
      '/choose\nabc\n/choose\n1\n',
      '\\/choose\n/choose\n1\n',
      '/help\n/choose\n1\n',
      '/cancel\n',
      '',
      '/open\n1\n/up\n/choose\n1\n',
    ]) {
      test('tree linear ${input.codeUnits}', () async {
        await expectParity(family: 'tree', input: input);
      });
    }

    test('tree linear default nested', () async {
      await expectParity(
        family: 'tree',
        input: '/choose\n2\n',
        defaultValue: 'child',
      );
    });

    // -- TreeSelect rich ---------------------------------------------------
    for (final input in [
      '\x1b[B\x1b[B\r', // down down enter -> branchOnly? not selectable
      '\x1b[C\r', // right then enter on branch
      '\x1b[C\x1b[B\r', // expand, down to child, accept
      '\x1b[D\r', // left collapse then enter
      '\x1b\r', // escape cancel
    ]) {
      test('tree rich ${input.codeUnits}', () async {
        await expectParity(
          family: 'tree',
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      });
    }

    // -- SortableSelect linear ----------------------------------------------
    for (final input in [
      '/done\n',
      '/move\n1\n2\n/done\n',
      '/move\n3\n1\n/done\n',
      '/move\n9\n1\n/done\n',
      '/move\n1\n9\n/done\n',
      '/help\n/done\n',
      '/cancel\n',
      '/move\n1\n2\n1\n/done\n',
    ]) {
      test('order linear ${input.codeUnits}', () async {
        await expectParity(family: 'order', input: input);
      });
    }

    // -- SortableSelect rich -------------------------------------------------
    for (final input in [
      '\r', // enter submits identity order
      ' \x1b[B \r', // pick up alpha, move down, drop, submit
      ' \x1b[B\x1b[B \x1b \r', // move then escape-revert then submit
      '\x1b', // escape cancels
    ]) {
      test('order rich ${input.codeUnits}', () async {
        await expectParity(
          family: 'order',
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      });
    }

    // -- SearchSelect linear --------------------------------------------------
    for (final input in [
      'banana\n1\n',
      'banana\n2\n',
      'apple\n1\n',
      'xyz\n/search\nbanana\n2\n',
      'banana\n/list\n2\n',
      'banana\n/help\n2\n',
      'banana\n/cancel\n',
      '\\/search\nbanana\n2\n',
      'banana\n99\n2\n',
      'banana\nabc\n2\n',
    ]) {
      test('search linear ${input.codeUnits}', () async {
        await expectParity(family: 'search', input: input);
      });
    }

    // -- SearchSelect rich -----------------------------------------------------
    for (final input in [
      'banana\r\x1b[B\r', // query, enter results, down, accept
      'banana\r\r', // enter results, accept focused
      'xyz\x1b', // no results, escape cancels
      'banana\x1b', // escape cancels from query editing
    ]) {
      test('search rich ${input.codeUnits}', () async {
        await expectParity(
          family: 'search',
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      });
    }

    // -- Autocomplete linear ----------------------------------------------------
    for (final input in [
      'Ada\n/submit\n',
      'hello\n/submit\n',
      'ad\n1\n/submit\n',
      'ad\n/edit\nAda\n/submit\n',
      'ad\n/help\n/submit\n',
      'ad\n/cancel\n',
    ]) {
      test('autocomplete linear ${input.codeUnits}', () async {
        await expectParity(family: 'autocomplete', input: input);
      });
    }

    // -- Autocomplete rich -------------------------------------------------------
    for (final input in [
      'free text\r',
      'ad\t\r', // accept first candidate then submit
      'ad\x1b[B\r\r', // inspect candidate, accept into text, submit
      'ad\x1b\x1b', // dismiss suggestions then cancel
    ]) {
      test('autocomplete rich ${input.codeUnits}', () async {
        await expectParity(
          family: 'autocomplete',
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      });
    }
  });
}
