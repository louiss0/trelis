import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('rich slash cannot skip the empty day field', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('/\x03'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.rich,
      outputProfile: _dateRichProfile,
    );
    expect(result, isA<Interrupted>());
    expect(out.toString(), contains('Slash cannot skip an incomplete field'));
    expect(out.toString(), isNot(contains('Focus: month')));
  });
  test('pasted review command cannot submit', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/2/2024\r\x1b[200~/submit\x1b[201~\r'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.linear,
    );
    expect(result, isA<InputEnded>());
    expect(out.toString(), contains('Use /submit, or press Escape to return'));
  });
}

final _dateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
