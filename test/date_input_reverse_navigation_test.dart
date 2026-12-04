import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('rich reverse navigation works with delivered Ctrl+B', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('\t\x02\x03'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      initialValue: '29/02/2024',
      mode: PromptMode.rich,
      outputProfile: _dateRichProfile,
    );
    expect(result, isA<Interrupted>());
    expect('Focus: day'.allMatches(out.toString()).length, 2);
    expect(out.toString(), contains('Ctrl+B'));
  });
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
