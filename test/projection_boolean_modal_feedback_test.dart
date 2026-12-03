import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/prompt_surface.dart' show BooleanProjectionKind;
import 'package:trelis/src/text_input.dart';

void main() {
  test('linear modal help defers feedback until help is dismissed', () async {
    final output = await _runModalFeedbackCase();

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
    final output = await _runModalAbortCase();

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
      final output = await _runModalInterruptCase();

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
    'rich feedback coexistence preserves draft and status ordering',
    () async {
      final output = await _runRichFeedbackCase();

      final opened = output.indexOf('Default: off. Draft: off.');
      final toggled = output.indexOf('Draft: on.');
      final checking = output.indexOf('Policy: checking');
      final accepted = output.indexOf('Accepted: on.');
      final completed = output.indexOf('Policy: completed');
      expect(opened, isNonNegative);
      expect(toggled, greaterThan(opened));
      expect(checking, greaterThan(toggled));
      expect(accepted, greaterThan(checking));
      expect(completed, greaterThan(accepted));
    },
  );
}

Future<PromptResult<bool>> _booleanPrompt(
  TerminalSession session, {
  BooleanProjectionKind kind = BooleanProjectionKind.confirm,
}) {
  return promptProjectionBooleanWithSession(
    session,
    label: 'Proceed',
    kind: kind,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  );
}

Future<String> _runModalFeedbackCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session);
      await Future<void>.delayed(Duration.zero);
      input.add('ye\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      input.add('\x1bs\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<bool>).value, isTrue);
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

Future<String> _runModalAbortCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session);
      await Future<void>.delayed(Duration.zero);
      input.add('ye\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      await input.close();
      final result = await prompt;
      expect(result, isA<InputEnded<bool>>());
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

Future<String> _runModalInterruptCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session);
      await Future<void>.delayed(Duration.zero);
      input.add('ye\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      input.add('\x03');
      final result = await prompt;
      expect(result, isA<Interrupted<bool>>());
      spinner.finish(FeedbackOutcome.completed);
      await input.close();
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

Future<String> _runRichFeedbackCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  final profile = OutputProfile(
    cursor: CapabilitySupport.supported,
    geometry: OutputGeometry.fixed(columns: 80, rows: 24),
  );
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Policy')..start(session: session);
      final prompt = _booleanPrompt(
        session,
        kind: BooleanProjectionKind.toggle,
      );
      await Future<void>.delayed(Duration.zero);
      input.add(' ');
      await Future<void>.delayed(Duration.zero);
      spinner.update('checking');
      input.add('\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<bool>).value, isTrue);
      spinner.finish(FeedbackOutcome.completed);
    },
    source: ScriptedInput(input.stream, output, outputProfile: profile),
    mode: PromptMode.rich,
  );
  return output.toString();
}
