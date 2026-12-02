import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionMaskedInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection masked input migration slice', () {
    setUp(() => projectionMaskedInputSliceEnabled = true);
    tearDown(() => projectionMaskedInputSliceEnabled = true);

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

    bool digit(String s) => '0123456789'.contains(s);
    List<MaskTemplate> fixedTemplates() => [
      MaskTemplate('code', [
        MaskSlot('digit', digit),
        MaskLiteral('-'),
        MaskSlot('digit', digit),
      ]),
    ];
    List<MaskTemplate> adaptiveTemplates() => [
      MaskTemplate('pair', [
        MaskSlot('digit', digit),
        MaskSlot('digit', digit),
      ]),
      MaskTemplate('dash', [
        MaskSlot('digit', digit),
        MaskLiteral('-'),
        MaskSlot('digit', digit),
      ]),
    ];

    Future<({PromptResult<Object?> result, String output})> run({
      required bool projection,
      required InteractionPreferences interaction,
      required List<MaskTemplate> templates,
      MaskedValue? initialValue,
      OutputProfile profile = const OutputProfile(),
      PromptStructure structure = PromptStructure.plain,
      String input = '',
    }) async {
      projectionMaskedInputSliceEnabled = projection;
      final output = StringBuffer();
      final io = IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      );
      final StructuralTheme structural = structure == PromptStructure.ascii
          ? AsciiTheme(io: io, interaction: interaction)
          : PlainTheme(io: io, interaction: interaction);
      final result = await structural
          .maskedInput('Code', templates: templates, initialValue: initialValue)
          .prompt();
      return (result: result, output: output.toString());
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      required List<MaskTemplate> templates,
      MaskedValue? initialValue,
      OutputProfile profile = const OutputProfile(),
      PromptStructure structure = PromptStructure.plain,
      String input = '',
      String? reason,
    }) async {
      final migrated = await run(
        projection: true,
        interaction: interaction,
        templates: templates,
        initialValue: initialValue,
        profile: profile,
        structure: structure,
        input: input,
      );
      final legacy = await run(
        projection: false,
        interaction: interaction,
        templates: templates,
        initialValue: initialValue,
        profile: profile,
        structure: structure,
        input: input,
      );
      expect(
        migrated.result.runtimeType,
        legacy.result.runtimeType,
        reason: '${reason ?? input} outcome',
      );
      if (migrated.result is Accepted<MaskedValue> &&
          legacy.result is Accepted<MaskedValue>) {
        final a = (migrated.result as Accepted<MaskedValue>).value;
        final b = (legacy.result as Accepted<MaskedValue>).value;
        expect(a.template, b.template, reason: '${reason ?? input} template');
        expect(a.slots, b.slots, reason: '${reason ?? input} slots');
        expect(
          a.formatted,
          b.formatted,
          reason: '${reason ?? input} formatted',
        );
      }
      expect(
        migrated.output,
        legacy.output,
        reason: '${reason ?? input} output bytes',
      );
    }

    group('linear fixed template', () {
      test('accept, review, value editing and slot editing match', () async {
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '1-2\r/done\r',
          reason: 'linear fixed accept',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '1-2\r/review\r/done\r',
          reason: 'linear fixed review',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '/value\r1-2\r/done\r',
          reason: 'linear fixed value',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '/edit\r1\r3\r/done\r',
          reason: 'linear fixed slot edit',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          initialValue: MaskedValue('code', const ['1', '2'], '1-2'),
          input: '/review\r/done\r',
          reason: 'linear fixed initial value review',
        );
      });

      test(
        'invalid input, invalid slot edits and help recovery match',
        () async {
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '9-x\r1-2\r/done\r',
            reason: 'linear fixed invalid value recovery',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '/edit\r9\r/edit\r1\ra\r/edit\r1\r3\r/done\r',
            reason: 'linear fixed invalid slot recovery',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '/help\r1-2\r/done\r',
            reason: 'linear fixed help recovery',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '\\/done\r\x03',
            reason: 'linear fixed quoted command is literal',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '\x1b[200~1-2\x1b[201~\r/done\r',
            reason: 'linear fixed paste acceptance',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '\x1b[200~/done\x1b[201~\r\x03',
            reason: 'linear fixed pasted command remains literal',
          );
        },
      );

      test('cancel, interrupt and input end match', () async {
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '/cancel\r',
          reason: 'linear fixed cancel',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '\x03',
          reason: 'linear fixed interrupt',
        );
        await expectParity(
          interaction: linear,
          templates: fixedTemplates(),
          input: '',
          reason: 'linear fixed input end',
        );
      });

      test(
        'rich-capable linear nested editing matches the legacy form',
        () async {
          await expectParity(
            interaction: linear,
            profile: richProfile,
            templates: fixedTemplates(),
            input: '1-2\r/done\r',
            reason: 'rich-capable linear fixed accept',
          );
        },
      );

      test(
        'fixed-opening order matches in plain and heading structures',
        () async {
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '/done\r\x03',
            structure: PromptStructure.plain,
            reason: 'fixed opening plain',
          );
          await expectParity(
            interaction: linear,
            templates: fixedTemplates(),
            input: '/done\r\x03',
            structure: PromptStructure.ascii,
            reason: 'fixed opening heading',
          );
        },
      );
    });

    group('linear adaptive templates', () {
      test('ambiguity and template disambiguation match', () async {
        await expectParity(
          interaction: linear,
          templates: adaptiveTemplates(),
          input: '12\r/template\r2\r/done\r',
          reason: 'linear adaptive ambiguity template',
        );
        await expectParity(
          interaction: linear,
          templates: adaptiveTemplates(),
          input: '12\r/template\r9\r/template\r1\r/review\r/done\r',
          reason: 'linear adaptive invalid template then review',
        );
        await expectParity(
          interaction: linear,
          templates: adaptiveTemplates(),
          input: '/review\r12\r/template\r2\r/done\r',
          reason: 'linear adaptive review before value',
        );
      });

      test('unique interpretation, slot edit and done match', () async {
        await expectParity(
          interaction: linear,
          templates: adaptiveTemplates(),
          input: '1-2\r/edit\r2\r3\r/done\r',
          reason: 'linear adaptive slot edit done',
        );
      });
    });

    group('rich fixed template', () {
      test('typing, arrows, backspace and delete match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '12\r',
          reason: 'rich fixed typing',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '1\x1b[C\x1b[D\x7f2\r',
          reason: 'rich fixed arrows backspace',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '12\x1b[D\x1b[3~3\r',
          reason: 'rich fixed delete',
        );
      });

      test('paste, help and required validation match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '\x1b[200~1-2\x1b[201~\r',
          reason: 'rich fixed paste',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '\x1bOP\x1b12\r',
          reason: 'rich fixed help',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '\r12\r',
          reason: 'rich fixed required validation',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '\x1b[200~1234\x1b[201~12\r',
          reason: 'rich fixed paste capacity rejection recovery',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: fixedTemplates(),
          input: '\x1bOP\x1b\x1b12\r',
          reason: 'rich fixed help dismissal recovery',
        );
      });

      test('narrow width draft rendering matches', () async {
        final narrow = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 16, rows: 24),
        );
        await expectParity(
          interaction: rich,
          profile: narrow,
          templates: fixedTemplates(),
          input: '12\r',
          reason: 'rich fixed narrow draft',
        );
        await expectParity(
          interaction: rich,
          profile: narrow,
          templates: fixedTemplates(),
          structure: PromptStructure.ascii,
          input: '12\r',
          reason: 'rich fixed narrow heading draft',
        );
      });
    });

    group('rich adaptive templates', () {
      test('interpretation and template disambiguation match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '12\r2\r\r',
          reason: 'rich adaptive template disambiguation',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '12\r\x1bOP\x1b2\r\r',
          reason: 'rich adaptive nested template help',
        );
      });

      test('ambiguity reopening and paste resolution match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '12\r2\r\x083\r1\r\r',
          reason: 'rich adaptive ambiguity reopening',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '1-2\r\x1b[200~12\x1b[201~1\r\r',
          reason: 'rich adaptive paste resolution choose',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '1-2\r\x1b[200~12\x1b[201~\r\r',
          reason: 'rich adaptive paste resolution keep current',
        );
      });

      test('cancel, interrupt and input end match', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '\x1b',
          reason: 'rich adaptive cancel',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '\x03',
          reason: 'rich adaptive interrupt',
        );
        await expectParity(
          interaction: rich,
          profile: richProfile,
          templates: adaptiveTemplates(),
          input: '',
          reason: 'rich adaptive input end',
        );
      });
    });

    test('rich resize repaints the width-dependent draft exactly', () async {
      Future<String> runResize({required bool projection}) async {
        projectionMaskedInputSliceEnabled = projection;
        final input = StreamController<String>();
        final resized = StreamController<void>();
        final output = StringBuffer();
        final observer = _MaskedResizeObserver(
          resized.stream.asBroadcastStream(),
          () => (columns: 24, rows: 24),
        );
        final io = IoRecipe.scripted(
          input: input.stream,
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          ),
          resizeObserver: observer,
        );
        final theme = PlainTheme(io: io, interaction: rich);
        final prompt = theme
            .maskedInput('Code', templates: fixedTemplates())
            .prompt();
        await pumpEventQueue();
        input.add('1');
        await pumpEventQueue();
        resized.add(null);
        await pumpEventQueue();
        input.add('2\r');
        await input.close();
        final result = await prompt;
        expect(result, isA<Accepted<MaskedValue>>());
        await resized.close();
        return output.toString();
      }

      final migrated = await runResize(projection: true);
      final legacy = await runResize(projection: false);
      expect(migrated, legacy, reason: 'rich resize draft repaint bytes');
    });

    test('automatic and screen-reader fixed interaction match', () async {
      await expectParity(
        interaction: automatic,
        profile: richProfile,
        templates: fixedTemplates(),
        input: '12\r',
        reason: 'automatic rich fixed',
      );
      await expectParity(
        interaction: screenReader,
        templates: fixedTemplates(),
        input: '1-2\r/done\r',
        reason: 'screen reader linear fixed',
      );
    });
  });
}

final class _MaskedResizeObserver implements TerminalResizeObserver {
  _MaskedResizeObserver(this.notifications, this._read);

  @override
  final Stream<void> notifications;

  final ({int columns, int rows})? Function() _read;

  @override
  Duration get fallbackInterval => const Duration(days: 1);

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
