import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test(
    'instructions identify bounded calendar and example before entry',
    () async {
      final out = StringBuffer();
      final result = await promptProjectionDateInputFixture(
        const Stream.empty(),
        out,
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        calendar: DateCalendar.buddhist,
        mode: PromptMode.linear,
      );
      expect(result, isA<InputEnded>());
      expect(out.toString(), contains('2484-9999'));
      expect(out.toString(), contains('29/2/2567'));
    },
  );
}
