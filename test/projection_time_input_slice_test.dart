import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionTimeInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection TimeInput slice', () {
    Future<(String, PromptResult<({int hour, int minute, int? second})>)>
    runFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '12:34\r',
      bool twelveHour = false,
      bool seconds = false,
      String? initialValue,
    }) async {
      projectionTimeInputSliceEnabled = projection;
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
          .timeInput(
            'Departure',
            twelveHour: twelveHour,
            seconds: seconds,
            initialValue: initialValue,
          )
          .prompt();
      return (output.toString(), result);
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '12:34\r',
      bool twelveHour = false,
      bool seconds = false,
      String? initialValue,
    }) async {
      final (projected, _) = await runFor(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        twelveHour: twelveHour,
        seconds: seconds,
        initialValue: initialValue,
      );
      final (legacy, _) = await runFor(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        twelveHour: twelveHour,
        seconds: seconds,
        initialValue: initialValue,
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

    test('linear accept matches the legacy path', () async {
      await expectParity(interaction: linear);
      await expectParity(interaction: screenReader);
    });

    test('linear validation recovery matches the legacy path', () async {
      await expectParity(interaction: linear, input: '99:99\r12:34\r');
    });

    test('linear help command matches the legacy path', () async {
      await expectParity(interaction: linear, input: '/help\r12:34\r');
    });

    test(
      'linear cancellation and interruption match the legacy path',
      () async {
        await expectParity(interaction: linear, input: '/cancel\r');
        await expectParity(interaction: linear, input: '\x03');
        await expectParity(interaction: linear, input: '');
      },
    );

    test('rich segment entry matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '12\r34\r\t\r',
      );
    });

    test(
      'rich focus movement with tab and backtab matches the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '12\t34\x1b[Z\x1b[Z\t\t\t\r',
        );
      },
    );

    test('rich segment adjustment matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '12\x1b[A\x1b[B\r34\r\t\r',
      );
    });

    test(
      'rich adjustment refusal on incomplete field matches the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x7f\x1b[A12\r34\r\t\r',
          initialValue: '01:02',
        );
      },
    );

    test('rich formatted-time editing matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\t\t12:34\r\r',
      );
    });

    test(
      'rich formatted-time invalid reload matches the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\t\t99:99\r\x1b\t\r',
        );
      },
    );

    test('rich twelve-hour period matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '12\r34\rPM\r\t\r',
        twelveHour: true,
      );
    });

    test('rich cancellation matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b',
      );
    });

    test('rich formatted-edit escape continues rather than cancels', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\t\t\x1b\t\r12\r34\r\t\r',
      );
    });

    test('rich help matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1bOP\x1b12\r34\r\t\r',
      );
    });

    test('rich submit failure and recovery matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\t\t\t\r\x1b\x1b[Z\x1b[Z12\r34\r\t\r',
      );
    });

    test('seconds entry matches the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '12:34:56\r',
        seconds: true,
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '12\r34\r56\r\t\r',
        seconds: true,
      );
    });

    test('projection results carry the typed value', () async {
      final (_, result) = await runFor(
        projection: true,
        interaction: linear,
        input: '12:34\r',
      );
      expect(
        (result as Accepted<({int hour, int minute, int? second})>).value,
        (hour: 12, minute: 34, second: null),
      );
    });
  });
}
