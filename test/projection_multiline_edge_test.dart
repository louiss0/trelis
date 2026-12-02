import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_text_components.dart'
    show projectionMultilineSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection Multiline edge parity', () {
    setUp(() => projectionMultilineSliceEnabled = true);
    tearDown(() => projectionMultilineSliceEnabled = true);

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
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
      expect(
        projectionRun.result.runtimeType,
        legacyRun.result.runtimeType,
        reason: '$reason outcome',
      );
      if (projectionRun.result is Accepted<String>) {
        expect(
          (projectionRun.result as Accepted<String>).value,
          (legacyRun.result as Accepted<String>).value,
          reason: '$reason value',
        );
      }
      expect(projectionRun.output, legacyRun.output, reason: '$reason bytes');
    }

    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);

    test('F1 help in linear interaction matches legacy', () async {
      await parity(
        input: '\x1bOP\x1bone\r/done\r',
        interaction: linear,
        reason: 'linear F1 help open/dismiss',
      );
      await parity(
        input: '\x1bOP\x1b/edit\r1\rx\r/done\r',
        interaction: linear,
        initialValue: 'a',
        reason: 'linear F1 help then edit workflow',
      );
    });

    test('nested stage help and cancel match legacy', () async {
      await parity(
        input: 'a\r/edit\r/help\r/cancel\r',
        interaction: linear,
        reason: 'nested help then cancel',
      );
      await parity(
        input: 'a\r/edit\r\x1bOP\x1b1\rx\r/done\r',
        interaction: linear,
        reason: 'nested F1 help in line number stage',
      );
    });

    test('command-shaped line content round-trips literally', () async {
      await parity(
        input: '/edit\r1\r\r/list\r/done\r',
        interaction: linear,
        initialValue: '/done',
        reason: 'synthetic backslash protects command-shaped line',
      );
      await parity(
        input: '/list\r/done\r',
        interaction: linear,
        initialValue: '/done',
        reason: 'command-shaped initial listed literally',
      );
    });

    test('paste rejection paths match legacy', () async {
      await parity(
        input: '\x1b[200~a\x07\x1b[201~\rok\r/done\r',
        interaction: linear,
        reason: 'linear paste control rejection',
      );
      await parity(
        input: '\x1b[200~ab\x1b[201~\r/done\r',
        interaction: linear,
        maxLength: 1,
        reason: 'linear paste length rejection',
      );
      await parity(
        input: '\x1b[200~ab\x1b[201~\n',
        interaction: rich,
        profile: richProfile,
        maxLength: 1,
        reason: 'rich paste length rejection',
      );
    });

    test('rich action activation ignore and repaint match legacy', () async {
      await parity(
        input: 'ab\tcd\x1b[D\x1b\n',
        interaction: rich,
        profile: richProfile,
        reason: 'keys ignored while finish action selected',
      );
      await parity(
        input: 'a\x1b[Z\x1b[5~\n',
        interaction: rich,
        profile: richProfile,
        reason: 'unrecognized keys still repaint',
      );
      await parity(
        input: 'a\t\t\tb\n',
        interaction: rich,
        profile: richProfile,
        reason: 'action cycles back to edit',
      );
    });

    test('grapheme clusters and unicode match legacy', () async {
      await parity(
        input: 'é👍🏽\r/done\r',
        interaction: linear,
        reason: 'linear grapheme clusters',
      );
      await parity(
        input: 'é👍🏽\x1b[D\x7f\n',
        interaction: rich,
        profile: richProfile,
        reason: 'rich grapheme backspace',
      );
    });

    test('structural themes match legacy in both interactions', () async {
      for (final create in <StructuralTheme Function(IoRecipe)>[
        (io) => RailTheme(io: io, interaction: linear),
        (io) => BoxTheme(io: io, interaction: linear),
      ]) {
        Future<String> outputFor(bool projection) async {
          projectionMultilineSliceEnabled = projection;
          final output = StringBuffer();
          final theme = create(
            IoRecipe.scripted(
              input: Stream.value('one\r/list\r/done\r'),
              output: output,
            ),
          );
          final result = await theme.multiline('Notes').prompt();
          expect(result, isA<Accepted<String>>());
          return output.toString();
        }

        expect(
          await outputFor(true),
          await outputFor(false),
          reason: '${create.runtimeType} linear structure bytes',
        );
      }
      for (final create in <StructuralTheme Function(IoRecipe)>[
        (io) => RailTheme(io: io, interaction: rich),
        (io) => BoxTheme(io: io, interaction: rich),
        (io) => BranchTheme(io: io, interaction: rich),
      ]) {
        Future<String> outputFor(bool projection) async {
          projectionMultilineSliceEnabled = projection;
          final output = StringBuffer();
          final theme = create(
            IoRecipe.scripted(
              input: Stream.value('one\rtwo\n'),
              output: output,
              profile: richProfile,
              supportsRich: true,
            ),
          );
          final result = await theme.multiline('Notes').prompt();
          expect(result, isA<Accepted<String>>());
          return output.toString();
        }

        expect(
          await outputFor(true),
          await outputFor(false),
          reason: 'rich structure bytes',
        );
      }
    });
  });
}
