import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  for (final entry in [
    (DateFieldOrder.dayMonthYear, '29/2/2567'),
    (DateFieldOrder.monthDayYear, '2/29/2567'),
    (DateFieldOrder.yearMonthDay, '2567/2/29'),
  ]) {
    test(
      'Buddhist explicit profile preserves ${entry.$1.name} interpretation',
      () {
        final date = parseArithmeticCivilDateText(
          entry.$2,
          entry.$1,
          DateCalendar.buddhist,
          DateDigits.ascii,
        )!;
        expect(
          (date.year, date.month, date.day, date.inputYear, date.era),
          (2024, 2, 29, 2567, 'BE'),
        );
      },
    );
  }
  test(
    'native repertoire is applied per field without reinterpreting calendar',
    () {
      CivilDate? parse(String text) => parseArithmeticCivilDateText(
        text,
        DateFieldOrder.yearMonthDay,
        DateCalendar.buddhist,
        DateDigits.arabicIndic,
      );
      expect(parse('\u0662\u0665\u0666\u0667/2/\u0662\u0669')!.year, 2024);
      expect(parse('\u0662567/2/29'), isNull);
    },
  );
}
