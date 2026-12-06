import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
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

String _plainTranscript(String text) => text
    .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

void main() {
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

  test(
    'narrow range presentation wraps inside renderer-owned geometry',
    () async {
      final output = StringBuffer();
      final result = await TerminalSession.run(
        (session) => promptProjectionRangeSliderWithSession(
          session,
          label: 'Window',
          minimum: '0',
          maximum: '10',
          step: '1',
          precision: 0,
          initialLower: '3',
          initialUpper: '5',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
        ),
        source: ScriptedInput(
          Stream.value('\t\t\t\t\r'),
          output,
          outputProfile: _narrowProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<(String, String)>).value, ('3', '5'));
      final lines = _visibleLines(output.toString()).toList();
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(18), reason: line);
      }
      expect(lines.join(), contains('Lower: 3'));
      expect(lines.join(), contains('Upper: 5'));
    },
  );

  test(
    'renderer-owned range resize repaint does not accept the pair',
    () async {
      final keys = StreamController<String>();
      var watcherCancelled = false;
      final resized = StreamController<void>.broadcast(
        onCancel: () => watcherCancelled = true,
      );
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 16, rows: 6),
      );

      final pending = TerminalSession.run(
        (session) => promptProjectionRangeSliderWithSession(
          session,
          label: 'Window',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialLower: '3',
          initialUpper: '5',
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
      keys.add('\t');
      await pumpEventQueue();
      final beforeResize = output.length;

      resized.add(null);
      await pumpEventQueue();

      var completed = false;
      unawaited(pending.then((_) => completed = true));
      expect(output.length, greaterThan(beforeResize));
      final tail = _visibleLines(output.toString().substring(beforeResize))
          .toList();
      expect(tail.join(), contains('Focus: Upper'));
      for (final line in tail) {
        expect(line.length, lessThanOrEqualTo(16), reason: line);
      }
      await pumpEventQueue();
      expect(completed, isFalse, reason: 'a repaint must not submit the pair');

      keys.add('\t\t\t\r');
      expect((await pending as Accepted<(String, String)>).value, ('3', '5'));
      await keys.close();
      await resized.close();
      expect(watcherCancelled, isTrue);
    },
  );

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

    final rangeResult = await TerminalSession.run(
      (session) => promptProjectionRangeSliderWithSession(
        session,
        label: 'Window',
        minimum: '0',
        maximum: '10',
        step: '1',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(Stream.value('\t\t\t\t\r'), StringBuffer()),
      mode: PromptMode.rich,
    );

    expect(rangeResult, isA<Unavailable<(String, String)>>());
  });

  group('default theme projection path', () {
    test(
      'public rich slider editing keeps caret and outcome semantics',
      () async {
        final theme = public_api.PlainTheme(
          io: public_api.IoRecipe.scripted(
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
        io: public_api.IoRecipe.scripted(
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
      await awaitOutputContains(output, 'Help: Slider — Adjusting the value');
      input.add('\x1b');
      await awaitLoneEscape();
      await awaitOutputContains(output, 'Help dismissed');
      input.add('\t\x1bOP');
      await awaitOutputContains(output, 'Help: Slider — Editing the value');
      input.add('\x1b');
      await awaitLoneEscape();
      await awaitOutputContains(output, 'Help dismissed');
      input.add('\t\x1bOP');
      await awaitOutputContains(output, 'Help: Slider — Submit');
      input.add('\x1b');
      await awaitLoneEscape();
      await awaitOutputContains(output, 'Help dismissed');
      input.add('\x03');
      await input.close();

      expect(await pending, isA<public_api.Interrupted<String>>());
      final transcript = _plainTranscript(output.toString());
      expect(transcript, contains('Help: Slider — Adjusting the value'));
      expect(transcript, contains('Help: Slider — Editing the value'));
      expect(transcript, contains('Help: Slider — Submit'));
      expect(transcript, contains('Restrictions:'));
      expect(transcript, contains('Shortcuts:'));
      expect(transcript, contains('on the 1 grid'));
      expect(transcript, contains('between 0 and 2'));
    });

    test('public rich range modal help names endpoint stages', () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(
          input: input.stream,
          output: output,
          profile: _richProfile,
          supportsRich: true,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final pending = theme
          .rangeSlider(
            'Window',
            minimum: '0',
            maximum: '10',
            step: '1',
            minimumGap: '2',
          )
          .prompt();
      input.add('\x1bOP');
      await awaitOutputContains(output, 'Help: RangeSlider — Adjusting Lower');
      input.add('\x1b');
      await awaitLoneEscape();
      await awaitOutputContains(output, 'Help dismissed');
      input.add('\t\x1bOP');
      await awaitOutputContains(output, 'Help: RangeSlider — Adjusting Upper');
      input.add('\x1b');
      await awaitLoneEscape();
      input.add('\x03');
      await input.close();

      expect(await pending, isA<public_api.Interrupted<(String, String)>>());
      final transcript = _plainTranscript(output.toString());
      expect(transcript, contains('minimum gap 2'));
      expect(transcript, contains('pair is reviewed'));
    });

    test('public linear slider command help reaches the transcript', () async {
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(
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
      expect(output.toString(), contains('Help: Slider — Entering the value'));
      expect(output.toString(), contains('Restrictions:'));
      expect(output.toString(), contains('Commands:'));
      expect(output.toString(), contains('units dB'));
    });

    test('public linear range preserves endpoint roles and review', () async {
      final output = StringBuffer();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(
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
