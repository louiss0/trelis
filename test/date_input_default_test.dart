import 'package:trelis/src/projection_date_input.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('default remains editable after review', () async {
    final out = StringBuffer();
    final value = await promptProjectionDateInputFixture(
      Stream.value('\r/edit\r\x7f\x7f\x7f\x7f2020\r/submit\r'),
      out,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      initialValue: '28/02/2024',
      mode: PromptMode.linear,
    );
    expect((value as Accepted<CivilDate>).value.year, 2020);
    expect(out.toString(), contains('ISO date: 2024-02-28'));
  });
  test('invalid default is rejected at construction', () {
    expect(
      () => ProjectionDateInput(
        'Date',
        order: DateFieldOrder.dayMonthYear,
        calendar: DateCalendar.gregorian,
        digits: DateDigits.ascii,
        initialValue: '31/02/2024',
      ),
      throwsArgumentError,
    );
  });
}
