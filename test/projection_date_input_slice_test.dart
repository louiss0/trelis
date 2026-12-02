import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionDateInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection DateInput slice', () {
    Future<(String, PromptResult<CivilDate>)> runFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '29/2/2024\r/submit\r',
      DateFieldOrder order = DateFieldOrder.dayMonthYear,
      DateCalendar calendar = DateCalendar.gregorian,
      DateDigits digits = DateDigits.ascii,
      String? initialValue,
      PromptStructure structure = PromptStructure.plain,
    }) async {
      projectionDateInputSliceEnabled = projection;
      final output = StringBuffer();
      final recipe = IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      );
      final StructuralTheme theme = switch (structure) {
        PromptStructure.box => BoxTheme(io: recipe, interaction: interaction),
        PromptStructure.rail => RailTheme(io: recipe, interaction: interaction),
        _ => PlainTheme(io: recipe, interaction: interaction),
      };
      final result = await theme
          .dateInput(
            'Date',
            order: order,
            calendar: calendar,
            digits: digits,
            initialValue: initialValue,
          )
          .prompt();
      return (output.toString(), result);
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = '29/2/2024\r/submit\r',
      DateFieldOrder order = DateFieldOrder.dayMonthYear,
      DateCalendar calendar = DateCalendar.gregorian,
      DateDigits digits = DateDigits.ascii,
      String? initialValue,
      PromptStructure structure = PromptStructure.plain,
    }) async {
      final (projected, _) = await runFor(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        order: order,
        calendar: calendar,
        digits: digits,
        initialValue: initialValue,
        structure: structure,
      );
      final (legacy, _) = await runFor(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        order: order,
        calendar: calendar,
        digits: digits,
        initialValue: initialValue,
        structure: structure,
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
      await expectParity(
        interaction: linear,
        input: '31/2/2024\r\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f29/2/2024\r/submit\r',
      );
    });

    test('linear review edit and resubmission match the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '29/2/2024\r/edit\r\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f28/2/2024\r/submit\r',
      );
    });

    test('linear help and cancellation match the legacy path', () async {
      await expectParity(interaction: linear, input: '/help\r\x03');
      await expectParity(interaction: linear, input: '/cancel\r');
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

    test('pasted review command remains literal in both paths', () async {
      await expectParity(
        interaction: linear,
        input: '29/2/2024\r\x1b[200~/submit\x1b[201~\r\x03',
      );
    });

    test('rich segment entry matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\r2\r2024\r/submit\r',
      );
    });

    test('rich focus movement matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\t2\x1b[Z\t2024\t\t\r/submit\r',
      );
    });

    test('rich adjustment matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '28\x1b[A\r2\r2024\r/submit\r',
      );
    });

    test('rich slash refusal matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '/\x03',
      );
    });

    test('rich segmented paste refusal matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b[200~29/2\x1b[201~\x03',
      );
    });

    test('rich help matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1bOP\x1b29\r2\r2024\r/submit\r',
      );
    });

    test('linear F1 help matches the legacy path', () async {
      await expectParity(
        interaction: linear,
        input: '\x1bOP\x1b29/2/2024\r/submit\r',
      );
    });

    test('rich review keyboard action matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\r2\r2024\r\t\r',
      );
    });

    test('rich review edit returns to retained fields', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\r2\r2024\r\r\x03',
      );
    });

    test('rich invalid date recovery matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '31\r2\r2024\r\x7f\x7f29\r\r\r/submit\r',
      );
    });

    test(
      'linear interaction on rich-capable output matches the legacy path',
      () async {
        await expectParity(
          interaction: linear,
          profile: richProfile,
          input: '29/2/2024\r/submit\r',
        );
      },
    );

    test('rich review command help matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\r2\r2024\r/help\r/submit\r',
      );
    });

    test('rich ordinary segment paste matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b[200~29\x1b[201~\r2\r2024\r/submit\r',
      );
    });

    test(
      'rich control-character paste refusal matches the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1b[200~2\n9\x1b[201~\x03',
        );
      },
    );

    test(
      'initial values match the legacy path in linear and rich interaction',
      () async {
        await expectParity(
          interaction: linear,
          input: '\r/submit\r',
          initialValue: '29/2/2024',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\r\r\r/submit\r',
          initialValue: '29/2/2024',
        );
      },
    );

    test(
      'alternate order and Arabic-Indic digits match the legacy path',
      () async {
        await expectParity(
          interaction: linear,
          input: '٢/٢٩/٢٠٢٤\r/submit\r',
          order: DateFieldOrder.monthDayYear,
          digits: DateDigits.arabicIndic,
        );
      },
    );

    test(
      'rich review text validation and command edit match the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '29\r2\r2024\rx\r/edit\r\r/submit\r',
        );
      },
    );

    test(
      'rich review-control focus and nonempty discard match the legacy path',
      () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '29\t2\t2024\tjunk\r\r/submit\r',
        );
      },
    );

    test('rich Ctrl+B focus movement matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\t2\x02\t2024\r/submit\r',
      );
    });

    test('structural theme rendering matches the legacy path', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '29\t2\t2024\t\r/submit\r',
        structure: PromptStructure.box,
      );
      await expectParity(
        interaction: linear,
        input: '29/2/2024\r/submit\r',
        structure: PromptStructure.rail,
      );
    });

    test('Buddhist calendar and Thai digits match the legacy path', () async {
      const thai = '๒๙/๒/๒๕๖๗';
      await expectParity(
        interaction: linear,
        input: '$thai\r/submit\r',
        calendar: DateCalendar.buddhist,
        digits: DateDigits.thai,
      );
    });

    test('projection results carry the typed civil date', () async {
      final (_, result) = await runFor(
        projection: true,
        interaction: linear,
        input: '29/2/2024\r/submit\r',
      );
      final value = (result as Accepted<CivilDate>).value;
      expect(
        (value.year, value.month, value.day, value.inputYear),
        (2024, 2, 29, 2024),
      );
      expect(value.calendar, DateCalendar.gregorian);
    });
  });
}
