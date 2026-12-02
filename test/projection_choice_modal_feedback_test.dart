import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show ChoiceProjectionKind;
import 'package:trelis/src/testing/compat_api.dart';

void main() {
  final choices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];

  Future<PromptResult<String>> singlePrompt(
    TerminalSession session, {
    required bool projection,
  }) {
    if (projection) {
      return promptProjectionSingleChoiceWithSession<String>(
        session,
        label: 'Pick',
        kind: ChoiceProjectionKind.select,
        choices: choices,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
    }
    return Select<String>(
      'Pick',
      choices,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session);
  }

  Future<String> runLinearModalFeedback({required bool projection}) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session, projection: projection);
        await Future<void>.delayed(Duration.zero);
        input.add('2\x1bOP');
        await Future<void>.delayed(Duration.zero);
        spinner.update('reading cache');
        input.add('\x1b\x7f1\r');
        await input.close();
        final result = await prompt;
        expect((result as Accepted<String>).value, 'a');
        spinner.finish(FeedbackOutcome.completed);
      },
      source: ScriptedInput(
        input.stream,
        output,
        outputProfile: const OutputProfile(),
      ),
      mode: PromptMode.linear,
    );
    return output.toString();
  }

  Future<(String, PromptResult<String>)> runLinearModalAbort({
    required bool projection,
    required bool interrupt,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    late final PromptResult<String> result;
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session, projection: projection);
        await Future<void>.delayed(Duration.zero);
        input.add('2\x1bOP');
        await Future<void>.delayed(Duration.zero);
        spinner.update('reading cache');
        if (interrupt) {
          input.add('\x03');
        } else {
          await input.close();
        }
        result = await prompt;
        spinner.finish(FeedbackOutcome.completed);
        if (interrupt) await input.close();
      },
      source: ScriptedInput(
        input.stream,
        output,
        outputProfile: const OutputProfile(),
      ),
      mode: PromptMode.linear,
    );
    return (output.toString(), result);
  }

  Future<String> runRichFeedback({required bool projection}) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    final profile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session, projection: projection);
        await Future<void>.delayed(Duration.zero);
        input.add('\x1b[B');
        await Future<void>.delayed(Duration.zero);
        spinner.update('checking');
        input.add('\r');
        await input.close();
        final result = await prompt;
        expect((result as Accepted<String>).value, 'b');
        spinner.finish(FeedbackOutcome.completed);
      },
      source: ScriptedInput(input.stream, output, outputProfile: profile),
      mode: PromptMode.rich,
    );
    return output.toString();
  }

  test(
    'linear modal help coordinates deferred feedback in legacy order',
    () async {
      final legacy = await runLinearModalFeedback(projection: false);
      final projection = await runLinearModalFeedback(projection: true);

      expect(projection, legacy);
    },
  );

  test('linear modal help aborts and restores feedback on input end', () async {
    final legacy = await runLinearModalAbort(
      projection: false,
      interrupt: false,
    );
    final projection = await runLinearModalAbort(
      projection: true,
      interrupt: false,
    );

    expect(projection.$2, isA<InputEnded<String>>());
    expect(projection.$1, legacy.$1);
  });

  test(
    'linear modal help aborts and restores feedback on interruption',
    () async {
      final legacy = await runLinearModalAbort(
        projection: false,
        interrupt: true,
      );
      final projection = await runLinearModalAbort(
        projection: true,
        interrupt: true,
      );

      expect(projection.$2, isA<Interrupted<String>>());
      expect(projection.$1, legacy.$1);
    },
  );

  test(
    'rich feedback coexistence repaints the choice frame in legacy order',
    () async {
      final legacy = await runRichFeedback(projection: false);
      final projection = await runRichFeedback(projection: true);

      expect(projection, legacy);
      expect(projection, contains('2. Beta'));
      expect(projection, contains('[status] - Index: checking'));
    },
  );

  test(
    'rich modal help is session-coordinated and restores deferred feedback',
    () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Index')..start(session: session);
          final prompt = singlePrompt(session, projection: true);
          await Future<void>.delayed(Duration.zero);
          input.add('\x1bOP');
          await Future<void>.delayed(Duration.zero);
          spinner.update('deferred');
          input.add('\x1b\r');
          await input.close();
          final result = await prompt;
          expect((result as Accepted<String>).value, 'a');
          spinner.finish(FeedbackOutcome.completed);
        },
        source: ScriptedInput(input.stream, output, outputProfile: profile),
        mode: PromptMode.rich,
      );

      final text = output.toString();
      expect(text, contains('Help: Select'));
      expect(text, contains('Help dismissed.'));
      expect(text, contains('[status] - Index: deferred'));
      expect(
        text.indexOf('Help: Select'),
        lessThan(text.indexOf('Help dismissed.')),
      );
      expect(
        text.indexOf('Help dismissed.'),
        lessThan(text.indexOf('[status] - Index: deferred')),
      );
      expect(
        text.lastIndexOf('1. Alpha'),
        greaterThan(text.indexOf('[status] - Index: deferred')),
      );
    },
  );

  test(
    'rich alternate-screen modal help restores feedback before frame repaint',
    () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        alternateScreen: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Index')..start(session: session);
          final prompt = singlePrompt(session, projection: true);
          await Future<void>.delayed(Duration.zero);
          input.add('\x1bOP');
          await Future<void>.delayed(Duration.zero);
          spinner.update('deferred');
          input.add('\x1b\r');
          await input.close();
          final result = await prompt;
          expect((result as Accepted<String>).value, 'a');
          spinner.finish(FeedbackOutcome.completed);
        },
        source: ScriptedInput(input.stream, output, outputProfile: profile),
        mode: PromptMode.rich,
      );

      final text = output.toString();
      final enterAlternate = text.indexOf('\x1b[?1049h');
      final help = text.indexOf('Help: Select');
      final exitAlternate = text.indexOf('\x1b[?1049l');
      final deferred = text.indexOf('[status] - Index: deferred');
      expect(enterAlternate, isNonNegative);
      expect(help, greaterThan(enterAlternate));
      expect(exitAlternate, greaterThan(help));
      expect(deferred, greaterThan(exitAlternate));
      expect(text, isNot(contains('Help dismissed.')));
      expect(text.lastIndexOf('1. Alpha'), greaterThan(deferred));
    },
  );

  test(
    'rich modal help aborts cleanly on input end and restores feedback',
    () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final profile = OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      );
      await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Index')..start(session: session);
          final prompt = singlePrompt(session, projection: true);
          await Future<void>.delayed(Duration.zero);
          input.add('\x1bOP');
          await Future<void>.delayed(Duration.zero);
          spinner.update('before eof');
          await input.close();
          expect(await prompt, isA<InputEnded<String>>());
          spinner.finish(FeedbackOutcome.completed);
        },
        source: ScriptedInput(input.stream, output, outputProfile: profile),
        mode: PromptMode.rich,
      );

      expect(output.toString(), contains('Help: Select'));
      expect(output.toString(), contains('[status] - Index: before eof'));
    },
  );
}
