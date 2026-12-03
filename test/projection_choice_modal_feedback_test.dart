import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show ChoiceProjectionKind;
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  final choices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];

  Future<PromptResult<String>> singlePrompt(TerminalSession session) {
    return promptProjectionSingleChoiceWithSession<String>(
      session,
      label: 'Pick',
      kind: ChoiceProjectionKind.select,
      choices: choices,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
  }

  Future<String> runLinearModalFeedback() async {
    final input = StreamController<String>();
    final output = StringBuffer();
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session);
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
    required bool interrupt,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    late final PromptResult<String> result;
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session);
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

  Future<String> runRichFeedback() async {
    final input = StreamController<String>();
    final output = StringBuffer();
    final profile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = singlePrompt(session);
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

  test('linear modal help defers feedback until help is dismissed', () async {
    final output = await runLinearModalFeedback();

    final help = output.indexOf('Help:');
    final dismissed = output.indexOf('Help dismissed.');
    final update = output.indexOf('Index: reading cache');
    final completed = output.indexOf('Index: completed');
    expect(help, isNonNegative);
    expect(dismissed, greaterThan(help));
    expect(update, greaterThan(dismissed));
    expect(completed, greaterThan(update));
  });

  test('linear modal help aborts and restores feedback on input end', () async {
    final (output, result) = await runLinearModalAbort(interrupt: false);

    expect(result, isA<InputEnded<String>>());
    final help = output.indexOf('Help:');
    final update = output.indexOf('Index: reading cache');
    final completed = output.indexOf('Index: completed');
    expect(help, isNonNegative);
    expect(update, greaterThan(help));
    expect(completed, greaterThan(update));
    expect(output, isNot(contains('Help dismissed.')));
  });

  test(
    'linear modal help aborts and restores feedback on interruption',
    () async {
      final (output, result) = await runLinearModalAbort(interrupt: true);

      expect(result, isA<Interrupted<String>>());
      final help = output.indexOf('Help:');
      final update = output.indexOf('Index: reading cache');
      final completed = output.indexOf('Index: completed');
      expect(help, isNonNegative);
      expect(update, greaterThan(help));
      expect(completed, greaterThan(update));
      expect(output, isNot(contains('Help dismissed.')));
    },
  );

  test(
    'rich feedback coexistence repaints the choice frame in session order',
    () async {
      final output = await runRichFeedback();

      expect(output, contains('2. Beta'));
      expect(output, contains('[status] - Index: checking'));
      expect(
        output.indexOf('2. Beta'),
        lessThan(output.indexOf('[status] - Index: checking')),
      );
      expect(
        output.indexOf('[status] - Index: checking'),
        lessThan(output.indexOf('Accepted: Beta.')),
      );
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
          final prompt = singlePrompt(session);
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
          final prompt = singlePrompt(session);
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
          final prompt = singlePrompt(session);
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
