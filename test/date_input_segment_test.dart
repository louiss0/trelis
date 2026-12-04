import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('rich slash moves through segments and date is reviewed', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/02/2024\r/submit\r'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.rich,
      outputProfile: _dateRichProfile,
    );
    expect(result, isA<Accepted<CivilDate>>());
    expect(out.toString(), contains('Focus: month'));
    expect(out.toString(), contains('Focus: year'));
  });
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
