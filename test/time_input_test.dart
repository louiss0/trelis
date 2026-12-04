import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_time_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

typedef _TimeValue = ({int hour, int minute, int? second});

Future<PromptResult<_TimeValue>> _promptProjectionTime(
  Stream<String> input,
  StringSink output, {
  String label = 'Time',
  bool twelveHour = false,
  bool seconds = false,
  String? initialValue,
  PromptMode mode = PromptMode.automatic,
  OutputProfile outputProfile = const OutputProfile(),
  bool supportsRich = true,
}) => TerminalSession.run(
  (session) => promptProjectionTimeInputWithSession(
    session,
    label: label,
    twelveHour: twelveHour,
    seconds: seconds,
    initialValue: initialValue,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    input,
    output,
    supportsRich: supportsRich,
    outputProfile: outputProfile,
  ),
  mode: mode,
);

void main() {
  test('linear time entry accepts a time of day without date or zone', () {
    expect(ProjectionTimeInput('Time').parse('23:59'), (
      hour: 23,
      minute: 59,
      second: null,
    ));
  });

  test('12-hour seconds preserve time-of-day meaning', () {
    expect(
      ProjectionTimeInput(
        'Time',
        twelveHour: true,
        seconds: true,
      ).parse('12:05:09 AM'),
      (hour: 0, minute: 5, second: 9),
    );
  });

  test(
    'rich segment adjustment stops at boundaries with portable keys',
    () async {
      final out = StringBuffer();
      final result = await _promptProjectionTime(
        Stream.value('+\t+\t\t\r'),
        out,
        initialValue: '23:59',
        outputProfile: _richProfile,
        mode: PromptMode.rich,
      );

      expect((result as Accepted<_TimeValue>).value, (
        hour: 23,
        minute: 59,
        second: null,
      ));
      expect(out.toString(), contains('Focus: Minute'));
      expect(out.toString(), contains('without wrapping'));
    },
  );

  test('invalid exact formats are rejected without normalization', () {
    final input = ProjectionTimeInput('Time');
    for (final value in ['24:00', '23:60', '1:00', '12:00 PM', ' 01:00']) {
      expect(input.parse(value), isNull, reason: value);
    }

    final twelve = ProjectionTimeInput('Time', twelveHour: true, seconds: true);
    for (final value in [
      '00:00:00 AM',
      '13:00:00 PM',
      '12:60:00 AM',
      '12:00:60 AM',
      '12:00:00',
      '12:00:00 am',
    ]) {
      expect(twelve.parse(value), isNull, reason: value);
    }
    expect(twelve.parse('12:00:00 PM'), (hour: 12, minute: 0, second: 0));
  });

  test('linear invalid draft remains editable', () async {
    final out = StringBuffer();
    final result = await _promptProjectionTime(
      Stream.value('24:00\r\x7f\x7f\x7f\x7f\x7f23:00\r'),
      out,
      mode: PromptMode.linear,
    );

    expect((result as Accepted<_TimeValue>).value, (
      hour: 23,
      minute: 0,
      second: null,
    ));
    expect(out.toString(), contains('Enter HH:mm'));
  });

  test('rich adjustment changes only focused segment and period', () async {
    final out = StringBuffer();
    final result = await _promptProjectionTime(
      Stream.value('+\t+\t+\t+\t\t\r'),
      out,
      twelveHour: true,
      seconds: true,
      initialValue: '12:59:59 AM',
      outputProfile: _richProfile,
      mode: PromptMode.rich,
    );

    expect((result as Accepted<_TimeValue>).value, (
      hour: 12,
      minute: 59,
      second: 59,
    ));
    expect(out.toString(), contains('Focus: Period'));
  });

  test('cancellation interruption EOF and capability are distinct', () async {
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      expect(
        await _promptProjectionTime(
          Stream.value('\x03'),
          StringBuffer(),
          outputProfile: _richProfile,
          mode: mode,
        ),
        isA<Interrupted<_TimeValue>>(),
      );
      expect(
        await _promptProjectionTime(
          const Stream.empty(),
          StringBuffer(),
          outputProfile: _richProfile,
          mode: mode,
        ),
        isA<InputEnded<_TimeValue>>(),
      );
      expect(
        await _promptProjectionTime(
          mode == PromptMode.linear
              ? Stream.value('/cancel\r')
              : (() async* {
                  yield '\x1b';
                  await Future<void>.delayed(const Duration(milliseconds: 200));
                })(),
          StringBuffer(),
          outputProfile: _richProfile,
          mode: mode,
        ),
        isA<Cancelled<_TimeValue>>(),
      );
    }
    expect(
      await _promptProjectionTime(
        const Stream.empty(),
        StringBuffer(),
        supportsRich: false,
        mode: PromptMode.rich,
      ),
      isA<Unavailable<_TimeValue>>(),
    );
  });

  test(
    'rich direct entry keeps invalid draft available for correction',
    () async {
      final output = StringBuffer();
      final result = await _promptProjectionTime(
        Stream.value('\t\t\r24:00\r\r\x7f\x7f\x7f\x7f\x7f23:00\r\t\r'),
        output,
        outputProfile: _richProfile,
        mode: PromptMode.rich,
      );

      expect((result as Accepted<_TimeValue>).value, (
        hour: 23,
        minute: 0,
        second: null,
      ));
      expect(output.toString(), contains('Draft: 24:00'));
      expect(output.toString(), contains('Enter HH:mm'));
    },
  );

  test(
    'default is editable and constructor rejects invalid defaults',
    () async {
      expect(
        () => ProjectionTimeInput('T', initialValue: '24:00'),
        throwsArgumentError,
      );
      final result = await _promptProjectionTime(
        Stream.value('\x7f\x7f56\r'),
        StringBuffer(),
        label: 'T',
        initialValue: '12:34',
        outputProfile: _richProfile,
        mode: PromptMode.linear,
      );

      expect((result as Accepted<_TimeValue>).value, (
        hour: 12,
        minute: 56,
        second: null,
      ));
    },
  );

  test('arrow adjustment stops at lower bounds without carry', () async {
    final result = await _promptProjectionTime(
      Stream.value('\x1b[B\t\x1b[B\t\x1b[B\t\t\r'),
      StringBuffer(),
      label: 'T',
      seconds: true,
      initialValue: '00:00:00',
      outputProfile: _richProfile,
      mode: PromptMode.rich,
    );

    expect((result as Accepted<_TimeValue>).value, (
      hour: 0,
      minute: 0,
      second: 0,
    ));
  });

  test(
    'identified pasted controls do not adjust or submit rich time',
    () async {
      final result = await _promptProjectionTime(
        Stream.value('\x1b[200~+\t\t\t\r\x1b[201~'),
        StringBuffer(),
        label: 'T',
        initialValue: '12:34',
        outputProfile: _richProfile,
        mode: PromptMode.rich,
      );

      expect(result, isA<InputEnded<_TimeValue>>());
    },
  );
}

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
