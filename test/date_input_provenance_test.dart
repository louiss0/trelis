import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test(
    'accepted Buddhist date records calendar identity and provider provenance',
    () {
      final value = parseArithmeticCivilDateText(
        '29/2/2567',
        DateFieldOrder.dayMonthYear,
        DateCalendar.buddhist,
        DateDigits.ascii,
      )!;
      expect(value.provider, 'prompty-civil-arithmetic-v1');
      expect(value.era, 'BE');
      expect(value.monthIdentity, 'M02');
      expect(value.isLeapMonth, false);
    },
  );
}
