import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/bounded_wait.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

Future<PromptResult<ColorValue?>> _promptColor({
  String keys = '\r',
  Stream<String>? input,
  String initialValue = '',
  bool required = true,
  PromptMode mode = PromptMode.rich,
  StringBuffer? output,
}) => TerminalSession.run(
  (session) => promptProjectionColorInputWithSession(
    session,
    label: 'Color',
    required: required,
    initialValue: initialValue,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    input ?? Stream.value(keys),
    output ?? StringBuffer(),
    outputProfile: mode == PromptMode.rich
        ? _richProfile
        : const OutputProfile(),
  ),
  mode: mode,
);

const f2 = '\x1bOQ';
const f2tilde = '\x1b[12~';
const f1 = '\x1bOP';
const esc = '\x1b';
const tab = '\t';
const up = '\x1b[A';
const down = '\x1b[B';

void main() {
  group('rich F2 mode cycling', () {
    test(
      'valid hex text converts into RGB cells and accepts RgbColorValue',
      () async {
        final out = StringBuffer();
        final result = await _promptColor(keys: '#ff8000$f2\r', output: out);
        final value = (result as Accepted<ColorValue?>).value;
        expect(value, isA<RgbColorValue>());
        final rgb = value! as RgbColorValue;
        expect(rgb.r, closeTo(255, 1e-9));
        expect(rgb.g, closeTo(128, 1e-9));
        expect(rgb.b, closeTo(0, 1e-9));
        expect(rgb.source, 'rgb(255 128 0)');
      },
    );

    test('empty draft opens empty cells; required blocks submission', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '$f2\r255${tab}0${tab}0\r',
        output: out,
      );
      expect(result, isA<Accepted<ColorValue?>>());
      expect(out.toString(), contains("'red' is required"));
    });

    test('empty cells accept null when not required', () async {
      final result = await _promptColor(keys: '$f2\r', required: false);
      expect((result as Accepted<ColorValue?>).value, isNull);
    });

    test(
      'invalid draft refuses the switch with a notice and stays in text',
      () async {
        final out = StringBuffer();
        final result = await _promptColor(
          keys: 'notacolor$f2\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f#fff\r',
          output: out,
        );
        expect((result as Accepted<ColorValue?>).value!.source, '#fff');
        expect(out.toString(), contains('Cannot switch to RGB cells'));
      },
    );

    test('RGB converts to HSL and back to text losslessly enough', () async {
      final out = StringBuffer();
      // #ff8000 -> rgb cells -> hsl cells -> text mode submits hsl(...) text.
      final result = await _promptColor(
        keys: '#ff8000$f2$f2$f2\r',
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value;
      expect(value, isA<HslColorValue>());
      final hsl = value! as HslColorValue;
      expect(hsl.hue, closeTo(30.1176, 1e-3));
      expect(hsl.saturation, closeTo(100, 1e-6));
      expect(hsl.lightness, closeTo(50, 1e-6));
    });

    test('incomplete HSL cells refuse return to text with a notice', () async {
      final out = StringBuffer();
      // Open rgb cells empty, cycle to hsl (empty maps to empty), type only
      // hue, then f2 refuses because saturation/lightness are missing.
      final result = await _promptColor(
        keys:
            '$f2$f2'
            '30'
            '$f2'
            '$esc$esc',
        output: out,
      );
      expect(result, isA<Cancelled<ColorValue?>>());
      expect(out.toString(), contains('Cannot return to free text'));
    });
  });

  group('rich cell editing', () {
    test('typing, tabbing and stepping assemble the color', () async {
      // Enter rgb cells empty; type 255, tab, type 128, tab, type 0, submit.
      final result = await _promptColor(
        keys:
            '$f2'
            '255'
            '$tab'
            '128'
            '$tab'
            '0'
            '\r',
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(value.g, closeTo(128, 1e-9));
      expect(value.b, closeTo(0, 1e-9));
      expect(value.alpha, 1.0);
      expect(value.source, 'rgb(255 128 0)');
    });

    test('alpha cell fills the slash segment', () async {
      final result = await _promptColor(
        keys:
            '$f2'
            '255'
            '$tab'
            '0'
            '$tab'
            '0'
            '$tab'
            '0.5'
            '\r',
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.alpha, closeTo(0.5, 1e-9));
      expect(value.source, 'rgb(255 0 0 / 0.5)');
    });

    test('up and down step the focused cell clamped and wrapping', () async {
      // rgb mode, empty red cell: Up starts at 0; Down wraps nothing (clamps).
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '$f2$up$up$tab$down$tab$up\r',
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(1, 1e-9));
      expect(value.g, closeTo(255, 1e-9)); // empty + Down starts at top
      expect(value.b, closeTo(0, 1e-9));
    });

    test('hue stepping wraps modulo 360', () async {
      // hsl mode: focus hue, press Down on empty -> 359.
      final result = await _promptColor(
        keys:
            '$f2$f2$down'
            '$tab'
            '50'
            '$tab'
            '50'
            '\r',
      );
      final value = (result as Accepted<ColorValue?>).value! as HslColorValue;
      expect(value.hue, closeTo(359, 1e-9));
    });

    test('enter validates and focuses the first offending cell', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys:
            '$f2'
            '999'
            '$tab'
            '0'
            '$tab'
            '0'
            '\r'
            '\x7f\x7f\x7f'
            '255'
            '\r',
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(out.toString(), contains('out of range'));
    });

    test('smart paste of a full color populates every cell', () async {
      final result = await _promptColor(keys: '$f2\x1b[200~#ff8000\x1b[201~\r');
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(value.g, closeTo(128, 1e-9));
    });

    test('pasting a single number inserts into the focused cell', () async {
      final result = await _promptColor(
        keys:
            '$f2\x1b[200~255\x1b[201~$tab'
            '0'
            '$tab'
            '0'
            '\r',
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
    });

    test('f2 tilde spelling also cycles modes', () async {
      final result = await _promptColor(keys: '#ff8000$f2tilde\r');
      expect((result as Accepted<ColorValue?>).value, isA<RgbColorValue>());
    });
  });

  group('rich help and cancellation', () {
    test('F1 help names the active mode and F2', () async {
      final out = StringBuffer();
      final controller = StreamController<String>();
      final future = _promptColor(input: controller.stream, output: out);
      controller.add(f1);
      await awaitOutputContains(out, 'F2');
      await awaitOutputContains(out, 'text mode');
      controller.add(esc); // dismiss help
      controller.add(f2); // -> rgb cells
      controller.add(f1);
      await awaitOutputContains(out, 'RGB cells');
      await awaitOutputContains(out, 'Up/Down');
      controller.add(esc);
      controller.add(esc);
      final result = await future.timeout(const Duration(seconds: 5));
      await controller.close();
      expect(result, isA<Cancelled<ColorValue?>>());
    });

    test('help does not mutate draft, mode, focus or caret', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '#ff8000$f2$f1$esc\r',
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
    });
  });

  group('linear /rgb and /hsl commands', () {
    test('/rgb walks the cells and submits RgbColorValue', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/rgb\r255\r128\r0\r\r',
        mode: PromptMode.linear,
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(value.g, closeTo(128, 1e-9));
      expect(value.alpha, 1.0);
      expect(value.source, 'rgb(255 128 0)');
    });

    test('/hsl submits HslColorValue with exact channels', () async {
      final result = await _promptColor(
        keys: '/hsl\r200\r50\r40\r0.25\r',
        mode: PromptMode.linear,
      );
      final value = (result as Accepted<ColorValue?>).value! as HslColorValue;
      expect(value.hue, closeTo(200, 1e-9));
      expect(value.saturation, closeTo(50, 1e-9));
      expect(value.lightness, closeTo(40, 1e-9));
      expect(value.alpha, closeTo(0.25, 1e-9));
      expect(value.source, 'hsl(200 50% 40% / 0.25)');
    });

    test('invalid cell entry is retained for correction', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/rgb\r999\r\x7f\x7f\x7f255\r128\r0\r\r',
        mode: PromptMode.linear,
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(out.toString(), contains('out of range'));
    });

    test('required cell cannot stay empty', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/rgb\r\r255\r128\r0\r\r',
        mode: PromptMode.linear,
        output: out,
      );
      final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
      expect(value.r, closeTo(255, 1e-9));
      expect(out.toString(), contains("'red' is required"));
    });

    test('/text during step entry returns to free text', () async {
      final result = await _promptColor(
        keys: '/rgb\r/text\r#00ff00\r',
        mode: PromptMode.linear,
      );
      final value = (result as Accepted<ColorValue?>).value!;
      expect(value, isA<HexColorValue>());
      expect(value.source, '#00ff00');
    });

    test('escape during step entry returns to free text', () async {
      final result = await _promptColor(
        keys: '/rgb\r$esc#00ff00\r',
        mode: PromptMode.linear,
      );
      final value = (result as Accepted<ColorValue?>).value!;
      expect(value.source, '#00ff00');
    });

    test('/cancel during step entry cancels the prompt', () async {
      final result = await _promptColor(
        keys: '/rgb\r/cancel\r',
        mode: PromptMode.linear,
      );
      expect(result, isA<Cancelled<ColorValue?>>());
    });

    test('escape in free-text mode cancels the prompt', () async {
      final controller = StreamController<String>();
      final future = _promptColor(
        input: controller.stream,
        mode: PromptMode.linear,
      );
      controller.add(esc);
      final result = await future.timeout(const Duration(seconds: 5));
      await controller.close();
      expect(result, isA<Cancelled<ColorValue?>>());
    });

    test('/help in linear mode names rgb and hsl commands', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/help\r/cancel\r',
        mode: PromptMode.linear,
        output: out,
      );
      expect(result, isA<Cancelled<ColorValue?>>());
      final text = out.toString();
      expect(text, contains('/rgb'));
      expect(text, contains('/hsl'));
      expect(text, contains('Restrictions:'));
    });

    test('/help during step entry names the current cell', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/rgb\r/help\r/cancel\r',
        mode: PromptMode.linear,
        output: out,
      );
      expect(result, isA<Cancelled<ColorValue?>>());
      expect(out.toString(), contains('red 1/4'));
    });
  });

  group('review regressions', () {
    test(
      'rich mid-cell caret keeps the closing frame after the cell',
      () async {
        // Caret between the two digits of "25": the row must read [>25<],
        // never [>2<]5 (closing frame written before the after-caret text).
        final controller = StreamController<String>();
        final out = StringBuffer();
        final future = TerminalSession.run(
          (session) => promptProjectionColorInputWithSession(
            session,
            label: 'Color',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            controller.stream,
            out,
            outputProfile: OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 100, rows: 30),
            ),
          ),
        );
        controller.add('\x1bOQ25\x1b[D');
        await awaitOutputContains(out, '[>2');
        controller.add('\t128\t0\r');
        final result = await future;
        expect(result, isA<Accepted<ColorValue?>>());
        // The terminal row is written as before+caret-save+after+restore, so
        // visible row content is the escape-stripped concatenation. A closing
        // frame written into the before-buffer would surface as [>2<]5.
        final visibleRows = out.toString().replaceAll(
          RegExp(r'\x1b\[[0-9;]*[A-Za-z]|\x1b.'),
          '',
        );
        expect(visibleRows, isNot(contains('[>2<]5')));
      },
    );

    test('linear F1 prints structured help and preserves the draft', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '#fff$f1\r',
        mode: PromptMode.linear,
        output: out,
      );
      expect(result, isA<Accepted<ColorValue?>>());
      final value = (result as Accepted<ColorValue?>).value!;
      expect(value.red, closeTo(1, 1e-9));
      expect(out.toString(), contains('Restrictions:'));
    });

    test('linear F1 during /rgb step entry names the current cell', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: '/rgb\r255\r${f1}128\r0\r\r',
        mode: PromptMode.linear,
        output: out,
      );
      expect(result, isA<Accepted<ColorValue?>>());
      expect(out.toString(), contains('green'));
    });
  });
}
