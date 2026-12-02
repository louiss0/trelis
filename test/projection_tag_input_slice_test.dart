import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionTagInputSliceEnabled;
import 'package:trelis/src/text_input.dart'
    show
        promptProjectionTagInputWithSession,
        ScriptedInput,
        TerminalSession,
        TextInputPresentationEventKind,
        TextInputTranscript;
import 'package:trelis/trelis.dart';

void main() {
  group('projection tag input migration slice', () {
    setUp(() => projectionTagInputSliceEnabled = true);
    tearDown(() => projectionTagInputSliceEnabled = true);

    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);

    Future<({PromptResult<Object?> result, String output})> run({
      required bool projection,
      required InteractionPreferences interaction,
      required String input,
      OutputProfile profile = const OutputProfile(),
    }) async {
      projectionTagInputSliceEnabled = projection;
      final output = StringBuffer();
      final io = IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      );
      final structural = PlainTheme(io: io, interaction: interaction);
      final result = await structural.tagInput('Tags').prompt();
      return (result: result, output: output.toString());
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      required String input,
      OutputProfile profile = const OutputProfile(),
      String? reason,
    }) async {
      final migrated = await run(
        projection: true,
        interaction: interaction,
        input: input,
        profile: profile,
      );
      final legacy = await run(
        projection: false,
        interaction: interaction,
        input: input,
        profile: profile,
      );
      expect(
        migrated.result.runtimeType,
        legacy.result.runtimeType,
        reason: '${reason ?? input} outcome',
      );
      expect(
        migrated.output,
        legacy.output,
        reason: '${reason ?? input} output bytes',
      );
    }

    test('linear add, list and done match byte-for-byte', () async {
      await expectParity(
        interaction: linear,
        input: 'One\r/list\r/done\r',
        reason: 'linear add list done',
      );
    });

    test('linear validation recovery and duplicate match', () async {
      await expectParity(
        interaction: linear,
        input: 'HelloWorld\rhello world\r\r/done\r',
        reason: 'linear duplicate recovery',
      );
    });

    test(
      'linear help, cancellation, interruption and input end match',
      () async {
        await expectParity(
          interaction: linear,
          input: '/help\r/done\r',
          reason: 'linear help',
        );
        await expectParity(
          interaction: linear,
          input: '/cancel\r',
          reason: 'linear cancel',
        );
        await expectParity(
          interaction: linear,
          input: '\x03',
          reason: 'linear interrupt',
        );
        await expectParity(
          interaction: linear,
          input: '',
          reason: 'linear input end',
        );
      },
    );

    test('rich add, preview and finish match byte-for-byte', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: 'My NewTag\r\t\r',
        reason: 'rich add finish',
      );
    });

    test('rich focus, edit, remove and cancellation match', () async {
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: 'one\rtwo\r\x7f\x1b[D\x1b[3~\t\r',
        reason: 'rich focus remove finish',
      );
      await expectParity(
        interaction: rich,
        profile: richProfile,
        input: '\x1b',
        reason: 'rich cancel',
      );
    });

    test(
      'records opening, submissions and lifecycle through transcript seam',
      () async {
        final transcript = TextInputTranscript();
        final result = await TerminalSession.run(
          (session) => promptProjectionTagInputWithSession(
            session,
            label: 'Tags',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          ),
          source: ScriptedInput(
            Stream.value('one\r/done\r'),
            StringBuffer(),
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );
        expect(result, isA<Accepted<List<String>>>());
        expect(
          transcript.events.first.kind,
          TextInputPresentationEventKind.opened,
        );
        expect(
          transcript.events
              .where(
                (event) =>
                    event.kind == TextInputPresentationEventKind.submitted,
              )
              .length,
          1,
        );
        expect(transcript.currentView, isNotNull);
      },
    );
  });
}
