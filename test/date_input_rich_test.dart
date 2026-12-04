import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('rich entry reviews a Buddhist date before submission', () async {
    final output = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/02/2567\r/submit\r'),
      output,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      calendar: DateCalendar.buddhist,
      mode: PromptMode.rich,
      outputProfile: _dateRichProfile,
    );
    expect((result as Accepted<CivilDate>).value.year, 2024);
    expect(output.toString(), contains('ISO date: 2024-02-29'));
  });
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
