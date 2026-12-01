import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/testing/compat_api.dart';

final _alternateProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  alternateScreen: CapabilitySupport.supported,
  styles: CapabilitySupport.supported,
  colorDepth: ColorDepth.none,
  glyphs: GlyphSet.ascii,
  geometry: OutputGeometry.fixed(columns: 40, rows: 8),
);

void main() {
  test(
    'linear modal help coordinates deferred feedback in legacy order',
    () async {
      final legacy = await _runModalFeedbackCase(projection: false);
      final projection = await _runModalFeedbackCase(projection: true);

      expect(projection, legacy);
    },
  );

  test(
    'rich alternate-screen help coordinates deferred feedback exactly',
    () async {
      final legacy = await _runModalFeedbackCase(
        projection: false,
        profile: _alternateProfile,
        mode: PromptMode.rich,
      );
      final projection = await _runModalFeedbackCase(
        projection: true,
        profile: _alternateProfile,
        mode: PromptMode.rich,
      );

      expect(projection, legacy);
    },
  );

  test('linear modal help aborts and restores feedback on input end', () async {
    final legacy = await _runModalAbortCase(projection: false);
    final projection = await _runModalAbortCase(projection: true);

    expect(projection, legacy);
  });
}

Future<String> _runModalFeedbackCase({
  required bool projection,
  OutputProfile profile = const OutputProfile(),
  PromptMode mode = PromptMode.linear,
}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = projection
          ? promptProjectionTextInputWithSession(
              session,
              label: 'Name',
              colors: ColorThemes.terminalDefault,
              structure: PromptStructure.plain,
            )
          : TextInput('Name').prompt(session: session);
      await Future<void>.delayed(Duration.zero);
      input.add('ab\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      input.add('\x1bok\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<String>).value, 'abok');
      spinner.finish(FeedbackOutcome.completed);
    },
    source: ScriptedInput(input.stream, output, outputProfile: profile),
    mode: mode,
  );
  return output.toString();
}

Future<String> _runModalAbortCase({required bool projection}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = projection
          ? promptProjectionTextInputWithSession(
              session,
              label: 'Name',
              colors: ColorThemes.terminalDefault,
              structure: PromptStructure.plain,
            )
          : TextInput('Name').prompt(session: session);
      await Future<void>.delayed(Duration.zero);
      input.add('ab\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      await input.close();
      final result = await prompt;
      expect(result, isA<InputEnded<String>>());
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
