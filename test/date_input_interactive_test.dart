import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('linear entry requires review and explicit submit', () async {
    final output = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/02/2024\r/submit\r'),
      output,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.linear,
    );
    expect(result, isA<Accepted<CivilDate>>());
    expect(output.toString(), contains('ISO date: 2024-02-29'));
  });
  test('end during review does not accept', () async {
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/02/2024\r'),
      StringBuffer(),
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.linear,
    );
    expect(result, isA<InputEnded<CivilDate>>());
  });
}
