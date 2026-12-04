part of 'text_input.dart';

// Windows GetLocaleInfoEx with user overrides enabled. Reject unknown patterns,
// calendars and numeral systems instead of guessing from a locale name.
({
  DateFieldOrder order,
  DateCalendar calendar,
  DateDigits digits,
  String pattern,
})?
_windowsDateProfile() {
  if (!Platform.isWindows) return null;
  try {
    final get = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, Uint32, Pointer<Utf16>, Int32),
          int Function(Pointer<Utf16>, int, Pointer<Utf16>, int)
        >('GetLocaleInfoEx');
    String? field(int type) {
      final length = get(nullptr, type, nullptr, 0);
      if (length <= 1 || length > 128) return null;
      final buffer = calloc<Uint16>(length);
      try {
        if (get(nullptr, type, buffer.cast<Utf16>(), length) != length) {
          return null;
        }
        return buffer.cast<Utf16>().toDartString();
      } finally {
        calloc.free(buffer);
      }
    }

    List<String>? snapshot() {
      final fields = [0x1f, 0x1009, 0x13].map(field).toList();
      return fields.any((s) => s == null) ? null : fields.cast<String>();
    }

    final first = snapshot();
    final second = snapshot();
    if (first == null ||
        second == null ||
        first.join('\u0000') != second.join('\u0000')) {
      return null;
    }
    // Full year only: reduced-year windows require additional native data.
    final pattern = first[0];
    final match = RegExp(r'^(M|d|yyyy)([/.-])(M|d|yyyy)\2(M|d|yyyy)$')
        .firstMatch(pattern);
    if (match == null) return null;
    final fields = [match[1], match[3], match[4]].join('/');
    final order = switch (fields) {
      'M/d/yyyy' => DateFieldOrder.monthDayYear,
      'd/M/yyyy' => DateFieldOrder.dayMonthYear,
      'yyyy/M/d' => DateFieldOrder.yearMonthDay,
      _ => null,
    };
    final calendar = switch (first[1]) {
      '1' => DateCalendar.gregorian,
      '7' => DateCalendar.buddhist,
      _ => null,
    };
    final digits = switch (first[2]) {
      '0123456789' => DateDigits.ascii,
      '\u0e50\u0e51\u0e52\u0e53\u0e54\u0e55\u0e56\u0e57\u0e58\u0e59' =>
        DateDigits.thai,
      '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669' =>
        DateDigits.arabicIndic,
      _ => null,
    };
    if (order == null || calendar == null || digits == null) return null;
    return (order: order, calendar: calendar, digits: digits, pattern: pattern);
  } catch (_) {
    return null;
  }
}

// glibc 2.x: use a separate locale object, never mutate the process locale.
({
  DateFieldOrder order,
  DateCalendar calendar,
  DateDigits digits,
  String pattern,
})?
_linuxDateProfile() {
  if (!Platform.isLinux) return null;
  Pointer locale = nullptr;
  try {
    final libc = DynamicLibrary.open('libc.so.6');
    final create = libc
        .lookupFunction<
          Pointer Function(Int32, Pointer<Utf8>, Pointer),
          Pointer Function(int, Pointer<Utf8>, Pointer)
        >('newlocale');
    final info = libc
        .lookupFunction<
          Pointer<Utf8> Function(Int32, Pointer),
          Pointer<Utf8> Function(int, Pointer)
        >('nl_langinfo_l');
    final env = Platform.environment;
    final name =
        [
          env['LC_ALL'],
          env['LC_TIME'],
          env['LANG'],
        ].whereType<String>().where((s) => s.isNotEmpty).firstOrNull ??
        'C';
    final native = name.toNativeUtf8();
    try {
      locale = create(4, native, nullptr);
    } finally {
      calloc.free(native);
    }
    if (locale == nullptr) return null;
    String? field(int index) {
      final result = info((2 << 16) | index, locale);
      return result == nullptr ? null : result.toDartString();
    }

    final pattern = field(41); // D_FMT
    final era = field(46); // ERA_D_FMT
    final alternate = field(47); // ALT_DIGITS
    if (pattern == null ||
        era == null ||
        alternate == null ||
        era.isNotEmpty ||
        alternate.isNotEmpty) {
      return null;
    }
    final match = RegExp(r'^(%d|%m|%Y)([/.-])(%d|%m|%Y)\2(%d|%m|%Y)$')
        .firstMatch(pattern);
    if (match == null) return null;
    final fields = [match[1], match[3], match[4]].join('/');
    final order = switch (fields) {
      '%d/%m/%Y' => DateFieldOrder.dayMonthYear,
      '%m/%d/%Y' => DateFieldOrder.monthDayYear,
      '%Y/%m/%d' => DateFieldOrder.yearMonthDay,
      _ => null,
    };
    return order == null
        ? null
        : (
            order: order,
            calendar: DateCalendar.gregorian,
            digits: DateDigits.ascii,
            pattern: pattern,
          );
  } catch (_) {
    return null;
  } finally {
    if (locale != nullptr) {
      try {
        DynamicLibrary.open('libc.so.6')
            .lookupFunction<Void Function(Pointer), void Function(Pointer)>(
              'freelocale',
            )(locale);
      } catch (_) {}
    }
  }
}

