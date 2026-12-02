import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/testing/compat_api.dart';
import 'package:trelis/src/text_input.dart'
    show
        promptProjectionRangeSliderWithSession,
        promptProjectionSliderWithSession;

import 'support/bounded_wait.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 40, rows: 8),
);

final _narrowProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 18, rows: 6),
);

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._dimensions);

  @override
  final Stream<void> notifications;
  final ({int columns, int rows})? Function() _dimensions;

  @override
  ({int columns, int rows})? readDimensions() => _dimensions();

  @override
  Duration get fallbackInterval => const Duration(days: 1);
}

Iterable<String> _visibleLines(String text) => text
    .split('\n')
    .map(
      (line) => line
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split('\r')
          .last,
    )
    .where((line) => line.isNotEmpty);

Future<(PromptResult<String>, String)> _legacySlider(String keys) async {
  final output = StringBuffer();
  final result = await TerminalSession.run(
    (session) => Slider(
      'Volume',
      minimum: '0',
      maximum: '1',
      step: '0.2',
      initialValue: '0.4',
    ).prompt(session: session),
    source: ScriptedInput(
      Stream.value(keys),
      output,
      outputProfile: _richProfile,
    ),
    mode: PromptMode.rich,
  );
  return (result, output.toString());
}

Future<(PromptResult<String>, String)> _projectionSlider(String keys) async {
  final output = StringBuffer();
  final result = await TerminalSession.run(
    (session) => promptProjectionSliderWithSession(
      session,
      label: 'Volume',
      minimum: '0',
      maximum: '1',
      step: '0.2',
      initialValue: '0.4',
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ),
    source: ScriptedInput(
      Stream.value(keys),
      output,
      outputProfile: _richProfile,
    ),
    mode: PromptMode.rich,
  );
  return (result, output.toString());
}

Future<(PromptResult<(String, String)>, String)> _legacyRange(
  String keys,
) async {
  final output = StringBuffer();
  final result = await TerminalSession.run(
    (session) => RangeSlider(
      'Window',
      minimum: '0',
      maximum: '10',
      step: '1',
      minimumGap: '2',
      initialLower: '3',
      initialUpper: '5',
    ).prompt(session: session),
    source: ScriptedInput(
      Stream.value(keys),
      output,
      outputProfile: _richProfile,
    ),
    mode: PromptMode.rich,
  );
  return (result, output.toString());
}

Future<(PromptResult<(String, String)>, String)> _projectionRange(
  String keys,
) async {
  final output = StringBuffer();
  final result = await TerminalSession.run(
    (session) => promptProjectionRangeSliderWithSession(
      session,
      label: 'Window',
      minimum: '0',
      maximum: '10',
      step: '1',
      minimumGap: '2',
      initialLower: '3',
      initialUpper: '5',
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ),
    source: ScriptedInput(
      Stream.value(keys),
      output,
      outputProfile: _richProfile,
    ),
    mode: PromptMode.rich,
  );
  return (result, output.toString());
}

void main() {
  group('scripted slider parity oracle', () {
    test('rich slider adjustment and submission match byte-for-byte', () async {
      const keys = '\x1b[C\t\t\r';
      final legacy = await _legacySlider(keys);
      final projection = await _projectionSlider(keys);

      expect((projection.$1 as Accepted<String>).value, '0.6');
      expect((legacy.$1 as Accepted<String>).value, '0.6');
      expect(projection.$2, legacy.$2);
    });

    test(
      'rich range focus navigation and submission match byte-for-byte',
      () async {
        const keys = '\t\t\t\t\r';
        final legacy = await _legacyRange(keys);
        final projection = await _projectionRange(keys);

        expect((projection.$1 as Accepted<(String, String)>).value, ('3', '5'));
        expect((legacy.$1 as Accepted<(String, String)>).value, ('3', '5'));
        expect(projection.$2, legacy.$2);
      },
    );
  });

  test(
    'narrow slider presentation wraps inside renderer-owned geometry',
    () async {
      final output = StringBuffer();
      final result = await TerminalSession.run(
        (session) => promptProjectionSliderWithSession(
          session,
          label: 'Volume',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialValue: '4',
          units: 'dB',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('\t\t\r'),
          output,
          outputProfile: _narrowProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<String>).value, '4');
      final lines = _visibleLines(output.toString()).toList();
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(18), reason: line);
      }
      expect(lines.join(' '), contains('units dB'));
      expect(lines.join(' '), contains('Focus: Submit'));
    },
  );

  test('renderer-owned resize repaint preserves the adjusted value', () async {
    final keys = StreamController<String>();
    var watcherCancelled = false;
    final resized = StreamController<void>.broadcast(
      onCancel: () => watcherCancelled = true,
    );
    final output = StringBuffer();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 14, rows: 5),
    );

    final pending = TerminalSession.run(
      (session) => promptProjectionSliderWithSession(
        session,
        label: 'Volume',
        minimum: '0',
        maximum: '10',
        step: '1',
        initialValue: '4',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: _richProfile,
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    keys.add('\x1b[C');
    await pumpEventQueue();
    final beforeResize = output.length;

    resized.add(null);
    await pumpEventQueue();

    expect(output.length, greaterThan(beforeResize));
    final tail = _visibleLines(output.toString().substring(beforeResize))
        .toList();
    expect(tail.join(), contains('Focus: Slider'));
    for (final line in tail) {
      expect(line.length, lessThanOrEqualTo(14), reason: line);
    }

    keys.add('\t\t\r');
    expect((await pending as Accepted<String>).value, '5');
    await keys.close();
    await resized.close();
    expect(watcherCancelled, isTrue);
  });

  test('undeclared rich output remains an unavailable outcome', () async {
    final result = await TerminalSession.run(
      (session) => promptProjectionSliderWithSession(
        session,
        label: 'Volume',
        minimum: '0',
        maximum: '10',
        step: '1',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(Stream.value('\t\t\r'), StringBuffer()),
      mode: PromptMode.rich,
    );

    expect(result, isA<Unavailable<String>>());
  });
}
