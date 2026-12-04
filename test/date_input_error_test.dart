import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('invalid leap day identifies day while retaining the draft', () async {
    final out = StringBuffer();
    final result = await promptProjectionDateInputFixture(
      Stream.value('29/2/2023\r\x03'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.linear,
    );
    expect(result, isA<Interrupted>());
    expect(out.toString(), contains('Invalid date: day'));
    expect(out.toString(), contains('29/2/2023'));
  });
}
