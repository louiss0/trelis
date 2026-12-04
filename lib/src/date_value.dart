/// Civil-date values and arithmetic shared by date input behavior and its
/// session adapter.
///
/// This library deliberately performs no platform or terminal I/O. Locale and
/// operating-system profile discovery belong to the terminal-facing adapter;
/// the value layer only interprets an explicitly supplied calendar profile.
library;

/// Field order for an explicit proleptic Gregorian, full-year override.
enum DateFieldOrder { dayMonthYear, monthDayYear, yearMonthDay }

/// Explicit calendar interpretation for supplied answers.
enum DateCalendar { gregorian, buddhist }

/// Explicit decimal digit repertoire; ASCII is always accepted.
enum DateDigits { ascii, thai, arabicIndic }

/// A proleptic Gregorian date without a time or time zone.
final class CivilDate {
  CivilDate._(this.year, this.month, this.day, this.inputYear, this.calendar);

  final int year;
  final int month;
  final int day;
  final int inputYear;
  final DateCalendar calendar;

  /// Identity of the in-package date-only conversion rules.
  String get provider => 'prompty-civil-arithmetic-v1';
  String get era => calendar == DateCalendar.buddhist ? 'BE' : 'CE';
  String get monthIdentity => 'M${month.toString().padLeft(2, '0')}';
  bool get isLeapMonth => false;
}

/// Converts one explicitly interpreted numeric date through the supported
/// arithmetic boundary.
///
/// The supported Buddhist profile is the modern January-based interval, with
/// no leap-month or era ambiguity in this range. This function is internal
/// implementation surface even though Dart requires it to be public for
/// cross-library use; the public package barrel does not export it.
CivilDate? convertArithmeticCivilDate(
  DateCalendar calendar,
  int inputYear,
  int month,
  int day,
) {
  final year = calendar == DateCalendar.buddhist ? inputYear - 543 : inputYear;
  if (calendar == DateCalendar.buddhist && year < 1941) return null;
  if (year < 1 || year > 9999 || month < 1 || month > 12 || day < 1) {
    return null;
  }
  final leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
  final days = <int>[
    31,
    leap ? 29 : 28,
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ];
  if (day > days[month - 1]) return null;
  return CivilDate._(year, month, day, inputYear, calendar);
}

/// The zero code point of the explicitly selected native digit repertoire.
int dateNativeZero(DateDigits digits) => switch (digits) {
  DateDigits.ascii => 0x30,
  DateDigits.thai => 0x0e50,
  DateDigits.arabicIndic => 0x0660,
};

/// Parses one numeric segment using ASCII or the selected native repertoire.
///
/// ASCII is always accepted, but one segment cannot mix repertoires.
int? dateSegmentNumber(String value, DateDigits digits) {
  if (value.isEmpty) return null;
  final nativeZero = dateNativeZero(digits);
  int? base;
  var result = 0;
  for (final rune in value.runes) {
    final current = rune >= 0x30 && rune <= 0x39
        ? 0x30
        : rune >= nativeZero && rune <= nativeZero + 9
        ? nativeZero
        : -1;
    if (current < 0 || (base != null && base != current)) return null;
    base = current;
    result = result * 10 + rune - current;
  }
  return result;
}

/// Parses a slash-separated civil date under an explicit order, calendar and
/// digit repertoire. Width rules are part of the date contract: years use four
/// digits and month/day use one or two.
CivilDate? parseArithmeticCivilDateText(
  String text,
  DateFieldOrder order,
  DateCalendar calendar,
  DateDigits digits,
) {
  final parts = text.split('/');
  if (parts.length != 3) return null;
  final yearIndex = order == DateFieldOrder.yearMonthDay ? 0 : 2;
  final fields = <int>[];
  for (var i = 0; i < 3; i++) {
    final runes = parts[i].runes.toList();
    if (runes.isEmpty ||
        runes.length > (i == yearIndex ? 4 : 2) ||
        (i == yearIndex && runes.length != 4)) {
      return null;
    }
    final number = dateSegmentNumber(parts[i], digits);
    if (number == null) return null;
    fields.add(number);
  }
  final inputYear = fields[yearIndex];
  final month =
      fields[switch (order) {
        DateFieldOrder.dayMonthYear => 1,
        DateFieldOrder.monthDayYear => 0,
        DateFieldOrder.yearMonthDay => 1,
      }];
  final day =
      fields[switch (order) {
        DateFieldOrder.dayMonthYear => 0,
        DateFieldOrder.monthDayYear => 1,
        DateFieldOrder.yearMonthDay => 2,
      }];
  return convertArithmeticCivilDate(calendar, inputYear, month, day);
}

/// Human-readable field-order description used by the component workflow.
String formatDateFieldOrder(DateFieldOrder order) => switch (order) {
  DateFieldOrder.dayMonthYear => 'day/month/year',
  DateFieldOrder.monthDayYear => 'month/day/year',
  DateFieldOrder.yearMonthDay => 'year/month/day',
};
