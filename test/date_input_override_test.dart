import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test('explicit Gregorian override accepts a leap day as a civil date', () {
    final date = parseArithmeticCivilDateText(
      '29/02/2024',
      DateFieldOrder.dayMonthYear,
      DateCalendar.gregorian,
      DateDigits.ascii,
    )!;
    expect((date.year, date.month, date.day), (2024, 2, 29));
  });
}
