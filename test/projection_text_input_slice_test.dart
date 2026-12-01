import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_text_components.dart'
    show projectionTextInputSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection TextInput vertical slice', () {
    Future<String> transcriptFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile profile = const OutputProfile(),
      String input = 'Ada\r',
      String expected = 'Ada',
      String? Function(String)? validate,
      String initialValue = '',
      bool required = false,
      int? maxLength,
      InstructionDisplay instructions = InstructionDisplay.themeDefault,
      List<String> supplementaryHelp = const [],
    }) async {
      projectionTextInputSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        ),
        interaction: interaction,
      );
      final result = await theme
          .textInput(
            'Name',
            initialValue: initialValue,
            required: required,
            validate: validate,
            maxLength: maxLength,
            instructions: instructions,
            supplementaryHelp: supplementaryHelp,
          )
          .prompt();
      expect((result as Accepted<String>).value, expected);
      return output.toString();
    }

    test('simple scripted output matches the legacy path in every interaction form', () async {
      const linear = InteractionPreferences(mode: PromptMode.linear);
      expect(
        await transcriptFor(projection: true, interaction: linear),
        await transcriptFor(projection: false, interaction: linear),
      );

      const rich = InteractionPreferences(mode: PromptMode.rich);
      final richProfile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      expect(
        await transcriptFor(
          projection: true,
          interaction: rich,
          profile: richProfile,
        ),
        await transcriptFor(
          projection: false,
          interaction: rich,
          profile: richProfile,
        ),
      );

      const screenReader = InteractionPreferences(
        screenReader: ScreenReaderPreference.on,
      );
      expect(
        await transcriptFor(projection: true, interaction: screenReader),
        await transcriptFor(projection: false, interaction: screenReader),
      );
    });

    test(
      'help output matches the legacy path in every interaction form',
      () async {
        const linear = InteractionPreferences(mode: PromptMode.linear);
        const linearInput = '/help\r\x7f\x7f\x7f\x7f\x7fok\r';
        expect(
          await transcriptFor(
            projection: true,
            interaction: linear,
            input: linearInput,
            expected: 'ok',
          ),
          await transcriptFor(
            projection: false,
            interaction: linear,
            input: linearInput,
            expected: 'ok',
          ),
        );

        const rich = InteractionPreferences(mode: PromptMode.rich);
        final richProfile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        );
        const richInput = '\x1bOP\x1bAda\r';
        expect(
          await transcriptFor(
            projection: true,
            interaction: rich,
            profile: richProfile,
            input: richInput,
          ),
          await transcriptFor(
            projection: false,
            interaction: rich,
            profile: richProfile,
            input: richInput,
          ),
        );

        const screenReader = InteractionPreferences(
          screenReader: ScreenReaderPreference.on,
        );
        const screenReaderInput = '/help\rok\r';
        expect(
          await transcriptFor(
            projection: true,
            interaction: screenReader,
            input: screenReaderInput,
            expected: '/helpok',
          ),
          await transcriptFor(
            projection: false,
            interaction: screenReader,
            input: screenReaderInput,
            expected: '/helpok',
          ),
        );
      },
    );

    test('validation recovery output matches the legacy path in rich and linear forms', () async {
      String? validate(String value) => value == 'ok' ? null : 'not ok';
      const input = 'bad\r\x7f\x7f\x7fok\r';

      const linear = InteractionPreferences(mode: PromptMode.linear);
      expect(
        await transcriptFor(
          projection: true,
          interaction: linear,
          input: input,
          expected: 'ok',
          validate: validate,
        ),
        await transcriptFor(
          projection: false,
          interaction: linear,
          input: input,
          expected: 'ok',
          validate: validate,
        ),
      );

      const rich = InteractionPreferences(mode: PromptMode.rich);
      final richProfile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      expect(
        await transcriptFor(
          projection: true,
          interaction: rich,
          profile: richProfile,
          input: input,
          expected: 'ok',
          validate: validate,
        ),
        await transcriptFor(
          projection: false,
          interaction: rich,
          profile: richProfile,
          input: input,
          expected: 'ok',
          validate: validate,
        ),
      );
    });

    test(
      'public option output matches the legacy path in rich and linear forms',
      () async {
        final cases =
            <
              ({
                String name,
                String input,
                String expected,
                String initialValue,
                bool required,
                int? maxLength,
                InstructionDisplay instructions,
              })
            >[
              (
                name: 'initial value',
                input: '\r',
                expected: 'xy',
                initialValue: 'xy',
                required: false,
                maxLength: null,
                instructions: InstructionDisplay.themeDefault,
              ),
              (
                name: 'required recovery',
                input: '\rok\r',
                expected: 'ok',
                initialValue: '',
                required: true,
                maxLength: null,
                instructions: InstructionDisplay.themeDefault,
              ),
              (
                name: 'insertion limit',
                input: 'abcd\r',
                expected: 'ab',
                initialValue: '',
                required: false,
                maxLength: 2,
                instructions: InstructionDisplay.themeDefault,
              ),
              (
                name: 'compact instructions',
                input: 'ok\r',
                expected: 'ok',
                initialValue: '',
                required: false,
                maxLength: null,
                instructions: InstructionDisplay.compact,
              ),
              (
                name: 'hidden instructions',
                input: 'ok\r',
                expected: 'ok',
                initialValue: '',
                required: false,
                maxLength: null,
                instructions: InstructionDisplay.hidden,
              ),
            ];
        final richProfile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        );

        for (final c in cases) {
          for (final useRich in [false, true]) {
            final interaction = InteractionPreferences(
              mode: useRich ? PromptMode.rich : PromptMode.linear,
            );
            final profile = useRich ? richProfile : const OutputProfile();
            expect(
              await transcriptFor(
                projection: true,
                interaction: interaction,
                profile: profile,
                input: c.input,
                expected: c.expected,
                initialValue: c.initialValue,
                required: c.required,
                maxLength: c.maxLength,
                instructions: c.instructions,
              ),
              await transcriptFor(
                projection: false,
                interaction: interaction,
                profile: profile,
                input: c.input,
                expected: c.expected,
                initialValue: c.initialValue,
                required: c.required,
                maxLength: c.maxLength,
                instructions: c.instructions,
              ),
              reason: '${c.name} in ${useRich ? 'rich' : 'linear'} mode',
            );
          }
        }
      },
    );

    test(
      'supplementary help and grapheme segmentation match the legacy path',
      () async {
        final richProfile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        );
        final cases =
            <
              ({
                String name,
                String input,
                String expected,
                List<String> supplementaryHelp,
              })
            >[
              (
                name: 'F1 supplementary help',
                input: '\x1bOP\x1bok\r',
                expected: 'ok',
                supplementaryHelp: const ['extra one', 'extra two'],
              ),
              (
                name: 'grapheme clusters',
                input: 'é👍🏽\r',
                expected: 'é👍🏽',
                supplementaryHelp: const [],
              ),
            ];

        for (final c in cases) {
          for (final useRich in [false, true]) {
            final interaction = InteractionPreferences(
              mode: useRich ? PromptMode.rich : PromptMode.linear,
            );
            final profile = useRich ? richProfile : const OutputProfile();
            expect(
              await transcriptFor(
                projection: true,
                interaction: interaction,
                profile: profile,
                input: c.input,
                expected: c.expected,
                supplementaryHelp: c.supplementaryHelp,
              ),
              await transcriptFor(
                projection: false,
                interaction: interaction,
                profile: profile,
                input: c.input,
                expected: c.expected,
                supplementaryHelp: c.supplementaryHelp,
              ),
              reason: '${c.name} in ${useRich ? 'rich' : 'linear'} mode',
            );
          }
        }
      },
    );

    test(
      'narrow rich horizontal scrolling matches the legacy path exactly',
      () async {
        final narrowProfile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 24, rows: 10),
        );
        const input = 'abcdefghijklmnopqrstuvwxyz\r';
        const rich = InteractionPreferences(mode: PromptMode.rich);
        expect(
          await transcriptFor(
            projection: true,
            interaction: rich,
            profile: narrowProfile,
            input: input,
            expected: 'abcdefghijklmnopqrstuvwxyz',
          ),
          await transcriptFor(
            projection: false,
            interaction: rich,
            profile: narrowProfile,
            input: input,
            expected: 'abcdefghijklmnopqrstuvwxyz',
          ),
        );
      },
    );

    test(
      'rich output matches the legacy path across structural themes',
      () async {
        const rich = InteractionPreferences(mode: PromptMode.rich);
        final profile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        );

        Future<String> structuralTranscript(
          StructuralTheme Function(TerminalEnvironment) create,
          bool projection,
        ) async {
          projectionTextInputSliceEnabled = projection;
          final output = StringBuffer();
          final theme = create(
            TerminalEnvironment.scripted(
              input: Stream.value('Ada\r'),
              output: output,
              profile: profile,
            ),
          );
          final result = await theme.textInput('Name').prompt();
          expect((result as Accepted<String>).value, 'Ada');
          return output.toString();
        }

        final createThemes = <StructuralTheme Function(TerminalEnvironment)>[
          (io) => RailTheme(io: io, interaction: rich),
          (io) => BoxTheme(io: io, interaction: rich),
          (io) => BranchTheme(io: io, interaction: rich),
        ];
        for (final create in createThemes) {
          expect(
            await structuralTranscript(create, true),
            await structuralTranscript(create, false),
          );
        }
        projectionTextInputSliceEnabled = true;
      },
    );

    test(
      'identified paste keeps command-shaped text literal like the legacy path',
      () async {
        const linear = InteractionPreferences(mode: PromptMode.linear);
        const input = '\x1b[200~/cancel\x1b[201~\r';
        expect(
          await transcriptFor(
            projection: true,
            interaction: linear,
            input: input,
            expected: '/cancel',
          ),
          await transcriptFor(
            projection: false,
            interaction: linear,
            input: input,
            expected: '/cancel',
          ),
        );
      },
    );

    setUp(() => projectionTextInputSliceEnabled = true);
    tearDown(() => projectionTextInputSliceEnabled = false);

    test(
      'linear input preserves the draft through validation recovery',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.value('bad\r\x7f\x7f\x7fok\r'),
            output: output,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final result = await theme
            .textInput(
              'Name',
              validate: (value) => value == 'ok' ? null : 'not ok',
            )
            .prompt();

        expect((result as Accepted<String>).value, 'ok');
        expect(output.toString(), contains('not ok'));
        expect(output.toString(), contains('Current text: ok'));
      },
    );

    test(
      'simple linear output matches the legacy scripted transcript exactly',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.value('Ada\r'),
            output: output,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final result = await theme.textInput('Name').prompt();

        expect((result as Accepted<String>).value, 'Ada');
        expect(
          output.toString(),
          'Name (Optional).\n'
          'Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. /help opens help. Escape cancels; Ctrl+C interrupts.\n'
          'Exact /help and /cancel are commands. Quote a command with a backslash; double a leading backslash to enter one. Identified paste is literal.\n'
          'Current text: \n'
          'Cursor position: 0 of 0 graphemes.\n'
          'Current text: A\n'
          'Cursor position: 1 of 1 graphemes.\n'
          'Current text: Ad\n'
          'Cursor position: 2 of 2 graphemes.\n'
          'Current text: Ada\n'
          'Cursor position: 3 of 3 graphemes.\n'
          '\n',
        );
      },
    );

    test('rich input accepts through repainting', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value('Ada\r'),
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          ),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
      expect(output.toString(), contains('\x1b[2K'));
    });

    test(
      'rich validation is presented without accepting the invalid draft',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.value('bad\r\x7f\x7f\x7fok\r'),
            output: output,
            profile: OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 80, rows: 24),
            ),
          ),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );

        final result = await theme
            .textInput(
              'Name',
              validate: (value) => value == 'ok' ? null : 'not ok',
            )
            .prompt();

        expect((result as Accepted<String>).value, 'ok');
        expect(output.toString(), contains('not ok'));
      },
    );

    test('linear help is presented and dismissed before continuing', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value('/help\r\x7f\x7f\x7f\x7f\x7fok\r'),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'ok');
      expect(output.toString(), contains('Help:'));
    });

    test('rich help uses the owning session modal coordination', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value('\x1bOP\x1bAda\r'),
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          ),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
      expect(output.toString(), contains('Help:'));
      expect(output.toString(), contains('Help dismissed.'));
    });

    test(
      'unrecognised escape input is ignored rather than opening help',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.value('\x1b[Aok\r'),
            output: output,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final result = await theme.textInput('Name').prompt();

        expect((result as Accepted<String>).value, 'ok');
        expect(output.toString(), isNot(contains('Help:')));

        const linear = InteractionPreferences(mode: PromptMode.linear);
        const input = '\x1b[Aok\r';
        expect(
          await transcriptFor(
            projection: true,
            interaction: linear,
            input: input,
            expected: 'ok',
          ),
          await transcriptFor(
            projection: false,
            interaction: linear,
            input: input,
            expected: 'ok',
          ),
        );
      },
    );

    test('non-submit exits match legacy live-row cleanup exactly', () async {
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );

      Future<String> transcript(String input, bool projection) async {
        projectionTextInputSliceEnabled = projection;
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.value(input),
            output: output,
            profile: profile,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );
        final result = await theme.textInput('Name').prompt();
        return '${result.runtimeType}\n$output';
      }

      for (final input in ['ab\x1b', 'ab\x03', 'ab']) {
        expect(await transcript(input, true), await transcript(input, false));
      }
      projectionTextInputSliceEnabled = true;
    });

    test(
      'EOF, reuse and competing prompts keep session lifecycle outcomes',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: Stream.fromIterable(const ['Ada\r']),
            output: output,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );
        final prompt = theme.textInput('Name', initialValue: 'seed');

        expect((await prompt.prompt() as Accepted<String>).value, 'seedAda');
        expect((await prompt.prompt() as Accepted<String>).value, 'seedAda');
        expect(
          'Current text: seed\n'.allMatches(output.toString()),
          hasLength(2),
        );

        final eofTheme = PlainTheme(
          io: TerminalEnvironment.scripted(
            input: const Stream<String>.empty(),
            output: StringBuffer(),
          ),
        );
        expect(
          await eofTheme.textInput('Name').prompt(),
          isA<InputEnded<String>>(),
        );

        final competing = prompt.prompt();
        final rejected = prompt.prompt();
        expect(await competing, isA<Accepted<String>>());
        expect(await rejected, isA<Unavailable<String>>());
      },
    );

    test('live feedback remains coordinated with an active prompt', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value('Ada\r'),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );
      final feedback = await theme.spinner('Working').start();

      final result = await theme.textInput('Name').prompt();
      await feedback.finish(FeedbackOutcome.completed);

      expect((result as Accepted<String>).value, 'Ada');
      expect(output.toString(), contains('Working'));
      expect(output.toString(), contains('Current text: Ada'));
    });

    test('screen-reader input uses linear essential presentation', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: TerminalEnvironment.scripted(
          input: Stream.value('Ada\r'),
          output: output,
        ),
        interaction: const InteractionPreferences(
          screenReader: ScreenReaderPreference.on,
        ),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
      expect(output.toString(), contains('Name entry. Enter submits'));
      expect(output.toString(), contains('Current text: Ada'));
    });
  });
}
