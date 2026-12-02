import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/testing/compat_api.dart';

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

  Future<PromptResult<String>> treePrompt(
    TerminalSession session, {
    required bool projection,
  }) {
    if (projection) {
      return promptProjectionTreeSelectWithSession<String>(
        session,
        label: 'Pick',
        nodes: nodes(),
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
    }
    return TreeSelect<String>(
      'Pick',
      nodes(),
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session);
  }

  Future<PromptResult<String>> searchPrompt(
    TerminalSession session, {
    required bool projection,
  }) {
    if (projection) {
      return promptProjectionSearchWithSession<String>(
        session,
        label: 'Fruit',
        choices: searchChoices,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
    }
    return SearchSelect<String>(
      'Fruit',
      searchChoices,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session);
  }

  Future<String> runLinearModalFeedback(
    Future<PromptResult<String>> Function(
      TerminalSession, {
      required bool projection,
    })
    promptFor, {
    required bool projection,
    required String acceptance,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = promptFor(session, projection: projection);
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
    Future<PromptResult<String>> Function(
      TerminalSession, {
      required bool projection,
    })
    promptFor, {
    required bool projection,
    required bool interrupt,
  }) async {
    final input = StreamController<String>();
    final output = StringBuffer();
    late final PromptResult<String> result;
    await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Index')..start(session: session);
        final prompt = promptFor(session, projection: projection);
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
    test(
      'linear modal help coordinates deferred feedback in legacy order',
      () async {
        final legacy = await runLinearModalFeedback(
          treePrompt,
          projection: false,
          acceptance: '/choose\r1\r',
        );
        final projection = await runLinearModalFeedback(
          treePrompt,
          projection: true,
          acceptance: '/choose\r1\r',
        );

        expect(projection, legacy);
      },
    );

    test(
      'linear modal help aborts and restores feedback on input end',
      () async {
        final legacy = await runLinearModalAbort(
          treePrompt,
          projection: false,
          interrupt: false,
        );
        final projection = await runLinearModalAbort(
          treePrompt,
          projection: true,
          interrupt: false,
        );

        expect(projection.$2, isA<InputEnded<String>>());
        expect(projection.$1, legacy.$1);
      },
    );

    test(
      'linear modal help aborts and restores feedback on interruption',
      () async {
        final legacy = await runLinearModalAbort(
          treePrompt,
          projection: false,
          interrupt: true,
        );
        final projection = await runLinearModalAbort(
          treePrompt,
          projection: true,
          interrupt: true,
        );

        expect(projection.$2, isA<Interrupted<String>>());
        expect(projection.$1, legacy.$1);
      },
    );

    test(
      'rich feedback coexistence repaints the tree frame in legacy order',
      () async {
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
              final prompt = treePrompt(session, projection: projection);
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

        final legacy = await runRichFeedback(projection: false);
        final projection = await runRichFeedback(projection: true);

        expect(projection, legacy);
        expect(projection, contains('Child'));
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
            final prompt = treePrompt(session, projection: true);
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
            final prompt = treePrompt(session, projection: true);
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
    test(
      'linear modal help coordinates deferred feedback in legacy order',
      () async {
        final legacy = await runLinearModalFeedback(
          searchPrompt,
          projection: false,
          acceptance: 'banana\r2\r',
        );
        final projection = await runLinearModalFeedback(
          searchPrompt,
          projection: true,
          acceptance: 'banana\r2\r',
        );

        expect(projection, legacy);
      },
    );

    test(
      'linear modal help aborts and restores feedback on input end',
      () async {
        final legacy = await runLinearModalAbort(
          searchPrompt,
          projection: false,
          interrupt: false,
        );
        final projection = await runLinearModalAbort(
          searchPrompt,
          projection: true,
          interrupt: false,
        );

        expect(projection.$2, isA<InputEnded<String>>());
        expect(projection.$1, legacy.$1);
      },
    );

    test(
      'linear modal help aborts and restores feedback on interruption',
      () async {
        final legacy = await runLinearModalAbort(
          searchPrompt,
          projection: false,
          interrupt: true,
        );
        final projection = await runLinearModalAbort(
          searchPrompt,
          projection: true,
          interrupt: true,
        );

        expect(projection.$2, isA<Interrupted<String>>());
        expect(projection.$1, legacy.$1);
      },
    );

    test(
      'rich feedback coexistence repaints the results frame in legacy order',
      () async {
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
              final prompt = searchPrompt(session, projection: projection);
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

        final legacy = await runRichFeedback(projection: false);
        final projection = await runRichFeedback(projection: true);

        expect(projection, legacy);
        expect(projection, contains('Banana'));
        expect(projection, contains('[status] - Index: checking'));
      },
    );
  });
}
