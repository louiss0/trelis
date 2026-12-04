import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  List<TreeNode<String>> nodes() => [
    TreeNode(
      'branch',
      'Branch',
      children: [TreeNode('child', 'Child')],
      selectable: true,
    ),
    TreeNode('blocked', 'Blocked', disabledReason: 'offline'),
  ];

  final searchChoices = [Choice('a', 'Apple'), Choice('b', 'Banana')];

  Future<PromptResult<String>> treePrompt(TerminalSession session) {
    return promptProjectionTreeSelectWithSession<String>(
      session,
      label: 'Pick',
      nodes: nodes(),
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
  }

  Future<PromptResult<String>> searchPrompt(TerminalSession session) {
    return promptProjectionSearchWithSession<String>(
      session,
      label: 'Fruit',
      choices: searchChoices,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
  }

  Future<String> runLinearModalFeedback(
    Future<PromptResult<String>> Function(TerminalSession) promptFor, {
    required String acceptance,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = promptFor(session);
        await Future<void>.delayed(Duration.zero);
        input.add('\x1bOP');
        await Future<void>.delayed(Duration.zero);
        spinner.update('reading cache');
        input.add('\x1b$acceptance');
        await input.close();
        final result = await prompt;
        expect(result, isA<Accepted<String>>());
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

  Future<(String, PromptResult<String>)> runLinearModalAbort(
    Future<PromptResult<String>> Function(TerminalSession) promptFor, {
    required bool interrupt,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    late final PromptResult<String> result;
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = promptFor(session);
        await Future<void>.delayed(Duration.zero);
        input.add('\x1bOP');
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

  group('tree modal help and feedback coordination', () {
    test('linear modal help defers feedback until help is dismissed', () async {
      final output = await runLinearModalFeedback(
        treePrompt,
        acceptance: '/choose\r1\r',
      );

      final help = output.indexOf('Help:');
      final dismissed = output.indexOf('Help dismissed.');
      final update = output.indexOf('Index: reading cache');
      final completed = output.indexOf('Index: completed');
      expect(help, isNonNegative);
      expect(dismissed, greaterThan(help));
      expect(update, greaterThan(dismissed));
      expect(completed, greaterThan(update));
    });

    test(
      'linear modal help aborts and restores feedback on input end',
      () async {
        final (output, result) = await runLinearModalAbort(
          treePrompt,
          interrupt: false,
        );

        expect(result, isA<InputEnded<String>>());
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
      'linear modal help aborts and restores feedback on interruption',
      () async {
        final (output, result) = await runLinearModalAbort(
          treePrompt,
          interrupt: true,
        );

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
      'rich feedback coexistence repaints the tree frame in session order',
      () async {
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
              final prompt = treePrompt(session);
              await Future<void>.delayed(Duration.zero);
              input.add('\x1b[C\x1b[B');
              await Future<void>.delayed(Duration.zero);
              spinner.update('checking');
              input.add('\r');
              await input.close();
              final result = await prompt;
              expect((result as Accepted<String>).value, 'child');
              spinner.finish(FeedbackOutcome.completed);
            },
            source: ScriptedInput(input.stream, output, outputProfile: profile),
            mode: PromptMode.rich,
          );
          return output.toString();
        }

        final output = await runRichFeedback();

        expect(output, contains('Child'));
        expect(output, contains('[status] - Index: checking'));
        expect(
          output.lastIndexOf('Child'),
          greaterThan(output.indexOf('[status] - Index: checking')),
          reason: 'the coordinated frame repaint follows the feedback update',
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
            final prompt = treePrompt(session);
            await Future<void>.delayed(Duration.zero);
            input.add('\x1bOP');
            await Future<void>.delayed(Duration.zero);
            spinner.update('deferred');
            input.add('\x1b\x1b[C\x1b[B\r');
            await input.close();
            final result = await prompt;
            expect((result as Accepted<String>).value, 'child');
            spinner.finish(FeedbackOutcome.completed);
          },
          source: ScriptedInput(input.stream, output, outputProfile: profile),
          mode: PromptMode.rich,
        );

        final text = output.toString();
        expect(text, contains('Help:'));
        expect(text, contains('[status] - Index: deferred'));
        expect(
          text.indexOf('[status] - Index: deferred'),
          greaterThan(text.indexOf('Help:')),
          reason: 'feedback is deferred behind the modal help ownership',
        );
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
            final prompt = treePrompt(session);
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

        expect(output.toString(), contains('Help:'));
        expect(output.toString(), contains('[status] - Index: before eof'));
      },
    );
  });

  group('search modal help and feedback coordination', () {
    test('linear modal help defers feedback until help is dismissed', () async {
      final output = await runLinearModalFeedback(
        searchPrompt,
        acceptance: 'banana\r2\r',
      );

      final help = output.indexOf('Help:');
      final dismissed = output.indexOf('Help dismissed.');
      final update = output.indexOf('Index: reading cache');
      final completed = output.indexOf('Index: completed');
      expect(help, isNonNegative);
      expect(dismissed, greaterThan(help));
      expect(update, greaterThan(dismissed));
      expect(completed, greaterThan(update));
    });

    test(
      'linear modal help aborts and restores feedback on input end',
      () async {
        final (output, result) = await runLinearModalAbort(
          searchPrompt,
          interrupt: false,
        );

        expect(result, isA<InputEnded<String>>());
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
      'linear modal help aborts and restores feedback on interruption',
      () async {
        final (output, result) = await runLinearModalAbort(
          searchPrompt,
          interrupt: true,
        );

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
      'rich feedback coexistence repaints the results frame in session order',
      () async {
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
              final prompt = searchPrompt(session);
              await Future<void>.delayed(Duration.zero);
              input.add('banana\r');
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

        final output = await runRichFeedback();

        expect(output, contains('Banana'));
        expect(output, contains('[status] - Index: checking'));
        expect(
          output.lastIndexOf('Banana'),
          greaterThan(output.indexOf('[status] - Index: checking')),
          reason: 'the coordinated results repaint follows the feedback update',
        );
      },
    );
  });
}
