import 'dart:io';

import 'package:trelis/src/date_value.dart';
import 'package:test/test.dart';

void main() {
  test(
    'Windows Buddhist calendar agrees across a 400-year month cycle',
    () async {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-Command',
        r"$c=[System.Globalization.ThaiBuddhistCalendar]::new(); for($y=2000;$y -lt 2400;$y++){for($m=1;$m -le 12;$m++){foreach($d in @(1,[datetime]::DaysInMonth($y,$m))){$v=[datetime]::new($y,$m,$d); '{0}/{1}/{2}|{3:yyyy-MM-dd}' -f $c.GetDayOfMonth($v),$c.GetMonth($v),$c.GetYear($v),$v}}}",
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final lines = (result.stdout as String).trim().split(RegExp(r'\r?\n'));
      expect(lines, hasLength(9600));
      for (final line in lines) {
        final parts = line.split('|');
        final value = parseArithmeticCivilDateText(
          parts[0],
          DateFieldOrder.dayMonthYear,
          DateCalendar.buddhist,
          DateDigits.ascii,
        );
        expect(value, isNotNull, reason: line);
        final actual =
            '${value!.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
        expect(actual, parts[1], reason: line);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: Platform.isWindows ? false : 'requires a Windows host',
  );
}
