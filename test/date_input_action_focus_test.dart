import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('rich Tab traverses segments and review action', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('\t\t\t\r\t\r'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      initialValue: '29/02/2024',
      mode: PromptMode.rich,
      outputProfile: _dateRichProfile,
    );
    expect(result, isA<Accepted<CivilDate>>());
    expect(out.toString(), contains('Focus: Review'));
  });
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
