import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_duration_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/prompt_surface.dart';
import 'package:trelis/src/text_input.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <PresentationProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

ProjectionDurationInput _elapsed({
  bool signed = false,
  bool allowZero = true,
  int? minimumMicroseconds,
  String? initialValue,
}) => ProjectionDurationInput(
  'Span',
  durationMode: DurationInputMode.elapsed,
  signed: signed,
  allowZero: allowZero,
  minimumMicroseconds: minimumMicroseconds,
  initialValue: initialValue,
);

ProjectionDurationInput _calendar({
  bool signed = false,
  bool allowZero = true,
  int? minimumMicroseconds,
}) => ProjectionDurationInput(
  'Period',
  durationMode: DurationInputMode.calendarRelative,
  signed: signed,
  allowZero: allowZero,
  minimumMicroseconds: minimumMicroseconds,
);

Future<String> _projectionTranscript(String keys, PromptMode mode) async {
  final output = StringBuffer();
  final result = await TerminalSession.run(
    (session) => promptProjectionDurationInputWithSession(
      session,
      label: 'Span',
      durationMode: DurationInputMode.elapsed,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ),
    source: ScriptedInput(
      Stream.value(keys),
      output,
      outputProfile: mode == PromptMode.rich
          ? _richProfile
          : const OutputProfile(),
    ),
    mode: mode,
  );
  expect(result, isA<Accepted<DurationValue>>());
  return output.toString();
}

void main() {
  test('elapsed weeks and fractions have exact microsecond meaning', () {
    final value = _elapsed().parse('1w 0.5s');

    expect(value, isNotNull);
    expect(value!.microseconds, BigInt.from(604800500000));
  });

  test('signed elapsed accepts a global negative sign', () {
    final value = _elapsed(signed: true).parse('-1h 30m');

    expect(value, isNotNull);
    expect(value!.microseconds, BigInt.from(-5400000000));
  });

  test(
    'calendar zero can be explicitly forbidden without ordering periods',
    () {
      final input = _calendar(allowZero: false);

      expect(input.parse('0y 0s'), isNull);
      final result = input.parse('1mo 2d 0.5s');
      expect(result, isNotNull);
      expect(result!.components, {'mo': BigInt.one, 'd': BigInt.from(2)});
      expect(result.microseconds, BigInt.from(500000));
    },
  );

  test('rich and linear review valid interpretation while editing and withdraw stale preview', () async {
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      final output = await _projectionTranscript('1sX\x7f\r', mode);

      expect(output, contains('Elapsed interpretation: 1000000 microseconds'));
      expect(output, contains('Interpretation unavailable'));
    }
  });

  test('token grammar rejects ambiguous invalid or inexact values', () {
    final elapsed = _elapsed(signed: true);
    for (final value in [
      '1mo',
      '1y',
      '1M',
      '1s 2s',
      '1h -2m',
      '--1s',
      '1,5s',
      '.5s',
      '١s',
      '1e3s',
      '1h30m',
      '1 s',
      ' 1s',
      '1s ',
      '0.1us',
      '9223372036854775808us',
    ]) {
      expect(elapsed.parse(value), isNull, reason: value);
    }
    for (final value in ['1.5d', '1.0mo', '0.1us', '1d 1d']) {
      expect(_calendar().parse(value), isNull, reason: value);
    }
  });

  test(
    'exact fractions and limits retain spelling and distinction of modes',
    () {
      final elapsed = _elapsed();
      for (final pair in [
        ('0.001ms', 1),
        ('0.000001s', 1),
        ('1d', 86400000000),
        ('60m', 3600000000),
      ]) {
        final value = elapsed.parse(pair.$1);
        expect(value, isNotNull, reason: pair.$1);
        expect(value!.draft, pair.$1);
        expect(value.microseconds, BigInt.from(pair.$2));
      }

      final period = _calendar(signed: true).parse('-1y 2mo 3w 4d 1.5h');
      expect(period, isNotNull);
      expect(period!.draft, '-1y 2mo 3w 4d 1.5h');
      expect(period.components, {
        'y': BigInt.from(-1),
        'mo': BigInt.from(-2),
        'w': BigInt.from(-3),
        'd': BigInt.from(-4),
      });
      expect(period.microseconds, BigInt.from(-5400000000));
      expect(
        elapsed.parse('9223372036854775807us')!.microseconds,
        BigInt.parse('9223372036854775807'),
      );
    },
  );

  test(
    'minimum and nonnegative rules apply without treating zero as cancellation',
    () {
      final input = _elapsed(minimumMicroseconds: 1);

      expect(input.parse('0s'), isNull);
      expect(input.parse('1us'), isNotNull);
      expect(_elapsed().parse('-1s'), isNull);
      expect(_calendar().parse('0d'), isNotNull);
    },
  );

  test('invalid drafts remain editable in both interaction modes', () async {
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      final output = await _projectionTranscript('1s 1s\r\x7f\x7f\x7f\r', mode);

      expect(output, contains('Invalid duration'));
    }
  });

  test('outcomes and initial values use projection prompt semantics', () async {
    ProjectionDurationInput component() => _elapsed(initialValue: '1s');

    final accepted = await component().prompt(
      _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.enter)]),
    );
    expect((accepted as Accepted<DurationValue>).value.draft, '1s');

    final cancelled = await component().prompt(
      _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]),
    );
    final interrupted = await component().prompt(
      _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
    );
    final ended = await component().prompt(
      _FakeSurface(const [], interaction: PromptSurfaceInteraction.linear),
    );

    expect(cancelled, isA<Cancelled<DurationValue>>());
    expect(interrupted, isA<Interrupted<DurationValue>>());
    expect(ended, isA<InputEnded<DurationValue>>());
    expect(() => _elapsed(initialValue: '1mo'), throwsArgumentError);
    expect(
      () => ProjectionDurationInput(
        'Span',
        durationMode: DurationInputMode.calendarRelative,
        minimumMicroseconds: 0,
      ),
      throwsArgumentError,
    );
  });

  test(
    'unit prefixes distinguish minutes milliseconds microseconds and months',
    () {
      final elapsed = _elapsed().parse('1m 1ms 1us');
      expect(elapsed, isNotNull);
      expect(elapsed!.microseconds, BigInt.from(60001001));

      final calendar = _calendar().parse('1mo 1m');
      expect(calendar, isNotNull);
      expect(calendar!.components['mo'], BigInt.one);
      expect(calendar.microseconds, BigInt.from(60000000));
    },
  );

  test('overflow checks include sums and calendar component magnitude', () {
    expect(_elapsed().parse('9223372036854775807us 1ms'), isNull);

    final calendar = _calendar();
    expect(calendar.parse('9223372036854775808y'), isNull);
    expect(calendar.parse('9223372036854775807y'), isNotNull);
  });
}
