import 'package:test/test.dart';
import 'package:trelis/src/theme_text_components.dart'
    show projectionSecretInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection secret input migration slice', () {
    setUp(() => projectionSecretInputSliceEnabled = true);
    tearDown(() => projectionSecretInputSliceEnabled = true);

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    final narrowProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 24, rows: 10),
    );
    final alternateProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      alternateScreen: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);
    const automatic = InteractionPreferences(mode: PromptMode.automatic);
    const screenReader = InteractionPreferences(
      screenReader: ScreenReaderPreference.on,
    );

    Future<({PromptResult<String> result, String output})> run({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = 'secret\rsubmit\r',
      String initialValue = '',
      bool mask = false,
      bool required = false,
      String? Function(String)? validate,
      List<String> supplementaryHelp = const [],
      StructuralTheme Function(IoRecipe)? theme,
    }) async {
      projectionSecretInputSliceEnabled = projection;
      final output = StringBuffer();
      final io = IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      );
      final structural =
          theme?.call(io) ?? PlainTheme(io: io, interaction: interaction);
      final result = await structural
          .password(
            'Password',
            initialValue: initialValue,
            mask: mask,
            required: required,
            validate: validate,
            supplementaryHelp: supplementaryHelp,
          )
          .prompt();
      return (result: result, output: output.toString());
    }

    /// Byte-for-byte parity evidence: the projection path must produce
    /// exactly the output and outcome the legacy implementation produces for
    /// the same scripted input.
    Future<void> expectParity({
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = 'secret\rsubmit\r',
      String initialValue = '',
      bool mask = false,
      bool required = false,
      String? Function(String)? validate,
      List<String> supplementaryHelp = const [],
      StructuralTheme Function(IoRecipe)? theme,
      String? reason,
    }) async {
      final migrated = await run(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        initialValue: initialValue,
        mask: mask,
        required: required,
        validate: validate,
        supplementaryHelp: supplementaryHelp,
        theme: theme,
      );
      final legacy = await run(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        initialValue: initialValue,
        mask: mask,
        required: required,
        validate: validate,
        supplementaryHelp: supplementaryHelp,
        theme: theme,
      );
      expect(
        migrated.result.runtimeType,
        legacy.result.runtimeType,
        reason: '${reason ?? input} outcome',
      );
      if (legacy.result is Accepted<String>) {
        expect(
          (migrated.result as Accepted<String>).value,
          (legacy.result as Accepted<String>).value,
          reason: '${reason ?? input} accepted value',
        );
      }
      if (legacy.result is Unavailable<String>) {
        expect(
          (migrated.result as Unavailable<String>).reason,
          (legacy.result as Unavailable<String>).reason,
          reason: '${reason ?? input} unavailable reason',
        );
      }
      expect(
        migrated.output,
        legacy.output,
        reason: '${reason ?? input} output bytes',
      );
    }

    test('simple acceptance matches in every interaction form', () async {
      await expectParity(interaction: linear);
      await expectParity(interaction: rich, profile: richProfile);
      await expectParity(interaction: automatic);
      await expectParity(interaction: automatic, profile: richProfile);
      await expectParity(interaction: screenReader);
    });

    test('hidden editing keys never echo in either path', () async {
      const input = 'ab\x1b[D\x1b[Dc\x1b[F\x7fd\x1b[3~\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear hidden editing',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        reason: 'rich hidden editing',
      );
    });

    test('masking disclosure matches exactly', () async {
      const input = 'abc\x7f\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        mask: true,
        reason: 'linear mask',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        mask: true,
        reason: 'rich mask',
      );
      await expectParity(
        interaction: screenReader,
        input: input,
        mask: true,
        reason: 'screen-reader mask',
      );
    });

    test('prefill disclosure and retention match', () async {
      await expectParity(
        interaction: linear,
        input: '\rsubmit\r',
        initialValue: 'old',
        reason: 'prefill retained',
      );
      await expectParity(
        interaction: linear,
        input: '\rclear\rnew\rsubmit\r',
        initialValue: 'old',
        reason: 'clear discards prefill',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\redit\rx\rsubmit\r',
        initialValue: 'old',
        reason: 'edit reopens retained secret',
      );
      await expectParity(
        interaction: linear,
        input: '\rsubmit\r',
        initialValue: 'old',
        mask: true,
        reason: 'masked prefill',
      );
    });

    test('validation recovery matches in every interaction form', () async {
      String? validate(String value) => value == 'ab' ? null : 'leak: $value';
      const input = 'a\rsubmit\redit\rb\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        validate: validate,
        reason: 'linear validation recovery',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        validate: validate,
        reason: 'rich validation recovery',
      );
      await expectParity(
        interaction: screenReader,
        input: input,
        validate: validate,
        reason: 'screen-reader validation recovery',
      );
    });

    test('required empty submission matches', () async {
      await expectParity(
        interaction: linear,
        input: '\rsubmit\rcancel\r',
        required: true,
        reason: 'required empty',
      );
    });

    test('action routing matches: invalid, help, cancel commands', () async {
      await expectParity(
        interaction: linear,
        input: 'x\rbogus\rhelp\rcancel\r',
        reason: 'invalid then help then cancel',
      );
      await expectParity(
        interaction: linear,
        input: 'x\r/help\r/cancel\r',
        reason: 'slash commands in action route',
      );
      await expectParity(
        interaction: linear,
        input: 'x\r\r/cancel\r',
        reason: 'empty action warns',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: 'x\rbogus\rcancel\r',
        reason: 'rich invalid action',
      );
    });

    test('typed command text is literal secret data in both paths', () async {
      await expectParity(
        interaction: linear,
        input: '/cancel\rsubmit\r',
        reason: 'literal cancel entry',
      );
      await expectParity(
        interaction: linear,
        input: '/help\rsubmit\r',
        reason: 'literal help entry',
      );
    });

    test('F1 help in entry matches in rich and linear forms', () async {
      const input = '\x1bOP\x1bsecret\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear entry help',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        reason: 'rich entry help',
      );
      await expectParity(
        interaction: screenReader,
        input: input,
        reason: 'screen-reader entry help',
      );
    });

    test('F1 help in the action route matches', () async {
      const input = 'x\r\x1bOP\x1bsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear action help',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        reason: 'rich action help',
      );
    });

    test(
      'supplementary help configuration matches the legacy presentation',
      () async {
        const input = '\x1bOP\x1bx\rsubmit\r';
        await expectParity(
          interaction: linear,
          input: input,
          supplementaryHelp: const ['extra one', 'extra two'],
          reason: 'linear supplementary help',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: input,
          supplementaryHelp: const ['extra one', 'extra two'],
          reason: 'rich supplementary help',
        );
      },
    );

    test('paste provenance stays hidden in both paths', () async {
      const input = '\x1b[200~paste\x1b[201~\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear paste',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        mask: true,
        reason: 'rich masked paste',
      );
    });

    test('control-bearing paste rejection matches', () async {
      const input = '\x1b[200~bad\nframe\x1b[201~ok\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear paste rejection',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        mask: true,
        reason: 'rich masked paste rejection',
      );
    });

    test('oversized paste rejection matches', () async {
      const input = '\x1b[999~ok\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear oversized paste',
      );
    });

    test('grapheme segmentation matches', () async {
      const input = 'é👍🏽\x1b[D\x7f\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        reason: 'linear graphemes',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: input,
        mask: true,
        reason: 'rich masked graphemes',
      );
    });

    test('narrow rich geometry matches', () async {
      await expectParity(
        interaction: rich,
        profile: narrowProfile,
        input: 'secret\rsubmit\r',
        reason: 'narrow rich',
      );
    });

    test('cancellation, interruption and input end match', () async {
      await expectParity(
        interaction: linear,
        input: 'secret\x1bz',
        reason: 'escape cancels entry',
      );
      await expectParity(
        interaction: linear,
        input: 'secret\rsubmit\x1bz',
        reason: 'escape cancels action',
      );
      await expectParity(
        interaction: linear,
        input: 'secret\x03',
        reason: 'interrupt in entry',
      );
      await expectParity(
        interaction: linear,
        input: 'secret\r\x03',
        reason: 'interrupt in action',
      );
      await expectParity(
        interaction: linear,
        input: 'sec',
        reason: 'input end in entry',
      );
      await expectParity(
        interaction: linear,
        input: 'secret\rsub',
        reason: 'input end in action',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: 'secret\x1bz',
        reason: 'rich escape cancels entry',
      );
    });

    test('input end and interruption while modal help is open match', () async {
      await expectParity(
        interaction: linear,
        input: '\x1bOP',
        reason: 'linear input end during help',
      );
      await expectParity(
        interaction: linear,
        input: '\x1bOP\x03',
        reason: 'linear interruption during help',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1bOP',
        reason: 'rich input end during help',
      );
      await expectParity(
        interaction: rich,
        profile: alternateProfile,
        input: '\x1bOP',
        reason: 'alternate-screen input end during help',
      );
      await expectParity(
        interaction: rich,
        profile: alternateProfile,
        input: '\x1bOP\x1bsecret\rsubmit\r',
        reason: 'alternate-screen help round trip',
      );
    });

    test('enter swallowed while help is open matches', () async {
      await expectParity(
        interaction: linear,
        input: '\x1bOP\r\x1bx\rsubmit\r',
        reason: 'enter during help',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1bOP\r\x1bx\rsubmit\r',
        reason: 'rich enter during help',
      );
    });

    test('rich unavailable matches on a non-capable output', () async {
      await expectParity(
        interaction: rich,
        input: 'secret\rsubmit\r',
        reason: 'rich unavailable',
      );
    });

    test('throwing validation stays generic in both paths', () async {
      String? validate(String value) => throw StateError(value);
      await expectParity(
        interaction: linear,
        input: 'canary\rsubmit\r',
        validate: validate,
        reason: 'throwing validation',
      );
    });

    test('rich output matches across structural themes', () async {
      final createThemes = <StructuralTheme Function(IoRecipe)>[
        (io) => RailTheme(io: io, interaction: rich),
        (io) => BoxTheme(io: io, interaction: rich),
        (io) => BranchTheme(io: io, interaction: rich),
      ];
      for (final create in createThemes) {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          theme: create,
          reason: 'structural theme parity',
        );
      }
    });

    test('linear output matches across structural themes', () async {
      final createThemes = <StructuralTheme Function(IoRecipe)>[
        (io) => RailTheme(io: io, interaction: linear),
        (io) => BoxTheme(io: io, interaction: linear),
        (io) => BranchTheme(io: io, interaction: linear),
      ];
      for (final create in createThemes) {
        await expectParity(
          interaction: linear,
          input: 'ab\rsubmit\redit\rc\rsubmit\r',
          theme: create,
          reason: 'linear structural theme parity',
        );
      }
    });

    test('ignored input echoes nothing secret in either path', () async {
      const input = '\x1b[A\x1b[5~\tok\rsubmit\r';
      await expectParity(
        interaction: linear,
        input: input,
        mask: true,
        reason: 'ignored keys with mask',
      );
    });
  });
}
