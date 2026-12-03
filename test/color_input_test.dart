import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/formatted_values.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_formatted_inputs.dart';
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
  PromptMode mode = PromptMode.linear,
  StringBuffer? output,
  bool supportsRich = true,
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
    outputProfile: mode == PromptMode.rich && supportsRich
        ? _richProfile
        : const OutputProfile(),
    supportsRich: supportsRich,
  ),
  mode: mode,
);

void _expectChannels(ColorValue value, List<double> expected, String reason) {
  for (final (actual, wanted) in [
    (value.red, expected[0]),
    (value.green, expected[1]),
    (value.blue, expected[2]),
    (value.alpha, expected[3]),
  ]) {
    expect(actual, closeTo(wanted, 1e-12), reason: reason);
  }
}

void main() {
  test('invalidated draft explicitly withdraws previous preview', () async {
    final controller = StreamController<String>();
    final out = StringBuffer();
    final future = _promptColor(
      input: controller.stream,
      initialValue: '#fff',
      output: out,
    );
    controller.add('x');
    await awaitOutputContains(out, 'Preview unavailable');
    controller.add('/cancel\r');
    await controller.close();
    await future;
  });

  test('accepted source can be supplied as an editable default', () async {
    const source = 'rgba(12.345678 10 20 / 0.123456789)';
    final first = (await _promptColor(
      keys: '$source\r',
      mode: PromptMode.rich,
    ) as Accepted<ColorValue?>).value!;
    final result = await _promptColor(
      initialValue: first.source,
      mode: PromptMode.rich,
    );
    final again = (result as Accepted<ColorValue?>).value!;
    expect(again.source, source);
    expect(again.red, first.red);
    expect(again.alpha, first.alpha);
  });

  test('cancellation and unsupported rich preserve prompt semantics', () async {
    expect(
      await _promptColor(keys: '/cancel\r'),
      isA<Cancelled<ColorValue?>>(),
    );
    final out = StringBuffer();
    expect(
      await _promptColor(
        keys: 'red\r',
        mode: PromptMode.rich,
        output: out,
        supportsRich: false,
      ),
      isA<Unavailable<ColorValue?>>(),
    );
    expect(out.toString(), isEmpty);
  });

  test('normalized hue is previewed before submission', () async {
    final controller = StreamController<String>();
    final out = StringBuffer();
    final future = _promptColor(
      input: controller.stream,
      initialValue: 'hsl(480 100% 50%)',
      output: out,
    );
    await Future<void>.delayed(Duration.zero);
    expect(out.toString(), contains('Hue: 120'));
    controller.add('\r');
    expect(await future, isA<Accepted<ColorValue?>>());
    await controller.close();
  });

  test('declared hex, legacy and modern forms are interpreted', () {
    final examples = <String, List<double>>{
      '#f00': [1, 0, 0, 1],
      '#ff000080': [1, 0, 0, 128 / 255],
      'rgb(100% 0 0 / 50%)': [1, 0, 0, .5],
      'rgba(255, 0, 0, .25)': [1, 0, 0, .25],
      'rgb(100%, 0%, 0%)': [1, 0, 0, 1],
      'hsl(-240, 100%, 50%)': [0, 1, 0, 1],
      'hsla(.5turn, 100%, 50%, 25%)': [0, 1, 1, .25],
      'hsl(200grad 100% 50%)': [0, 1, 1, 1],
      'blue': [0, 0, 1, 1],
    };
    for (final entry in examples.entries) {
      final value = parseSRGBColor(entry.key)!;
      expect(value.source, entry.key);
      _expectChannels(value, entry.value, entry.key);
    }
  });

  test('invalid values are not repaired or clamped', () {
    final input = ProjectionColorInput('Color');
    for (final invalid in [
      'rgb(1. 2 3)',
      'rgb(1 2 3)',
      '#12345',
      'rgb(256 0 0)',
      'rgb(-1 0 0)',
      'rgb(1 2 3 / 101%)',
      'rgb(10%, 5, 0%)',
      'hsl(10 101% 50%)',
      'hsl(0 1% -1%)',
      'hsl(0 50% 50% / -1)',
      'currentcolor',
      'var(--c)',
      'color(display-p3 1 0 0)',
      'rgb(from red r g b)',
      'rgb(calc(1) 0 0)',
    ]) {
      expect(input.textInput().validate!(invalid), isNotNull, reason: invalid);
    }
    expect(
      () => ProjectionColorInput('Color', initialValue: 'rgb(999 0 0)'),
      throwsArgumentError,
    );
  });

  for (final mode in [PromptMode.rich, PromptMode.linear]) {
    test('$mode retains an invalid draft for correction', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        keys: 'rgb(256 0 0)\r\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f\x7f#fff\r',
        mode: mode,
        output: out,
      );
      expect((result as Accepted<ColorValue?>).value!.source, '#fff');
      expect(out.toString(), contains('Enter a valid sRGB color'));
    });

    test('$mode gives textual alpha and cyclic hue preview', () async {
      final out = StringBuffer();
      final result = await _promptColor(
        initialValue: 'hsl(480deg 100% 50% / .5)',
        mode: mode,
        output: out,
      );
      expect(result, isA<Accepted<ColorValue?>>());
      expect(out.toString(), contains('Hue: 120'));
      expect(out.toString(), contains('Alpha: 0.5'));
      expect(out.toString(), contains('approximate'));
    });
  }

  test('named transparent is a value distinct from optional absence', () async {
    final transparent = (await _promptColor(
      keys: 'transparent\r',
      required: false,
    ) as Accepted<ColorValue?>).value!;
    expect(transparent.alpha, 0);
    final empty =
        (await _promptColor(required: false) as Accepted<ColorValue?>).value;
    expect(empty, isNull);
    final named = parseSRGBColor('RebeccaPurple')!;
    expect(named.red, closeTo(102 / 255, 1e-12));
  });

  test('HSL wraps hue while retaining expression and alpha', () {
    final value = parseSRGBColor('hsl(480deg 100% 50% / .5)')!;
    expect(value.source, 'hsl(480deg 100% 50% / .5)');
    expect(value.red, closeTo(0, 1e-12));
    expect(value.green, closeTo(1, 1e-12));
    expect(value.alpha, .5);
  });

  test('modern RGB preserves fractional channels and alpha', () {
    final value = parseSRGBColor('rgb(12.5 20 30 / 25%)')!;
    expect(value.red, closeTo(12.5 / 255, 1e-12));
    expect(value.alpha, .25);
  });

  test('alpha-last hex preserves source and transparency', () {
    final value = parseSRGBColor('#1234')!;
    expect(value.source, '#1234');
    expect(value.red, closeTo(17 / 255, 1e-12));
    expect(value.alpha, closeTo(68 / 255, 1e-12));
  });
}
