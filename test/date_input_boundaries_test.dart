import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test('Buddhist modern range and leap rules are strict at boundaries', () {
    CivilDate? parse(String text) => parseArithmeticCivilDateText(
      text,
      DateFieldOrder.dayMonthYear,
      DateCalendar.buddhist,
      DateDigits.ascii,
    );
    for (final bad in ['31/12/2483', '29/02/2643', '31/04/2567', '1/1/0000']) {
      expect(parse(bad), isNull, reason: bad);
    }
    final first = parse('1/1/2484')!;
    expect(
      (first.year, first.month, first.day, first.inputYear),
      (1941, 1, 1, 2484),
    );
    final upper = parse('31/12/9999')!;
    expect((upper.year, upper.month, upper.day), (9456, 12, 31));
  });
}
