import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_text_components.dart'
    show projectionMultilineSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection Multiline migration slice', () {
    setUp(() => projectionMultilineSliceEnabled = true);
    tearDown(() => projectionMultilineSliceEnabled = true);

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    final narrowProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 24, rows: 10),
    );

    Future<({String output, PromptResult<String> result})> run({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      required String input,
      String initialValue = '',
      bool required = false,
      String? Function(String)? validate,
      int? maxLength,
    }) async {
      projectionMultilineSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
          supportsRich: true,
        ),
        interaction: interaction,
      );
      final result = await theme
          .multiline(
            'Notes',
            initialValue: initialValue,
            required: required,
            validate: validate,
            maxLength: maxLength,
          )
          .prompt();
      return (output: output.toString(), result: result);
    }

    void expectParity(
      ({String output, PromptResult<String> result}) projection,
      ({String output, PromptResult<String> result}) legacy, {
      String? reason,
    }) {
      expect(
        projection.result.runtimeType,
        legacy.result.runtimeType,
        reason: '${reason ?? 'scenario'} outcome type',
      );
      if (projection.result is Accepted<String> &&
          legacy.result is Accepted<String>) {
        expect(
          (projection.result as Accepted<String>).value,
          (legacy.result as Accepted<String>).value,
          reason: '${reason ?? 'scenario'} accepted value',
        );
      }
      expect(
        projection.output,
        legacy.output,
        reason: '${reason ?? 'scenario'} output bytes',
      );
    }

    Future<void> parity({
      required String input,
      InteractionPreferences interaction = const InteractionPreferences(
        mode: PromptMode.linear,
      ),
      OutputProfile profile = const OutputProfile(),
      String initialValue = '',
      bool required = false,
      String? Function(String)? validate,
      int? maxLength,
      String? reason,
    }) async {
      final projectionRun = await run(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        initialValue: initialValue,
        required: required,
        validate: validate,
        maxLength: maxLength,
      );
      final legacyRun = await run(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        initialValue: initialValue,
        required: required,
        validate: validate,
        maxLength: maxLength,
      );
      expectParity(projectionRun, legacyRun, reason: reason);
    }

    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);
    const screenReader = InteractionPreferences(
      screenReader: ScreenReaderPreference.on,
    );

    test('rich simple entry finish and cancellation match legacy', () async {
      await parity(
        input: 'one\rtwo\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich two lines finished',
      );
      await parity(
        input: 'a\x1b\t',
        interaction: rich,
        profile: richProfile,
        reason: 'rich cancellation after editing',
      );
      await parity(
        input: 'draft\x03',
        interaction: rich,
        profile: richProfile,
        reason: 'rich interruption',
      );
      await parity(
        input: 'unfinished',
        interaction: rich,
        profile: richProfile,
        reason: 'rich input end',
      );
    });

    test('rich editing keys and actions match legacy', () async {
      await parity(
        input: 'ab\x1b[D\x1b[DZ\x1b[C\x7f\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich caret movement and backspace',
      );
      await parity(
        input: 'a\t\t\rb\t\r\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich insert tab action then finish action',
      );
      await parity(
        input: 'a\t\x1bb\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich action reset by escape',
      );
      await parity(
        input: 'one\rtwo\x1b[A\x1b[B\x1b[H\x1b[FZ\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich vertical movement and line boundaries',
      );
    });

    test('rich paste and validation recovery match legacy', () async {
      await parity(
        input: '\x1b[200~one\r\ntwo\x1b[201~\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich framed CRLF paste',
      );
      await parity(
        input: '\x1b[200~a\x01b\x1b[201~\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich paste control rejection',
      );
      String? validate(String value) => value == 'good' ? null : 'not good';
      await parity(
        input: 'bad\n\x7f\x7f\x7fgood\n',
        interaction: rich,
        profile: richProfile,
        validate: validate,
        reason: 'rich validation recovery',
      );
      await parity(
        input: 'abc\n',
        interaction: rich,
        profile: richProfile,
        maxLength: 2,
        reason: 'rich insertion limit',
      );
      await parity(
        input: '\n',
        interaction: rich,
        profile: richProfile,
        required: true,
        initialValue: 'xy',
        reason: 'rich initial value accepted',
      );
    });

    test('rich help open and dismissal match legacy', () async {
      await parity(
        input: '\x1bOP\x1bone\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich help open and dismiss',
      );
      await parity(
        input: 'ab\x1bOP\x1bcd\n',
        interaction: rich,
        profile: narrowProfile,
        reason: 'narrow rich help and repaint',
      );
    });

    test('rich narrow terminal scrolling matches legacy', () async {
      await parity(
        input: 'abcdefghijklmnopqrstuvwxyz\n',
        interaction: rich,
        profile: narrowProfile,
        reason: 'narrow rich horizontal scrolling',
      );
    });

    test('linear line entry and commands match legacy', () async {
      await parity(
        input: 'one\rtwo\r/done\r',
        interaction: linear,
        reason: 'linear two lines then done',
      );
      await parity(
        input: 'one\rtwo\r/list\r/done\r',
        interaction: linear,
        reason: 'linear list command',
      );
      await parity(
        input: 'one\r/edit\r1\rune\r/list\r/done\r',
        interaction: linear,
        reason: 'linear edit command',
      );
      await parity(
        input: 'one\rtwo\r/remove\r1\ry\r/list\r/done\r',
        interaction: linear,
        reason: 'linear confirmed removal',
      );
      await parity(
        input: 'one\rtwo\r/remove\r1\rn\r/done\r',
        interaction: linear,
        reason: 'linear declined removal',
      );
      await parity(
        input: 'one\r/insert\r1\rzero\r/list\r/done\r',
        interaction: linear,
        reason: 'linear insert command',
      );
      await parity(
        input: 'one\r/edit\r9\r/done\r',
        interaction: linear,
        reason: 'linear invalid line number',
      );
      await parity(
        input: 'one\r/edit\r1\r/done\r/done\r',
        interaction: linear,
        reason: 'linear command as line content is refused',
      );
    });

    test('linear validation paste and cancellation match legacy', () async {
      String? validate(String value) =>
          value.contains('good') ? null : 'not good';
      await parity(
        input: 'bad\r/done\rgood\r/done\r',
        interaction: linear,
        validate: validate,
        reason: 'linear done validation recovery',
      );
      await parity(
        input: 'draft\r/cancel\r',
        interaction: linear,
        reason: 'linear cancel command',
      );
      await parity(
        input: 'draft\r\x1b',
        interaction: linear,
        reason: 'linear escape cancellation',
      );
      await parity(
        input: 'draft\r\x03',
        interaction: linear,
        reason: 'linear interruption',
      );
      await parity(
        input: 'draft\r/done',
        interaction: linear,
        reason: 'linear input end',
      );
      await parity(
        input: '\x1b[200~a\nb\x1b[201~\r/done\r',
        interaction: linear,
        reason: 'linear multiline paste splits lines',
      );
      await parity(
        input: r'\/done\r/done\r',
        interaction: linear,
        reason: 'linear quoted command is literal',
      );
      await parity(
        input: '/help\rok\r/done\r',
        interaction: linear,
        reason: 'linear help command',
      );
    });

    test('linear length limits match legacy', () async {
      await parity(
        input: 'a\rxy\r/done\r',
        interaction: linear,
        maxLength: 3,
        reason: 'linear per-line length budget',
      );
      await parity(
        input: 'abcd\rx\r/done\r',
        interaction: linear,
        maxLength: 3,
        reason: 'linear insertion rejection keeps command access',
      );
    });

    test('linear initial value and screen reader match legacy', () async {
      await parity(
        input: '/list\r/done\r',
        interaction: linear,
        initialValue: 'first\nsecond',
        reason: 'linear initial lines',
      );
      await parity(
        input: 'one\rtwo\r/done\r',
        interaction: screenReader,
        reason: 'screen reader two lines',
      );
      await parity(
        input: '/help\rok\r/done\r',
        interaction: screenReader,
        reason: 'screen reader help command',
      );
      String? validate(String value) =>
          value.contains('good') ? null : 'not good';
      await parity(
        input: 'bad\r/done\rgood\r/done\r',
        interaction: screenReader,
        validate: validate,
        reason: 'screen reader validation recovery',
      );
      await parity(
        input: 'one\n',
        interaction: const InteractionPreferences(),
        profile: richProfile,
        reason: 'automatic falls to rich when capable',
      );
      await parity(
        input: 'one\rtwo\r/done\r',
        interaction: const InteractionPreferences(),
        reason: 'automatic falls back to linear',
      );
    });

    test('explicit rich unavailability matches legacy', () async {
      await parity(
        input: '',
        interaction: rich,
        reason: 'rich unavailable without cursor and geometry',
      );
    });
  });
}
