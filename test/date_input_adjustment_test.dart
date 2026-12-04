import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test(
    'rich adjustment preserves invalid dependent day for correction',
    () async {
      final output = StringBuffer();
      final result = await promptProjectionDateInputFixture(
        Stream.value('\t+\t\r\x03'),
        output,
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        initialValue: '31/01/2024',
        mode: PromptMode.rich,
        outputProfile: _dateRichProfile,
      );
      expect(result, isA<Interrupted<CivilDate>>());
      expect(output.toString(), contains('Invalid date'));
    },
  );
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
