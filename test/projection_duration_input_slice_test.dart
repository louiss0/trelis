import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionDurationInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection DurationInput slice', () {
    Future<(String, PromptResult<DurationValue>)> runFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '1s\r',
      DurationInputMode durationMode = DurationInputMode.elapsed,
      bool signed = false,
      String? initialValue,
      List<String> supplementaryHelp = const [],
    }) async {
      projectionDurationInputSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        ),
        interaction: interaction,
      );
      final result = await theme
          .durationInput(
            'Span',
            durationMode: durationMode,
            signed: signed,
            initialValue: initialValue,
            supplementaryHelp: supplementaryHelp,
          )
          .prompt();
      return (output.toString(), result);
    }

    Future<String> transcriptFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '1s\r',
      DurationInputMode durationMode = DurationInputMode.elapsed,
      bool signed = false,
      String? initialValue,
      List<String> supplementaryHelp = const [],
    }) async {
      final (output, _) = await runFor(
        projection: projection,
        interaction: interaction,
        profile: profile,
        input: input,
        durationMode: durationMode,
        signed: signed,
        initialValue: initialValue,
        supplementaryHelp: supplementaryHelp,
      );
      return output;
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '1s\r',
      DurationInputMode durationMode = DurationInputMode.elapsed,
      bool signed = false,
      String? initialValue,
      List<String> supplementaryHelp = const [],
    }) async {
      final projected = await transcriptFor(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        durationMode: durationMode,
        signed: signed,
        initialValue: initialValue,
        supplementaryHelp: supplementaryHelp,
      );
      final legacy = await transcriptFor(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        durationMode: durationMode,
        signed: signed,
        initialValue: initialValue,
        supplementaryHelp: supplementaryHelp,
      );
      expect(projected, legacy);
    }

    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);
    const screenReader = InteractionPreferences(
      screenReader: ScreenReaderPreference.on,
    );
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );

    test(
      'simple accept matches the legacy path in every interaction form',
      () async {
        await expectParity(interaction: linear);
        await expectParity(interaction: rich, profile: richProfile);
        await expectParity(interaction: screenReader);
      },
    );

    test('editing and interpretation updates match the legacy path', () async {
      await expectParity(interaction: linear, input: '1sX\x7f\r');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '1sX\x7f\r',
      );
      await expectParity(interaction: screenReader, input: '1sX\x7f\r');
    });

    test('validation failure and recovery match the legacy path', () async {
      await expectParity(interaction: linear, input: 'bad\r1h\r');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: 'bad\r1h\r',
      );
    });

    test('empty submission validation matches the legacy path', () async {
      await expectParity(interaction: linear, input: '\r1h\r');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\r1h\r',
      );
    });

    test(
      'help output matches the legacy path in every interaction form',
      () async {
        await expectParity(
          interaction: linear,
          input: '/help\r\x7f\x7f\x7f\x7f\x7f1s\r',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1bOP\x1b1s\r',
        );
      },
    );

    test('cancellation matches the legacy path', () async {
      await expectParity(interaction: linear, input: '/cancel\r');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b',
      );
    });

    test('interruption and input end match the legacy path', () async {
      await expectParity(interaction: linear, input: '\x03');
      await expectParity(interaction: linear, input: '');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x03',
      );
      await expectParity(interaction: rich, profile: richProfile, input: '');
    });

    test('paste frames match the legacy path', () async {
      await expectParity(interaction: linear, input: '\x1b[200~1h\x1b[201~\r');
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b[200~1h\x1b[201~\r',
      );
      await expectParity(
        interaction: linear,
        input: '\x1b[200~1\nh\x1b[201~1s\r',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b[200~1\nh\x1b[201~1s\r',
      );
    });

    test('caret movement and deletion match the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '1h\x1b[D\x1b[D5\x1b[3~\r',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '1h\x1b[D\x1b[D5\x1b[3~\r',
      );
    });

    test('calendar-relative mode matches the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '1mo 2d\r',
        durationMode: DurationInputMode.calendarRelative,
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '1mo 2d\r',
        durationMode: DurationInputMode.calendarRelative,
      );
    });

    test('signed and initial values match the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '\r',
        signed: true,
        initialValue: '-1h',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\r',
        signed: true,
        initialValue: '-1h',
      );
    });

    test('projection results carry the parsed typed value', () async {
      final (_, result) = await runFor(
        projection: true,
        interaction: linear,
        input: '1w 0.5s\r',
      );
      expect(
        (result as Accepted<DurationValue>).value.microseconds,
        BigInt.from(604800500000),
      );
    });
  });
}
