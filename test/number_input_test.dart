import 'dart:async';
import 'dart:io';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_formatted_inputs.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

const _clearHelpCommand = '\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~';

Future<PromptResult<NumericAnswer?>> _promptNumber(
  String keys, {
  String label = 'Count',
  NumericConvention? convention,
  NumericConvention? Function()? conventionProvider,
  bool decimal = false,
  String? minimum,
  String? maximum,
  int? precision,
  bool required = true,
  PromptMode mode = PromptMode.linear,
  StringBuffer? output,
}) => TerminalSession.run(
  (session) => promptProjectionNumberInputWithSession(
    session,
    label: label,
    convention: convention,
    conventionProvider: conventionProvider,
    decimal: decimal,
    minimum: minimum,
    maximum: maximum,
    precision: precision,
    required: required,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    Stream.value(keys),
    output ?? StringBuffer(),
    outputProfile: mode == PromptMode.rich
        ? _richProfile
        : const OutputProfile(),
  ),
  mode: mode,
);

void main() {
  test('decimal input preserves exact decimal spelling and meaning', () async {
    const spelling = '9007199254740993.0123456789';
    final result = await _promptNumber(
      '$spelling\r',
      label: 'Amount',
      convention: NumericConvention.ascii(),
      decimal: true,
    );
    final answer = (result as Accepted<NumericAnswer?>).value!;
    expect(answer.spelling, spelling);
    expect(answer.coefficient, BigInt.parse('90071992547409930123456789'));
    expect(answer.scale, 10);

    final input = ProjectionNumberInput(
      'Amount',
      convention: NumericConvention.ascii(),
      decimal: true,
    );
    expect(input.validateValue('1e3', NumericConvention.ascii()), isNotNull);
  });

  test('exact decimal bounds and precision reject without rounding', () {
    final input = ProjectionNumberInput(
      'Amount',
      decimal: true,
      minimum: '9007199254740993.01',
      maximum: '9007199254740993.99',
      precision: 2,
    );
    final convention = NumericConvention.ascii();
    expect(input.validateValue('9007199254740993.02', convention), isNull);
    for (final value in [
      '9007199254740993.009',
      '9007199254740993.00',
      '9007199254740994.00',
    ]) {
      expect(input.validateValue(value, convention), isNotNull, reason: value);
    }
  });

  test('localized grouping and native digits require consistent syntax', () {
    final convention = NumericConvention(
      decimalSeparator: ',',
      groupingSeparator: '.',
      grouping: [3, 2],
      nativeDigits: '٠١٢٣٤٥٦٧٨٩',
    );
    final input = ProjectionNumberInput(
      'Amount',
      convention: convention,
      decimal: true,
    );
    for (final value in ['12.34.567,89', '١٢.٣٤.٥٦٧,٨٩', '1234567,89']) {
      expect(input.validateValue(value, convention), isNull, reason: value);
    }
    for (final value in [
      '1.234.567,89',
      '12.٣٤.567,89',
      '12.34,5.67',
      '12,34,56',
    ]) {
      expect(input.validateValue(value, convention), isNotNull, reason: value);
    }
  });

  test('rich and linear sessions use the same numeric validation', () async {
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      final result = await _promptNumber(
        '12\r',
        convention: NumericConvention.ascii(),
        mode: mode,
      );
      expect((result as Accepted<NumericAnswer?>).value?.spelling, '12');
    }
  });

  test('optional empty input returns absence rather than zero', () async {
    final result = await _promptNumber(
      '\r',
      label: 'Amount',
      convention: NumericConvention.ascii(),
      required: false,
    );
    expect((result as Accepted<NumericAnswer?>).value, isNull);
  });

  test('convention provider resolution is explicit and override wins', () {
    var resolutions = 0;
    NumericConvention? provider() {
      resolutions++;
      return NumericConvention.ascii();
    }

    final input = ProjectionNumberInput('Count', conventionProvider: provider);
    expect(input.resolveConvention(), isNotNull);
    expect(resolutions, 1);
    final override = ProjectionNumberInput(
      'Count',
      convention: NumericConvention.ascii(),
      conventionProvider: provider,
    );
    expect(override.resolveConvention(), isNotNull);
    expect(resolutions, 1);
    expect(
      ProjectionNumberInput(
        'Count',
        conventionProvider: () => null,
      ).resolveConvention(),
      isNull,
    );
  });

  test('ambiguous or nonnumeric conventions are rejected at construction', () {
    for (final digits in ['abcdefghij', '012345678a']) {
      expect(
        () => NumericConvention(
          decimalSeparator: '.',
          groupingSeparator: ',',
          grouping: [3],
          nativeDigits: digits,
        ),
        throwsArgumentError,
      );
    }
    expect(
      () => NumericConvention(
        decimalSeparator: '-',
        groupingSeparator: ',',
        grouping: [3],
        nativeDigits: '0123456789',
      ),
      throwsArgumentError,
    );
    expect(
      () => NumericConvention(
        decimalSeparator: '.',
        groupingSeparator: '1',
        grouping: [3],
        nativeDigits: '٠١٢٣٤٥٦٧٨٩',
      ),
      throwsArgumentError,
    );
  });

  test(
    'accepted answer exposes spelling separately from exact decimal meaning',
    () async {
      final convention = NumericConvention(
        decimalSeparator: ',',
        groupingSeparator: '.',
        grouping: [3],
        nativeDigits: '٠١٢٣٤٥٦٧٨٩',
      );
      final result = await _promptNumber(
        '١.٢٣٤,٥٠\r',
        label: 'Amount',
        convention: convention,
        decimal: true,
      );
      final answer = (result as Accepted<NumericAnswer?>).value!;
      expect(answer.spelling, '١.٢٣٤,٥٠');
      expect(answer.coefficient, BigInt.from(123450));
      expect(answer.scale, 2);
    },
  );

  test(
    'configured trailing negative sign is required for negative numbers',
    () async {
      final convention = NumericConvention(
        decimalSeparator: '.',
        groupingSeparator: ',',
        grouping: [3],
        nativeDigits: '0123456789',
        negativeSign: '~',
        negativePattern: NumericNegativePattern.trailing,
      );
      final input = ProjectionNumberInput('Count', convention: convention);
      expect(input.validateValue('123~', convention), isNull);
      for (final text in ['-123', '~123', '123-', '123~~']) {
        expect(input.validateValue(text, convention), isNotNull, reason: text);
      }
      final result = await _promptNumber('123~\r', convention: convention);
      expect(
        (result as Accepted<NumericAnswer?>).value!.coefficient,
        BigInt.from(-123),
      );
    },
  );

  test(
    'system default resolves effective numeric settings',
    () async {
      final result = await _promptNumber('123\r');
      expect(
        (result as Accepted<NumericAnswer?>).value!.coefficient,
        BigInt.from(123),
      );
    },
    skip: (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
        ? false
        : 'requires a desktop host',
  );

  test('macOS system default keeps a leading negative sign', () async {
    final result = await _promptNumber('-123\r');
    expect(result, isA<Accepted<NumericAnswer?>>(), reason: '$result');
    expect(
      (result as Accepted<NumericAnswer?>).value!.coefficient,
      BigInt.from(-123),
    );
  }, skip: Platform.isMacOS ? false : 'requires a macOS host');

  test(
    'Linux resolves non-C LC_NUMERIC conventions and category precedence',
    () async {
      final installed = Process.runSync('locale', ['-a']);
      if (installed.exitCode != 0) {
        fail('locale prerequisite missing: `locale -a` is unavailable');
      }
      final locale = installed.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .firstWhere(
            (name) =>
                name.toLowerCase().startsWith('de_de.') ||
                name.toLowerCase().startsWith('fr_fr.'),
            orElse: () => '',
          );
      if (locale.isEmpty) {
        fail(
          'locale prerequisite missing: no de_DE or fr_FR locale installed; '
          'provision one (for example `sudo locale-gen de_DE.UTF-8`)',
        );
      }
      for (final environment in [
        {'LC_ALL': locale, 'LC_NUMERIC': 'C', 'LANG': 'C'},
        {'LC_ALL': '', 'LC_NUMERIC': locale, 'LANG': 'C'},
      ]) {
        final result = await Process.run(Platform.resolvedExecutable, [
          'run',
          'test/number_input_preferences_app.dart',
          '1.234,5',
        ], environment: environment);
        expect(result.stderr.toString(), isEmpty);
        expect(result.stdout.toString().trim(), '12345:1');
      }
    },
    skip: Platform.isLinux ? false : 'requires a Linux host',
  );

  test(
    'editing keeps the active convention compact and offers examples in help',
    () async {
      final output = StringBuffer();
      await _promptNumber(
        '/help\r${_clearHelpCommand}12\r',
        convention: NumericConvention.ascii(),
        output: output,
      );
      expect(output.toString(), contains('decimal separator .'));
      expect(output.toString(), contains('grouping separator ,'));
      expect(output.toString(), contains('negative example -123'));
    },
  );

  test('all accepted forms and required state are disclosed with concrete examples', () async {
    final output = StringBuffer();
    await _promptNumber(
      '/help\r${_clearHelpCommand}1234567,89\r',
      label: 'Amount',
      convention: NumericConvention(
        decimalSeparator: ',',
        groupingSeparator: '.',
        grouping: [3, 2],
        nativeDigits: '٠١٢٣٤٥٦٧٨٩',
        negativeSign: '−',
        negativePattern: NumericNegativePattern.trailingSpace,
      ),
      decimal: true,
      precision: 2,
      output: output,
    );
    final text = output.toString();
    for (final disclosure in [
      'Required',
      'ASCII digits 0123456789',
      'native digits ٠١٢٣٤٥٦٧٨٩',
      'ungrouped example 1234567,89',
      'grouped example 12.34.567,89',
      'native example ١٢.٣٤.٥٦٧,٨٩',
      'positive example 1234567,89',
      'negative example 1234567,89 −',
      'maximum 2 decimal places',
    ]) {
      expect(text, contains(disclosure));
    }
  });

  test('optional state is disclosed before editing', () async {
    final output = StringBuffer();
    await _promptNumber(
      '\r',
      convention: NumericConvention.ascii(),
      required: false,
      output: output,
    );
    expect(output.toString(), contains('Optional'));
  });

  test('format constraints are available in component help', () async {
    final output = StringBuffer();
    await _promptNumber(
      '/help\r${_clearHelpCommand}1\r',
      label: 'Amount',
      convention: NumericConvention.ascii(),
      decimal: true,
      minimum: '0.01',
      maximum: '10.00',
      precision: 2,
      output: output,
    );
    expect(output.toString(), contains('decimal mode'));
    expect(output.toString(), contains('minimum 0.01'));
    expect(output.toString(), contains('maximum 10.00'));
    expect(output.toString(), contains('maximum 2 decimal places'));
  });

  test('preference changes do not reinterpret an active draft', () async {
    var current = NumericConvention.ascii();
    NumericConvention? provider() => current;
    final stream = StreamController<String>();
    final output = StringBuffer();
    final pending = TerminalSession.run(
      (session) => promptProjectionNumberInputWithSession(
        session,
        label: 'Amount',
        decimal: true,
        conventionProvider: provider,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(stream.stream, output),
      mode: PromptMode.linear,
    );
    stream.add('1,234');
    await Future<void>.delayed(Duration.zero);
    current = NumericConvention(
      decimalSeparator: ',',
      groupingSeparator: '.',
      grouping: [3],
      nativeDigits: '0123456789',
    );
    stream.add('\r');
    final answer = (await pending as Accepted<NumericAnswer?>).value!;
    expect(answer.coefficient, BigInt.from(1234));
    expect(answer.scale, 0);
    await stream.close();

    final nextInput = ProjectionNumberInput(
      'Amount',
      decimal: true,
      conventionProvider: provider,
    );
    final canonical = nextInput.resolveConvention()!.canonical('1,234', true)!;
    expect(canonical, '1.234');
  });

  test(
    'an ungrouped-only convention rejects all grouping separators',
    () async {
      final convention = NumericConvention(
        decimalSeparator: '.',
        groupingSeparator: '',
        grouping: [],
        nativeDigits: '0123456789',
      );
      final input = ProjectionNumberInput(
        'Amount',
        convention: convention,
        decimal: true,
      );
      expect(input.validateValue('1234.5', convention), isNull);
      expect(input.validateValue('1,234.5', convention), isNotNull);
      final output = StringBuffer();
      await _promptNumber(
        '/help\r${_clearHelpCommand}1\r',
        label: 'Amount',
        convention: convention,
        decimal: true,
        output: output,
      );
      expect(output.toString(), contains('grouping not supported'));
    },
  );

  test('integer input rejects decimal and non-base-ten forms', () {
    final input = ProjectionNumberInput('Count');
    final convention = NumericConvention.ascii();
    for (final value in ['1.0', '1e3', '0xff', 'NaN', 'Infinity', '2%', '']) {
      expect(input.validateValue(value, convention), isNotNull, reason: value);
    }
  });
}
