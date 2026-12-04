import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test('Buddhist override converts a known leap date without a timestamp', () {
    final value = parseArithmeticCivilDateText(
      '29/02/2567',
      DateFieldOrder.dayMonthYear,
      DateCalendar.buddhist,
      DateDigits.ascii,
    )!;
    expect((value.year, value.month, value.day), (2024, 2, 29));
    expect((value.inputYear, value.calendar), (2567, DateCalendar.buddhist));
  });
}