// Foundation current locale and short-style formatter. Only numeric full-year
// profiles with a verified calendar and decimal repertoire are mapped.
({
  DateFieldOrder order,
  DateCalendar calendar,
  DateDigits digits,
  String pattern,
})?
_macOSDateProfile() {
  if (!Platform.isMacOS) return null;
  Pointer formatter = nullptr;
  try {
    final objc = _ObjectiveC();
    final type = objc.classNamed('NSDateFormatter');
    if (type == nullptr) return null;
    formatter = objc.send(objc.send(type, 'alloc'), 'init');
    final locale = objc.send(objc.classNamed('NSLocale'), 'currentLocale');
    if (formatter == nullptr || locale == nullptr) return null;
    objc.send(formatter, 'setLocale:', locale);
    objc.setInteger(formatter, 'setDateStyle:', 1);
    objc.setInteger(formatter, 'setTimeStyle:', 0);
    final pattern = objc.string(formatter, 'dateFormat');
    final calendarObject = objc.send(formatter, 'calendar');
    if (pattern == null || calendarObject == nullptr) return null;
    final identifier = objc.string(calendarObject, 'calendarIdentifier');
    final match = RegExp(r'^(M|d|yyyy)([/.-])(M|d|yyyy)\2(M|d|yyyy)$')
        .firstMatch(pattern);
    if (match == null) return null;
    final fields = [match[1], match[3], match[4]].join('/');
    final order = switch (fields) {
      'd/M/yyyy' => DateFieldOrder.dayMonthYear,
      'M/d/yyyy' => DateFieldOrder.monthDayYear,
      'yyyy/M/d' => DateFieldOrder.yearMonthDay,
      _ => null,
    };
    final calendar = switch (identifier) {
      'gregorian' => DateCalendar.gregorian,
      'buddhist' => DateCalendar.buddhist,
      _ => null,
    };
    final nativeDigits = _macOSNumericConvention()?.nativeDigits;
    final digits = switch (nativeDigits) {
      '0123456789' => DateDigits.ascii,
      '\u0e50\u0e51\u0e52\u0e53\u0e54\u0e55\u0e56\u0e57\u0e58\u0e59' =>
        DateDigits.thai,
      '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669' =>
        DateDigits.arabicIndic,
      _ => null,
    };
    if (order == null || calendar == null || digits == null) return null;
    return (order: order, calendar: calendar, digits: digits, pattern: pattern);
  } catch (_) {
    return null;
  } finally {
    if (formatter != nullptr) {
      try {
        _ObjectiveC().send(formatter, 'release');
      } catch (_) {}
    }
  }
}

({
  DateFieldOrder order,
  DateCalendar calendar,
  DateDigits digits,
  String pattern,
})?
_systemDateProfile() {
  if (Platform.isWindows) return _windowsDateProfile();
  if (Platform.isLinux) return _linuxDateProfile();
  if (!Platform.isMacOS) return null;
  // A formatter and number formatter are separate Foundation objects. Reject
  // changed effective profiles rather than combining two preference states.
  final first = _macOSDateProfile();
  final second = _macOSDateProfile();
  return first != null && first == second ? first : null;
}
