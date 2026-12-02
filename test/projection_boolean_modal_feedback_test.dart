import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show BooleanProjectionKind;
import 'package:trelis/src/testing/compat_api.dart';

void main() {
  test(
    'linear modal help coordinates deferred feedback in legacy order',
    () async {
      final legacy = await _runModalFeedbackCase(projection: false);
      final projection = await _runModalFeedbackCase(projection: true);

      expect(projection, legacy);
    },
  );

  test('linear modal help aborts and restores feedback on input end', () async {
    final legacy = await _runModalAbortCase(projection: false);
    final projection = await _runModalAbortCase(projection: true);

    expect(projection, legacy);
  });

  test(
    'linear modal help aborts and restores feedback on interruption',
    () async {
      final legacy = await _runModalInterruptCase(projection: false);
      final projection = await _runModalInterruptCase(projection: true);

      expect(projection, legacy);
    },
  );

  test(
    'rich feedback coexistence repaints the draft in legacy order',
    () async {
      final legacy = await _runRichFeedbackCase(projection: false);
      final projection = await _runRichFeedbackCase(projection: true);

      expect(projection, legacy);
      expect(projection, contains('Draft: off'));
      expect(projection, contains('Draft: on'));
    },
  );
}

Future<PromptResult<bool>> _booleanPrompt(
  TerminalSession session, {
  required bool projection,
  BooleanProjectionKind kind = BooleanProjectionKind.confirm,
}) {
  if (projection) {
    return promptProjectionBooleanWithSession(
      session,
      label: 'Proceed',
      kind: kind,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
  }
  return switch (kind) {
    BooleanProjectionKind.confirm => Confirm(
      'Proceed',
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session),
    BooleanProjectionKind.checkbox => Checkbox(
      'Proceed',
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session),
    BooleanProjectionKind.toggle => Toggle(
      'Proceed',
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ).prompt(session: session),
  };
}

Future<String> _runModalFeedbackCase({required bool projection}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session, projection: projection);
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

Future<String> _runModalAbortCase({required bool projection}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session, projection: projection);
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

Future<String> _runModalInterruptCase({required bool projection}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = _booleanPrompt(session, projection: projection);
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

Future<String> _runRichFeedbackCase({required bool projection}) async {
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
        projection: projection,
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
