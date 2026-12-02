import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_choice_components.dart'
    show projectionBooleanSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection boolean slice scripted parity', () {
    Future<(PromptResult<bool>, String)> runFor({
      required bool projection,
      required String family,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      required String input,
      bool initialValue = false,
    }) async {
      projectionBooleanSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        ),
        interaction: interaction,
      );
      final prompt = switch (family) {
        'confirm' => theme.confirm('Proceed', initialValue: initialValue),
        'checkbox' => theme.checkbox('Terms', initialValue: initialValue),
        _ => theme.toggle('Cache', initialValue: initialValue),
      };
      final result = await prompt.prompt();
      return (result, output.toString());
    }

    Future<void> expectParity({
      required String input,
      String family = 'confirm',
      bool initialValue = false,
      PromptMode mode = PromptMode.linear,
      bool screenReader = false,
      bool richCapable = false,
    }) async {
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
        profile: profile,
        input: input,
        initialValue: initialValue,
      );
      final legacy = await runFor(
        projection: false,
        family: family,
        interaction: interaction,
        profile: profile,
        input: input,
        initialValue: initialValue,
      );
      expect(
        projection.$1.runtimeType,
        legacy.$1.runtimeType,
        reason: 'outcome type diverges for $input',
      );
      if (projection.$1 is Accepted<bool>) {
        expect(
          (projection.$1 as Accepted<bool>).value,
          (legacy.$1 as Accepted<bool>).value,
        );
      }
      expect(
        projection.$2,
        legacy.$2,
        reason: 'scripted output diverges for input ${input.codeUnits}',
      );
    }

    test(
      'rich draft keys, submission and cancellation match the legacy path',
      () async {
        for (final family in ['confirm', 'checkbox', 'toggle']) {
          final key = family == 'confirm' ? 'y' : ' ';
          await expectParity(
            family: family,
            input: '$key\r',
            mode: PromptMode.rich,
            richCapable: true,
          );
          await expectParity(
            family: family,
            input: '\r',
            mode: PromptMode.rich,
            richCapable: true,
            initialValue: true,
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
          await expectParity(
            family: family,
            input: key,
            mode: PromptMode.rich,
            richCapable: true,
          );
        }
      },
    );

    test('rich help open and dismissal match the legacy path', () async {
      await expectParity(
        input: '\x1bOP \x1b\r',
        family: 'toggle',
        mode: PromptMode.rich,
        richCapable: true,
        initialValue: true,
      );
      await expectParity(
        input: '\x1bOP\x1bOPx\x1bn\r',
        family: 'confirm',
        mode: PromptMode.rich,
        richCapable: true,
      );
    });

    test('linear answers, defaults, commands and correction match', () async {
      for (final family in ['confirm', 'checkbox', 'toggle']) {
        await expectParity(family: family, input: 'yes\r');
        await expectParity(family: family, input: 'no\r', initialValue: true);
        await expectParity(family: family, input: '\r', initialValue: true);
        await expectParity(family: family, input: '/cancel\r');
        await expectParity(family: family, input: '/help\ry\r');
        await expectParity(family: family, input: 'x\r\x7fyes\r');
        await expectParity(family: family, input: '');
        await expectParity(family: family, input: '\x03');
      }
    });

    test('linear editing keys, literals and paste match', () async {
      await expectParity(input: 'ny\x1b[D\x1b[D\x7f\x7fyes\r');
      await expectParity(
        input:
            r'\/cancel'
            '\r\r',
      );
      await expectParity(input: '\x1b[200~no\x1b[201~\r');
      await expectParity(input: '\x1b[200~/cancel\x1b[201~\r\r');
      await expectParity(input: 'ye\x1b[H\x1b[3~s\r');
      await expectParity(input: '\x1bOP\x1by\r');
      await expectParity(input: 'maybe\r\x01\x7fno\r');
    });

    test(
      'input end and interruption during help match the legacy path',
      () async {
        // EOF and interruption while modal help is open in linear interaction.
        await expectParity(input: '\x1bOP');
        await expectParity(input: '\x1bOP\x03');
        await expectParity(
          input: '\x1bOP',
          mode: PromptMode.rich,
          richCapable: true,
        );
        await expectParity(
          input: '\x1bOP\x03',
          mode: PromptMode.rich,
          richCapable: true,
        );
        // EOF and interruption with a partial entry.
        await expectParity(input: 'ye');
        await expectParity(input: 'ye\x03');
        // Dismissed modal help keeps editing the same entry.
        await expectParity(input: 'ye\x1bOP\x1bs\r');
      },
    );

    test('rejected and oversized paste match the legacy path', () async {
      await expectParity(input: '\x1b[200~a\nb\x1b[201~\r');
      await expectParity(input: '\x1b[999~\r', initialValue: true);
      await expectParity(
        input: '\x1b[200~/help\x1b[201~\r\r',
        initialValue: true,
      );
    });

    test(
      'invalid entries retained through correction match the legacy path',
      () async {
        await expectParity(input: 'maybe\r\x7f\x7f\x7f\x7f\x7fyes\r');
        await expectParity(input: 'maybe\r/help\r\x7f\x7f\x7f\x7f\x7fno\r');
        await expectParity(input: 'perhaps\r\r\x7f\x7f\x7f\x7f\x7f\x7f\x7fy\r');
        await expectParity(input: 'yn\x01\x1b[3~\r');
      },
    );

    test('automatic and screen-reader presentations match', () async {
      await expectParity(input: 'yes\r');
      await expectParity(input: 'yes\r', screenReader: true);
      await expectParity(input: '/help\ry\r', screenReader: true);
      await expectParity(input: 'x\rno\r', screenReader: true);
      await expectParity(
        input: 'y\r',
        mode: PromptMode.automatic,
        richCapable: true,
      );
    });

    test(
      'structural theme output matches across enclosure and heading grammars',
      () async {
        for (final makeTheme in <StructuralTheme Function(IoRecipe io)>[
          (io) => PlainTheme(io: io),
          (io) => BoxTheme(io: io),
          (io) => BlockTheme(io: io),
          (io) => BranchTheme(io: io),
          (io) => RailTheme(io: io),
        ]) {
          for (final input in ['yes\r', 'x\r\x7fyes\r', '/help\ry\r']) {
            final outputs = <String>[];
            for (final projection in [true, false]) {
              projectionBooleanSliceEnabled = projection;
              final output = StringBuffer();
              final theme = makeTheme(
                IoRecipe.scripted(
                  input: Stream.value(input),
                  output: output,
                  profile: const OutputProfile(),
                ),
              );
              await theme.confirm('Proceed').prompt();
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

    test(
      'rich interaction on a non-capable output is unavailable in both paths',
      () async {
        final interaction = const InteractionPreferences(mode: PromptMode.rich);
        final projection = await runFor(
          projection: true,
          family: 'confirm',
          interaction: interaction,
          input: '\r',
        );
        final legacy = await runFor(
          projection: false,
          family: 'confirm',
          interaction: interaction,
          input: '\r',
        );
        expect(projection.$1, isA<Unavailable<bool>>());
        expect(legacy.$1, isA<Unavailable<bool>>());
        expect(projection.$2, legacy.$2);
      },
    );
  });
}
