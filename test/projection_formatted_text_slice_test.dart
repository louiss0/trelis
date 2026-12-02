import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show
        projectionColorInputSliceEnabled,
        projectionEmailInputSliceEnabled,
        projectionIPAddressInputSliceEnabled,
        projectionNumberInputSliceEnabled,
        projectionPortInputSliceEnabled,
        projectionURLInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection formatted text-like input migration slice', () {
    setUp(() {
      projectionNumberInputSliceEnabled = true;
      projectionPortInputSliceEnabled = true;
      projectionIPAddressInputSliceEnabled = true;
      projectionEmailInputSliceEnabled = true;
      projectionURLInputSliceEnabled = true;
      projectionColorInputSliceEnabled = true;
    });
    tearDown(() {
      projectionNumberInputSliceEnabled = true;
      projectionPortInputSliceEnabled = true;
      projectionIPAddressInputSliceEnabled = true;
      projectionEmailInputSliceEnabled = true;
      projectionURLInputSliceEnabled = true;
      projectionColorInputSliceEnabled = true;
    });

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);
    const automatic = InteractionPreferences(mode: PromptMode.automatic);
    const screenReader = InteractionPreferences(
      screenReader: ScreenReaderPreference.on,
    );

    Future<({PromptResult<Object?> result, String output})> run({
      required bool projection,
      required InteractionPreferences interaction,
      required Future<PromptResult<Object?>> Function(StructuralTheme) invoke,
      OutputProfile profile = const OutputProfile(),
      String input = '',
    }) async {
      projectionNumberInputSliceEnabled = projection;
      projectionPortInputSliceEnabled = projection;
      projectionIPAddressInputSliceEnabled = projection;
      projectionEmailInputSliceEnabled = projection;
      projectionURLInputSliceEnabled = projection;
      projectionColorInputSliceEnabled = projection;
      final output = StringBuffer();
      final io = IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      );
      final structural = PlainTheme(io: io, interaction: interaction);
      final result = await invoke(structural);
      return (result: result, output: output.toString());
    }

    /// Byte-for-byte parity evidence: the projection path must produce
    /// exactly the output and outcome the legacy implementation produces
    /// for the same scripted input.
    Future<void> expectParity({
      required InteractionPreferences interaction,
      required Future<PromptResult<Object?>> Function(StructuralTheme) invoke,
      OutputProfile profile = const OutputProfile(),
      String input = '',
      String? reason,
    }) async {
      final migrated = await run(
        projection: true,
        interaction: interaction,
        invoke: invoke,
        profile: profile,
        input: input,
      );
      final legacy = await run(
        projection: false,
        interaction: interaction,
        invoke: invoke,
        profile: profile,
        input: input,
      );
      expect(
        migrated.result.runtimeType,
        legacy.result.runtimeType,
        reason: '${reason ?? input} outcome',
      );
      if (legacy.result is Unavailable<Object?>) {
        expect(
          (migrated.result as Unavailable<Object?>).reason,
          (legacy.result as Unavailable<Object?>).reason,
          reason: '${reason ?? input} unavailable reason',
        );
      }
      expect(
        migrated.output,
        legacy.output,
        reason: '${reason ?? input} output bytes',
      );
    }

    group('port input', () {
      Future<PromptResult<Object?>> invoke(
        StructuralTheme theme, {
        bool allowZero = false,
        String initialValue = '',
      }) => theme
          .portInput('Port', allowZero: allowZero, initialValue: initialValue)
          .prompt();

      test('acceptance matches in every interaction form', () async {
        for (final interaction in [linear, rich, automatic, screenReader]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich || interaction == automatic
                ? richProfile
                : const OutputProfile(),
            input: '8080\r',
            invoke: (t) => invoke(t),
            reason: 'port accept',
          );
        }
      });

      test('validation failure then recovery matches', () async {
        for (final interaction in [linear, rich]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich || interaction == automatic
                ? richProfile
                : const OutputProfile(),
            input: '99999\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~443\r',
            invoke: (t) => invoke(t),
            reason: 'port validation recovery',
          );
        }
      });

      test('empty and non-numeric drafts are rejected identically', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'abc\r\x01\x1b[3~\x1b[3~\x1b[3~0\r',
          invoke: (t) => invoke(t, allowZero: true),
          reason: 'port zero allowed',
        );
      });

      test('cancellation, interruption and input end match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/cancel\r',
          invoke: (t) => invoke(t),
          reason: 'port linear cancel command',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1b',
          invoke: (t) => invoke(t),
          reason: 'port rich escape cancel',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x03',
          invoke: (t) => invoke(t),
          reason: 'port interrupt',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '',
          invoke: (t) => invoke(t),
          reason: 'port input end',
        );
      });

      test('paste provenance and help match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1b[200~8080\x1b[201~\r',
          invoke: (t) => invoke(t),
          reason: 'port paste',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/help\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~8080\r',
          invoke: (t) => invoke(t),
          reason: 'port linear help',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1bOP\x1b8080\r',
          invoke: (t) => invoke(t),
          reason: 'port rich help',
        );
      });

      test('initial value editing matches', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x7f22\r',
          invoke: (t) => invoke(t, initialValue: '8080'),
          reason: 'port initial value edit',
        );
      });
    });

    group('IP address input', () {
      Future<PromptResult<Object?>> invoke(
        StructuralTheme theme, {
        bool cidr = false,
        bool scoped = false,
      }) =>
          theme.ipAddressInput('Address', cidr: cidr, scoped: scoped).prompt();

      test('acceptance matches in every interaction form', () async {
        for (final interaction in [linear, rich, automatic, screenReader]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich || interaction == automatic
                ? richProfile
                : const OutputProfile(),
            input: '192.168.0.1\r',
            invoke: (t) => invoke(t),
            reason: 'ip accept',
          );
        }
      });

      test('cidr and scoped validation match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '10.0.0.0/8\r',
          invoke: (t) => invoke(t, cidr: true),
          reason: 'ip cidr',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'fe80::1%eth0\r',
          invoke: (t) => invoke(t, scoped: true),
          reason: 'ip scoped',
        );
      });

      test('validation failure then recovery matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'not-an-address\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~::1\r',
          invoke: (t) => invoke(t),
          reason: 'ip validation recovery',
        );
      });

      test('cancellation and input end match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1b',
          invoke: (t) => invoke(t),
          reason: 'ip cancel',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '',
          invoke: (t) => invoke(t),
          reason: 'ip input end',
        );
      });
    });

    group('email input', () {
      Future<PromptResult<Object?>> invoke(
        StructuralTheme theme, {
        bool smtpUtf8 = false,
      }) => theme.emailInput('Email', smtpUtf8: smtpUtf8).prompt();

      test(
        'acceptance with domain interpretation matches in every form',
        () async {
          for (final interaction in [linear, rich, automatic, screenReader]) {
            await expectParity(
              interaction: interaction,
              profile: interaction == rich || interaction == automatic
                  ? richProfile
                  : const OutputProfile(),
              input: 'user@example.com\r',
              invoke: (t) => invoke(t),
              reason: 'email accept',
            );
          }
        },
      );

      test('address literal interpretation matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'user@[192.168.0.1]\r',
          invoke: (t) => invoke(t),
          reason: 'email literal',
        );
      });

      test('validation failure then recovery matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'not-an-email\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~a@b.co\r',
          invoke: (t) => invoke(t),
          reason: 'email validation recovery',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: 'x@\r\x01\x1b[3~\x1b[3~user@example.com\r',
          invoke: (t) => invoke(t),
          reason: 'email rich validation recovery',
        );
      });

      test('smtpUtf8 unicode local part matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'café@example.com\r',
          invoke: (t) => invoke(t, smtpUtf8: true),
          reason: 'email smtpUtf8',
        );
      });

      test('cancellation matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/cancel\r',
          invoke: (t) => invoke(t),
          reason: 'email cancel',
        );
      });
    });

    group('number input', () {
      Future<PromptResult<Object?>> invoke(
        StructuralTheme theme, {
        bool decimal = false,
        String? minimum,
        String? maximum,
        int? precision,
        bool required = true,
      }) => theme
          .numberInput(
            'Amount',
            convention: NumericConvention.ascii(),
            decimal: decimal,
            minimum: minimum,
            maximum: maximum,
            precision: precision,
            required: required,
          )
          .prompt();

      test('acceptance matches in every interaction form', () async {
        for (final interaction in [linear, rich, automatic, screenReader]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich || interaction == automatic
                ? richProfile
                : const OutputProfile(),
            input: '1234567\r',
            invoke: (t) => invoke(t),
            reason: 'number accept',
          );
        }
      });

      test('decimal and precision validation match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '1.5\r',
          invoke: (t) => invoke(t, decimal: true, precision: 2),
          reason: 'number decimal',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '1.555\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~1.5\r',
          invoke: (t) => invoke(t, decimal: true, precision: 2),
          reason: 'number precision recovery',
        );
      });

      test('bounds validation matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '50\r',
          invoke: (t) => invoke(t, minimum: '1', maximum: '100'),
          reason: 'number in bounds',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '500\r\x01\x1b[3~\x1b[3~\x1b[3~50\r',
          invoke: (t) => invoke(t, minimum: '1', maximum: '100'),
          reason: 'number bounds recovery',
        );
      });

      test('grouping and negative examples match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '-1,234.5\r',
          invoke: (t) => invoke(t, decimal: true),
          reason: 'number grouped negative',
        );
      });

      test('optional empty submission matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\r',
          invoke: (t) => invoke(t, required: false),
          reason: 'number optional empty',
        );
      });

      test('help with numeric format details matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/help\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~42\r',
          invoke: (t) => invoke(t),
          reason: 'number linear help',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1bOP\x1b42\r',
          invoke: (t) => invoke(t),
          reason: 'number rich help',
        );
      });

      test('cancellation, interruption and input end match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/cancel\r',
          invoke: (t) => invoke(t),
          reason: 'number cancel',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x03',
          invoke: (t) => invoke(t),
          reason: 'number interrupt',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '',
          invoke: (t) => invoke(t),
          reason: 'number input end',
        );
      });
    });

    group('url input', () {
      Future<PromptResult<Object?>> invoke(StructuralTheme theme) =>
          theme.urlInput('URL', allowedSchemes: const {'https'}).prompt();

      test(
        'acceptance with host interpretation matches in every form',
        () async {
          for (final interaction in [linear, rich, automatic, screenReader]) {
            await expectParity(
              interaction: interaction,
              profile: interaction == rich || interaction == automatic
                  ? richProfile
                  : const OutputProfile(),
              input: 'https://example.com/\r',
              invoke: invoke,
              reason: 'url accept',
            );
          }
        },
      );

      test('IDNA host interpretation matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'https://faß.de/\r',
          invoke: invoke,
          reason: 'url idna',
        );
      });

      test('bracketed literal host writes no interpretation', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'https://[::1]/\r',
          invoke: invoke,
          reason: 'url bracketed',
        );
      });

      test('credential rejection never discloses the draft', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'https://user:sensitive@example.com/\r\x03',
          invoke: invoke,
          reason: 'url credentials',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: 'https://user:sensitive@example.com/\r\x03',
          invoke: invoke,
          reason: 'url credentials rich',
        );
      });

      test('validation failure retains the hidden draft for repair', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'https://example.com\x1b[D\x1b[D@\r\x7f\x1b\x03',
          invoke: invoke,
          reason: 'url repair',
        );
      });

      test('paste provenance and rejection match', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1b[200~https://example.com/\x1b[201~\r',
          invoke: invoke,
          reason: 'url paste accept',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1b[200~https://a\nb\x1b[201~\x03',
          invoke: invoke,
          reason: 'url paste newline rejection',
        );
      });

      test('help in rich and linear forms matches', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1bOP\x1bhttps://example.com/\r',
          invoke: invoke,
          reason: 'url rich help',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1bOP\x1bhttps://example.com/\r',
          invoke: invoke,
          reason: 'url linear help key',
        );
      });

      test('slash text is ordinary hidden input, never a command', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '/cancel\r\x03',
          invoke: invoke,
          reason: 'url slash not command',
        );
      });

      test('cancellation, interruption and input end match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1b',
          invoke: invoke,
          reason: 'url escape cancel',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1b',
          invoke: invoke,
          reason: 'url linear escape cancel',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '',
          invoke: invoke,
          reason: 'url input end',
        );
      });

      test('editing keys produce no disclosure in either form', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'abc\x1b[D\x7f\x03',
          invoke: invoke,
          reason: 'url linear editing keys',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: 'abc\x1b[D\x7f\x03',
          invoke: invoke,
          reason: 'url rich editing keys',
        );
      });
    });

    group('color input', () {
      Future<PromptResult<Object?>> invoke(
        StructuralTheme theme, {
        bool required = true,
        String initialValue = '',
      }) => theme
          .colorInput('Color', required: required, initialValue: initialValue)
          .prompt();

      test('acceptance matches in every interaction form', () async {
        for (final interaction in [linear, rich, automatic, screenReader]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich || interaction == automatic
                ? richProfile
                : const OutputProfile(),
            input: '#f00\r',
            invoke: (t) => invoke(t),
            reason: 'color accept',
          );
        }
      });

      test('initial value preview matches in linear and rich', () async {
        for (final interaction in [linear, rich]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich ? richProfile : const OutputProfile(),
            input: '\r',
            invoke: (t) => invoke(t, initialValue: 'hsl(480 100% 50%)'),
            reason: 'color initial preview',
          );
        }
      });

      test('invalidation withdrawal matches in linear and rich', () async {
        for (final interaction in [linear, rich]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich ? richProfile : const OutputProfile(),
            input: 'x\r',
            invoke: (t) => invoke(t, initialValue: '#fff'),
            reason: 'color invalidated draft',
          );
        }
      });

      test('editing after withdrawal restores the interpretation', () async {
        for (final interaction in [linear, rich]) {
          await expectParity(
            interaction: interaction,
            profile: interaction == rich ? richProfile : const OutputProfile(),
            input: 'x\x7f\r',
            invoke: (t) => invoke(t, initialValue: '#fff'),
            reason: 'color repair after withdrawal',
          );
        }
      });

      test('validation failure then recovery matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'not-a-color\r\x15#0f0\r',
          invoke: (t) => invoke(t),
          reason: 'color validation recovery linear',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: 'not-a-color\r\x15#0f0\r',
          invoke: (t) => invoke(t),
          reason: 'color validation recovery rich',
        );
      });

      test('optional empty submission matches', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\r',
          invoke: (t) => invoke(t, required: false),
          reason: 'color optional empty',
        );
      });

      test('caret movement writes no linear preview rows', () async {
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '#abc\x1b[D\x1b[D\x1b[C\r',
          invoke: (t) => invoke(t),
          reason: 'color caret movement',
        );
      });

      test('long literal preview rows match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: 'rgba(12.345678 10 20 / 0.123456789)\r',
          invoke: (t) => invoke(t),
          reason: 'color long preview rich',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: 'rgba(12.345678 10 20 / 0.123456789)\r',
          invoke: (t) => invoke(t),
          reason: 'color long preview linear',
        );
      });

      test('cancellation, interruption and input end match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '\x1b',
          invoke: (t) => invoke(t),
          reason: 'color escape cancel',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '\x1b',
          invoke: (t) => invoke(t),
          reason: 'color linear escape cancel',
        );
        await expectParity(
          interaction: linear,
          profile: const OutputProfile(),
          input: '',
          invoke: (t) => invoke(t),
          reason: 'color input end',
        );
      });
    });
  });
}
