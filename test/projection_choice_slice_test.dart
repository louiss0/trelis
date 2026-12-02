import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_choice_components.dart'
    show projectionChoiceSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection choice slice scripted parity', () {
    Future<(PromptResult<Object?>, String)> runFor({
      required bool projection,
      required String family,
      required InteractionPreferences interaction,
      required List<Choice<String>> choices,
      required String input,
      String? defaultValue,
      List<String> defaultValues = const [],
      int min = 0,
      int? max,
      List<String> supplementaryHelp = const [],
      OutputProfile profile = const OutputProfile(),
    }) async {
      projectionChoiceSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        ),
        interaction: interaction,
      );
      final result = await switch (family) {
        'select' =>
          theme
              .select<String>(
                'Pick',
                choices,
                defaultValue: defaultValue,
                supplementaryHelp: supplementaryHelp,
              )
              .prompt(),
        'radio' =>
          theme
              .radio<String>(
                'Pick',
                choices,
                defaultValue: defaultValue,
                supplementaryHelp: supplementaryHelp,
              )
              .prompt(),
        _ =>
          theme
              .multiSelect<String>(
                'Pick',
                choices,
                defaultValues: defaultValues,
                min: min,
                max: max,
                supplementaryHelp: supplementaryHelp,
              )
              .prompt(),
      };
      return (result, output.toString());
    }

    Future<void> expectParity({
      required String input,
      String family = 'select',
      List<Choice<String>>? choices,
      String? defaultValue,
      List<String> defaultValues = const [],
      int min = 0,
      int? max,
      PromptMode mode = PromptMode.linear,
      bool screenReader = false,
      bool richCapable = false,
      List<String> supplementaryHelp = const [],
    }) async {
      final effectiveChoices =
          choices ?? [Choice('a', 'Alpha'), Choice('b', 'Beta')];
      final profile = richCapable
          ? OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 80, rows: 24),
            )
          : const OutputProfile();
      final interaction = InteractionPreferences(
        mode: mode,
        screenReader: screenReader
            ? ScreenReaderPreference.on
            : ScreenReaderPreference.automatic,
      );
      final projection = await runFor(
        projection: true,
        family: family,
        interaction: interaction,
        choices: effectiveChoices,
        input: input,
        defaultValue: defaultValue,
        defaultValues: defaultValues,
        min: min,
        max: max,
        supplementaryHelp: supplementaryHelp,
        profile: profile,
      );
      final legacy = await runFor(
        projection: false,
        family: family,
        interaction: interaction,
        choices: effectiveChoices,
        input: input,
        defaultValue: defaultValue,
        defaultValues: defaultValues,
        min: min,
        max: max,
        supplementaryHelp: supplementaryHelp,
        profile: profile,
      );
      expect(
        projection.$1.runtimeType,
        legacy.$1.runtimeType,
        reason: 'outcome type diverges for $family input ${input.codeUnits}',
      );
      if (projection.$1 is Accepted<Object?> &&
          legacy.$1 is Accepted<Object?>) {
        expect(
          (projection.$1 as Accepted<Object?>).value,
          (legacy.$1 as Accepted<Object?>).value,
          reason:
              'accepted value diverges for $family input ${input.codeUnits}',
        );
      }
      expect(
        projection.$2,
        legacy.$2,
        reason: 'scripted output diverges for $family input ${input.codeUnits}',
      );
    }

    test('single-choice linear answers, paging and validation match', () async {
      final paged = List.generate(12, (index) => Choice('id$index', 'Same'));
      for (final family in ['select', 'radio']) {
        await expectParity(family: family, input: '2\r');
        await expectParity(family: family, input: '99\r\x7f\x7f2\r');
        await expectParity(
          family: family,
          input: '/next\r12\r',
          choices: paged,
        );
        await expectParity(
          family: family,
          input: '/previous\r1\r',
          choices: paged,
        );
        await expectParity(family: family, input: '/help\r1\r');
        await expectParity(
          family: family,
          input: '/help\r1\r',
          supplementaryHelp: const ['Application-specific guidance.'],
        );
        await expectParity(
          family: family,
          input: '\x1bOP',
          supplementaryHelp: const ['Application-specific guidance.'],
        );
        await expectParity(family: family, input: '/cancel\r');
        await expectParity(family: family, input: '');
        await expectParity(family: family, input: '\x03');
        await expectParity(family: family, input: '\r', choices: const []);
        await expectParity(
          family: family,
          input: '\r',
          choices: const [],
          mode: PromptMode.rich,
          richCapable: true,
        );
      }
    });

    test(
      'single-choice restrictions, defaults, editing and paste match',
      () async {
        final restricted = [
          Choice('a', 'Alpha', disabledReason: 'offline'),
          Choice('b', 'Beta'),
        ];
        await expectParity(input: '1\r\x7f2\r', choices: restricted);
        await expectParity(input: '2\x1b[D\x7f1\r\x7f2\r');
        // Combining input is resegmented before editing: one backspace erases
        // the whole e-plus-combining-accent cluster in both implementations.
        await expectParity(input: 'e\u0301\x7f2\r');
        await expectParity(input: '\x1b[200~2\x1b[201~\r');
        await expectParity(input: '\x1b[200~/cancel\x1b[201~\r2\r');
        await expectParity(input: '\x1b[200~a\nb\x1b[201~2\r');
        await expectParity(input: '\x1b[999~2\r');
        await expectParity(
          input:
              r'\/cancel'
              '\r2\r',
        );
        // A quoted command retained after validation stays literal when it is
        // submitted again. Select carries submission provenance forward and
        // radio uses synthetic command protection; neither may cancel here.
        for (final family in ['select', 'radio']) {
          await expectParity(
            family: family,
            input:
                r'\/cancel'
                '\r\r',
          );
        }
        await expectParity(input: '2\r', defaultValue: 'b');
      },
    );

    test(
      'single-choice rich navigation, restrictions and outcomes match',
      () async {
        final restricted = [
          Choice('a', 'Alpha', disabledReason: 'offline'),
          Choice('b', 'Beta'),
          Choice('c', 'Gamma'),
        ];
        for (final family in ['select', 'radio']) {
          await expectParity(
            family: family,
            input: '\x1b[B\r',
            mode: PromptMode.rich,
            richCapable: true,
          );
          await expectParity(
            family: family,
            input: '\x1b[B\x1b[A\r',
            mode: PromptMode.rich,
            richCapable: true,
          );
          await expectParity(
            family: family,
            input: '\x1b',
            mode: PromptMode.rich,
            richCapable: true,
          );
          await expectParity(
            family: family,
            input: '\x03',
            mode: PromptMode.rich,
            richCapable: true,
          );
        }
        await expectParity(
          input: '\r\x1b[B\r\x1b[B\r',
          choices: restricted,
          defaultValue: 'a',
          mode: PromptMode.rich,
          richCapable: true,
        );
      },
    );

    test(
      'multi-select linear toggles, bounds, paging and review match',
      () async {
        final paged = List.generate(12, (index) => Choice('id$index', 'Same'));
        await expectParity(family: 'multi', input: '2\r1\r/done\r');
        await expectParity(family: 'multi', input: '/done\r');
        await expectParity(family: 'multi', input: '/selected\r/done\r');
        await expectParity(
          family: 'multi',
          input: '/next\r12\r/done\r',
          choices: paged,
        );
        await expectParity(family: 'multi', input: '/select-visible\r/done\r');
        await expectParity(
          family: 'multi',
          input: '/clear-visible\r/done\r',
          defaultValues: ['a'],
        );
        await expectParity(family: 'multi', input: '/done\r1\r/done\r', min: 1);
        await expectParity(family: 'multi', input: '1\r2\r/done\r', max: 1);
        await expectParity(family: 'multi', input: '/help\r/done\r');
        await expectParity(family: 'multi', input: '/cancel\r');
        await expectParity(
          family: 'multi',
          input: '/done\r',
          choices: const [],
        );
        await expectParity(
          family: 'multi',
          input: '\r',
          choices: const [],
          mode: PromptMode.rich,
          richCapable: true,
        );
      },
    );

    test(
      'multi-select filtering, hidden drafts and bulk actions match',
      () async {
        final filtered = [
          Choice('hidden', 'Other'),
          ...List.generate(12, (index) => Choice('v$index', 'Visible $index')),
          Choice('disabled', 'Visible disabled', disabledReason: 'offline'),
        ];
        await expectParity(
          family: 'multi',
          input: '1\r/filter\rVisible\r/select-visible\r/selected\r/done\r',
          choices: filtered,
        );
        await expectParity(
          family: 'multi',
          input: '/filter\rVisible\r/clear-visible\r/selected\r/done\r',
          choices: filtered,
          defaultValues: ['hidden', ...List.generate(12, (index) => 'v$index')],
        );
        await expectParity(family: 'multi', input: '/filter\rzzz\r/done\r');
        await expectParity(
          family: 'multi',
          input: '/filter\re\u0301\r/select-visible\r/done\r',
          choices: [Choice('other', 'Other'), Choice('cafe', 'Café')],
        );
      },
    );

    test(
      'multi-select rich toggle, bulk, review and filtering match',
      () async {
        await expectParity(
          family: 'multi',
          input: '\x1b[B \x1b[A \r',
          mode: PromptMode.rich,
          richCapable: true,
        );
        await expectParity(
          family: 'multi',
          input: '\x01\x18\x12 \r',
          mode: PromptMode.rich,
          richCapable: true,
        );
        await expectParity(
          family: 'multi',
          input: ' /a\r\x01 \r',
          choices: [Choice('a', 'Alpha'), Choice('b', 'Beta')],
          mode: PromptMode.rich,
          richCapable: true,
        );
        // Command spellings inside the rich filter editor are filter data in
        // the legacy interaction; only linear command entry interprets them.
        await expectParity(
          family: 'multi',
          input: '//help\r\r',
          mode: PromptMode.rich,
          richCapable: true,
        );
        await expectParity(
          family: 'multi',
          input: '//cancel\r\r',
          mode: PromptMode.rich,
          richCapable: true,
        );
        await expectParity(
          family: 'multi',
          input: '/\\/cancel\r\r',
          mode: PromptMode.rich,
          richCapable: true,
        );
      },
    );

    test(
      'automatic, screen-reader and unavailable interaction match',
      () async {
        await expectParity(input: '2\r', screenReader: true);
        await expectParity(
          input: '/help\r2\r',
          screenReader: true,
          supplementaryHelp: const ['Screen-reader application guidance.'],
        );
        await expectParity(
          family: 'multi',
          input: '1\r/done\r',
          screenReader: true,
        );
        await expectParity(
          input: '\r',
          mode: PromptMode.automatic,
          richCapable: true,
        );

        const interaction = InteractionPreferences(mode: PromptMode.rich);
        final choices = [Choice('a', 'Alpha')];
        final projection = await runFor(
          projection: true,
          family: 'select',
          interaction: interaction,
          choices: choices,
          input: '\r',
        );
        final legacy = await runFor(
          projection: false,
          family: 'select',
          interaction: interaction,
          choices: choices,
          input: '\r',
        );
        expect(projection.$1, isA<Unavailable<String>>());
        expect(legacy.$1, isA<Unavailable<String>>());
        expect(projection.$2, legacy.$2);
      },
    );

    test(
      'structural theme output matches across representative grammars',
      () async {
        for (final makeTheme
            in <StructuralTheme Function({required IoRecipe io})>[
              PlainTheme.new,
              BoxTheme.new,
              BlockTheme.new,
              BranchTheme.new,
              RailTheme.new,
            ]) {
          for (final input in ['2\r', '99\r\x7f\x7f2\r', '/help\r2\r']) {
            final outputs = <String>[];
            for (final projection in [true, false]) {
              projectionChoiceSliceEnabled = projection;
              final output = StringBuffer();
              final theme = makeTheme(
                io: IoRecipe.scripted(
                  input: Stream.value(input),
                  output: output,
                  profile: const OutputProfile(),
                ),
              );
              await theme.select<String>('Pick', [
                Choice('a', 'Alpha'),
                Choice('b', 'Beta'),
              ]).prompt();
              outputs.add(output.toString());
            }
            expect(
              outputs[0],
              outputs[1],
              reason: 'structural output diverges for input ${input.codeUnits}',
            );
          }
        }
      },
    );
  });
}
