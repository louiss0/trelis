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
  test('supplemental legacy-oracle: linear modal help coordinates deferred feedback in legacy order', () async {
    final legacy = await _runModalFeedbackCase(projection: false);
    final projection = await _runModalFeedbackCase(projection: true);

    expect(projection, legacy);
  });

  test('supplemental legacy-oracle: rich alternate-screen help coordinates deferred feedback exactly', () async {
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
  });

  test('supplemental legacy-oracle: linear modal help aborts and restores feedback on input end', () async {
    final legacy = await _runModalAbortCase(projection: false);
    final projection = await _runModalAbortCase(projection: true);

    expect(projection, legacy);
  });

  test('supplemental legacy-oracle: linear modal help aborts and restores feedback on interruption', () async {
    final legacy = await _runModalInterruptCase(projection: false);
    final projection = await _runModalInterruptCase(projection: true);

    expect(projection, legacy);
  });

  test('supplemental legacy-oracle: rich resize geometry coordinates feedback compaction exactly', () async {
    final legacy = await _runResizeFeedbackGeometryCase(projection: false);
    final projection = await _runResizeFeedbackGeometryCase(projection: true);

    expect(projection, legacy);
    expect(projection, contains('Feedback (2)'));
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

Future<String> _runResizeFeedbackGeometryCase({
  required bool projection,
}) async {
  final input = StreamController<String>();
  final resized = StreamController<void>();
  final output = StringBuffer();
  final observer = _ResizeObserver(
    resized.stream,
    () => (columns: 40, rows: 2),
  );
  await TerminalSession.run(
    (session) async {
      final first = Spinner('First')..start(session: session);
      final second = Spinner('Second')..start(session: session);
      final prompt = projection
          ? promptProjectionTextInputWithSession(
              session,
              label: 'Name',
              colors: ColorThemes.terminalDefault,
              structure: PromptStructure.plain,
            )
          : TextInput('Name').prompt(session: session);
      await pumpEventQueue();
      resized.add(null);
      await pumpEventQueue();
      first.update('reading cache');
      second.update('writing index');
      input.add('done\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<String>).value, 'done');
      first.finish(FeedbackOutcome.completed);
      second.finish(FeedbackOutcome.completed);
      await resized.close();
    },
    source: ScriptedInput(
      input.stream,
      output,
      outputProfile: OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 40, rows: 10),
      ),
      resizeObserver: observer,
    ),
    mode: PromptMode.rich,
  );
  return output.toString();
}

Future<String> _runModalInterruptCase({required bool projection}) async {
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
      input.add('\x03');
      final result = await prompt;
      expect(result, isA<Interrupted<String>>());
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

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._read);

  @override
  final Stream<void> notifications;

  final ({int columns, int rows})? Function() _read;

  @override
  Duration get fallbackInterval => const Duration(days: 1);

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
