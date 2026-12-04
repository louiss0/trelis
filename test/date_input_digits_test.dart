import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test(
    'native digits and ASCII can differ by field but not inside one field',
    () {
      CivilDate? parse(String text) => parseArithmeticCivilDateText(
        text,
        DateFieldOrder.dayMonthYear,
        DateCalendar.buddhist,
        DateDigits.thai,
      );
      final result = parse('\u0e52\u0e59/02/\u0e52\u0e55\u0e56\u0e57')!;
      expect(result.year, 2024);
      expect(parse('\u0e529/02/\u0e52\u0e55\u0e56\u0e57'), isNull);
    },
  );
}
