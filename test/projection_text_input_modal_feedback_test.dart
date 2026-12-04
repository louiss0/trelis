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
  test('linear modal help defers feedback until help is dismissed', () async {
    final output = await _runModalFeedbackCase();

    final dismissed = output.indexOf('Help dismissed.');
    final update = output.indexOf('- Index: reading cache');
    final completed = output.indexOf('+ Index: completed');
    expect(dismissed, isNonNegative);
    expect(update, greaterThan(dismissed));
    expect(completed, greaterThan(update));
  });

  test(
    'rich alternate-screen help defers feedback until the screen exits',
    () async {
      final output = await _runModalFeedbackCase(
        profile: _alternateProfile,
        mode: PromptMode.rich,
      );

      final entered = output.indexOf('\x1b[?1049h');
      final exitedWithDeferredUpdate = output.indexOf(
        '\x1b[?1049l[status] - Index: reading cache',
      );
      final completed = output.indexOf('[status] + Index: completed');
      expect(entered, isNonNegative);
      expect(exitedWithDeferredUpdate, greaterThan(entered));
      expect(completed, greaterThan(exitedWithDeferredUpdate));
    },
  );

  test('linear modal help aborts and restores feedback on input end', () async {
    final output = await _runModalAbortCase();

    final help = output.indexOf('Help:');
    final update = output.indexOf('- Index: reading cache');
    final completed = output.indexOf('+ Index: completed');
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
      final update = output.indexOf('- Index: reading cache');
      final completed = output.indexOf('+ Index: completed');
      expect(help, isNonNegative);
      expect(update, greaterThan(help));
      expect(completed, greaterThan(update));
      expect(output, isNot(contains('Help dismissed.')));
    },
  );

  test('rich resize geometry compacts coordinated feedback', () async {
    final output = await _runResizeFeedbackGeometryCase();

    expect(output, contains('Feedback (2): - First, / Second'));
    expect(output, contains('Feedback (2): - First, - Second'));
    expect(
      output.indexOf('[status] + Second: completed'),
      greaterThan(output.indexOf('[status] + First: completed')),
    );
  });
}

Future<String> _runModalFeedbackCase({
  OutputProfile profile = const OutputProfile(),
  PromptMode mode = PromptMode.linear,
}) async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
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

Future<String> _runModalAbortCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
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

Future<String> _runResizeFeedbackGeometryCase() async {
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
      final prompt = promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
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

Future<String> _runModalInterruptCase() async {
  final input = StreamController<String>();
  final output = StringBuffer();
  await TerminalSession.run(
    (session) async {
      final spinner = Spinner('Index')..start(session: session);
      final prompt = promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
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
