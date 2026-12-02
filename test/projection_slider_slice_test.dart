import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/testing/compat_api.dart';
import 'package:trelis/trelis.dart' as public_api;
import 'package:trelis/src/interaction_resolution.dart';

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
  group('temporary scripted slider parity oracle', () {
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
    expect(tail.join(), contains('Value: 5'));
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

  group('default theme projection path', () {
    test(
      'public rich slider editing keeps caret and outcome semantics',
      () async {
        final theme = public_api.PlainTheme(
          io: public_api.TerminalEnvironment.scripted(
            input: Stream.value('\t\r\x1b[D\x7f3\r\t\r'),
            output: StringBuffer(),
            profile: _richProfile,
            supportsRich: true,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );

        final result = await theme
            .slider(
              'S',
              minimum: '0',
              maximum: '99',
              step: '1',
              initialValue: '12',
            )
            .prompt();

        expect((result as public_api.Accepted<String>).value, '32');
      },
    );

    test('public rich slider modal help is session coordinated', () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.TerminalEnvironment.scripted(
          input: input.stream,
          output: output,
          profile: _richProfile,
          supportsRich: true,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final pending = theme
          .slider('S', minimum: '0', maximum: '2', step: '1')
          .prompt();
      input.add('\x1bOP');
      await awaitOutputContains(output, 'Help: Adjusting the value');
      input.add('\x1b');
      await awaitLoneEscape();
      await awaitOutputContains(output, 'Help dismissed');
      input.add('\x03');
      await input.close();

      expect(await pending, isA<public_api.Interrupted<String>>());
    });

    test('public linear slider command help reaches the transcript', () async {
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.TerminalEnvironment.scripted(
          input: Stream.value('/help\r/cancel\r'),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
          environment: const {'NO_COLOR': '1'},
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme
          .slider(
            'Level',
            minimum: '0',
            maximum: '1',
            step: '0.1',
            precision: 1,
            units: 'dB',
          )
          .prompt();

      expect(result, isA<public_api.Cancelled<String>>());
      expect(output.toString(), contains('Help: Entering the value'));
      expect(output.toString(), contains('units dB'));
    });

    test('public linear range preserves endpoint roles and review', () async {
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.TerminalEnvironment.scripted(
          input: Stream.value('8\r2\r\x7f1\r\r\r'),
          output: output,
          profile: const OutputProfile(glyphs: GlyphSet.ascii),
          environment: const {'NO_COLOR': '1'},
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme
          .rangeSlider('R', minimum: '0', maximum: '10', step: '1')
          .prompt();

      expect((result as public_api.Accepted<(String, String)>).value, (
        '1',
        '2',
      ));
      expect(output.toString(), contains('must remain ordered'));
    });
  });

  test(
    'renderer owns colour and glyph interpretation from the output profile',
    () async {
      final palette = ColorThemes.terminalDefault.copyWith(
        foreground: TerminalColor.rgb(200, 100, 50),
      );
      final colored = StringBuffer();
      await TerminalSession.run(
        (session) => promptProjectionSliderWithSession(
          session,
          label: 'Volume',
          minimum: '0',
          maximum: '1',
          step: '1',
          initialValue: '0',
          colors: palette,
          structure: PromptStructure.box,
        ),
        source: ScriptedInput(
          Stream.value('\t\t\r'),
          colored,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            styles: CapabilitySupport.supported,
            colorDepth: ColorDepth.rgb,
            glyphs: GlyphSet.unicode,
            geometry: OutputGeometry.fixed(columns: 40, rows: 8),
          ),
        ),
        mode: PromptMode.rich,
      );
      expect(colored.toString(), contains('\x1b[38;2;200;100;50;'));
      expect(colored.toString(), contains('┌'));

      final ascii = StringBuffer();
      await TerminalSession.run(
        (session) => promptProjectionSliderWithSession(
          session,
          label: 'Volume',
          minimum: '0',
          maximum: '1',
          step: '1',
          initialValue: '0',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.box,
        ),
        source: ScriptedInput(
          Stream.value('\t\t\r'),
          ascii,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            glyphs: GlyphSet.ascii,
            geometry: OutputGeometry.fixed(columns: 40, rows: 8),
          ),
        ),
        mode: PromptMode.rich,
      );
      expect(ascii.toString(), contains('+'));
      expect(ascii.toString(), isNot(contains('┌')));
    },
  );
}
