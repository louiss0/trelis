import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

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
    'secret linear modal help defers feedback until help is dismissed',
    () async {
      final output = await _runModalFeedbackCase();

      final help = output.indexOf('Help:');
      final dismissed = output.indexOf('Help dismissed.');
      final update = output.indexOf('Vault: reading cache');
      final completed = output.indexOf('Vault: completed');
      expect(help, isNonNegative);
      expect(dismissed, greaterThan(help));
      expect(update, greaterThan(dismissed));
      expect(completed, greaterThan(update));
    },
  );

  test(
    'secret rich alternate-screen help defers feedback until the screen exits',
    () async {
      final output = await _runModalFeedbackCase(
        profile: _alternateProfile,
        mode: PromptMode.rich,
      );

      final entered = output.indexOf('[?1049h');
      final exitedWithDeferredUpdate = output.indexOf(
        '[?1049l[status] - Vault: reading cache',
      );
      final completed = output.indexOf('[status] + Vault: completed');
      expect(entered, isNonNegative);
      expect(exitedWithDeferredUpdate, greaterThan(entered));
      expect(completed, greaterThan(exitedWithDeferredUpdate));
    },
  );

  test(
    'secret linear modal help aborts and restores feedback on input end',
    () async {
      final output = await _runModalAbortCase();

      final help = output.indexOf('Help:');
      final update = output.indexOf('Vault: reading cache');
      final completed = output.indexOf('Vault: completed');
      expect(help, isNonNegative);
      expect(update, greaterThan(help));
      expect(completed, greaterThan(update));
      expect(output, isNot(contains('Help dismissed.')));
    },
  );

  test(
    'secret linear modal help aborts and restores feedback on interruption',
    () async {
      final output = await _runModalInterruptCase();

      final help = output.indexOf('Help:');
      final update = output.indexOf('Vault: reading cache');
      final completed = output.indexOf('Vault: completed');
      expect(help, isNonNegative);
      expect(update, greaterThan(help));
      expect(completed, greaterThan(update));
      expect(output, isNot(contains('Help dismissed.')));
    },
  );

  test(
    'secret rich resize observation repaints only the masking disclosure',
    () async {
      final output = await _runResizeCase();

      expect(
        RegExp(r'^\*\*\*$', multiLine: true).allMatches(output).length,
        2,
        reason: 'the initial echo and resize repaint disclose length only',
      );
      expect(output, isNot(contains('abc')));
    },
  );
}

Future<PromptResult<String>> _secretPrompt(
  TerminalSession session, {
  bool mask = false,
}) {
  return promptProjectionSecretInputWithSession(
    session,
    label: 'Password',
    mask: mask,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  );
}

Future<String> _runModalFeedbackCase({
  OutputProfile profile = const OutputProfile(),
  PromptMode mode = PromptMode.linear,
}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Vault')..start(session: session);
      final prompt = _secretPrompt(session);
      await Future<void>.delayed(Duration.zero);
      input.add('ab\x1bOP');
      await Future<void>.delayed(Duration.zero);
      spinner.update('reading cache');
      input.add('\x1b\rsubmit\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<String>).value, 'ab');
      spinner.finish(FeedbackOutcome.completed);
    },
    source: ScriptedInput(input.stream, output, outputProfile: profile),
    mode: mode,
  );
  return output.toString();
}

Future<String> _runModalAbortCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Vault')..start(session: session);
      final prompt = _secretPrompt(session);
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

Future<String> _runModalInterruptCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Vault')..start(session: session);
      final prompt = _secretPrompt(session);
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

Future<String> _runResizeCase() async {
  final input = StreamController<String>();
  final resized = StreamController<void>();
  final output = StringBuffer();
  final observer = _ResizeObserver(
    resized.stream.asBroadcastStream(),
    () => (columns: 40, rows: 4),
  );
  await TerminalSession.run(
    (session) async {
      final prompt = _secretPrompt(session, mask: true);
      await pumpEventQueue();
      input.add('abc');
      await pumpEventQueue();
      resized.add(null);
      await pumpEventQueue();
      input.add('\rsubmit\r');
      await input.close();
      final result = await prompt;
      expect((result as Accepted<String>).value, 'abc');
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
