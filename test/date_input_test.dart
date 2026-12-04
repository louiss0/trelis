import 'package:trelis/src/date_value.dart';
import 'package:trelis/src/projection_date_input.dart';
import 'package:test/test.dart';

void main() {
  test('date input rejects an empty prompt label', () {
    expect(
      () => ProjectionDateInput(
        '',
        order: DateFieldOrder.dayMonthYear,
        calendar: DateCalendar.gregorian,
        digits: DateDigits.ascii,
      ),
      throwsArgumentError,
    );
  });

  test('malformed date text is never accepted', () {
    expect(
      parseArithmeticCivilDateText(
        'not a date',
        DateFieldOrder.monthDayYear,
        DateCalendar.gregorian,
        DateDigits.ascii,
      ),
      isNull,
    );
  });
}
