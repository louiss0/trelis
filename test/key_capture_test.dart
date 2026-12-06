import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/key_capture_behavior.dart'
    show ProjectionKeypress, parseDeclaredKeyGesture;
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_keybind.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

final class _ProjectionKeypressPrompt {
  _ProjectionKeypressPrompt(this.label, {this.requireObservation = false});

  final String label;
  final bool requireObservation;

  Future<PromptResult<KeyGesture>> prompt({
    required ScriptedInput source,
    PromptMode? mode,
  }) => TerminalSession.run(
    (session) => promptInSession(session),
    source: source,
    mode: mode,
  );

  Future<PromptResult<KeyGesture>> promptInSession(TerminalSession session) =>
      promptProjectionKeypressWithSession(
        session,
        label: label,
        requireObservation: requireObservation,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
}

_ProjectionKeypressPrompt _keypress(
  String label, {
  bool requireObservation = false,
}) => _ProjectionKeypressPrompt(label, requireObservation: requireObservation);

final class _ProjectionKeybindPrompt<T> {
  _ProjectionKeybindPrompt(
    this.label, {
    this.modifiers = KeybindGestureGrammar.defaultModifiers,
    this.symbols = KeybindGestureGrammar.defaultSymbols,
    this.modifierKeyLimit,
    this.keyLimit,
    this.initialValue = const [],
    required this.joined,
  });

  final String label;
  final List<String> modifiers;
  final List<String> symbols;
  final int? modifierKeyLimit;
  final int? keyLimit;
  final List<String> initialValue;
  final bool joined;

  Future<PromptResult<T>> prompt({
    required ScriptedInput source,
    PromptMode? mode,
  }) => TerminalSession.run(
    (session) => promptInSession(session),
    source: source,
    mode: mode,
  );

  Future<PromptResult<T>> promptInSession(TerminalSession session) async {
    final result = await promptProjectionKeybindWithSession(
      session,
      label: label,
      modifiers: modifiers,
      symbols: symbols,
      modifierKeyLimit: modifierKeyLimit ?? modifiers.length,
      keyLimit: keyLimit ?? symbols.length,
      initialValue: initialValue,
      joined: joined,
      cellFrame: CronCellFrame.square,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
    return switch (result) {
      Accepted<Object>(:final value) => Accepted<T>(value as T),
      Cancelled<Object>() => Cancelled<T>(),
      Interrupted<Object>() => Interrupted<T>(),
      InputEnded<Object>() => InputEnded<T>(),
      Unavailable<Object>(:final reason) => Unavailable<T>(reason),
    };
  }
}

_ProjectionKeybindPrompt<List<String>> _keybind(
  String label, {
  List<String> modifiers = KeybindGestureGrammar.defaultModifiers,
  List<String> symbols = KeybindGestureGrammar.defaultSymbols,
  int? modifierKeyLimit,
  int? keyLimit,
  List<String> initialValue = const [],
}) => _ProjectionKeybindPrompt<List<String>>(
  label,
  modifiers: modifiers,
  symbols: symbols,
  modifierKeyLimit: modifierKeyLimit,
  keyLimit: keyLimit,
  initialValue: initialValue,
  joined: false,
);

_ProjectionKeybindPrompt<String> _joinedKeybind(
  String label, {
  List<String> modifiers = KeybindGestureGrammar.defaultModifiers,
  List<String> symbols = KeybindGestureGrammar.defaultSymbols,
  int? modifierKeyLimit,
  int? keyLimit,
  List<String> initialValue = const [],
}) => _ProjectionKeybindPrompt<String>(
  label,
  modifiers: modifiers,
  symbols: symbols,
  modifierKeyLimit: modifierKeyLimit,
  keyLimit: keyLimit,
  initialValue: initialValue,
  joined: true,
);

void main() {
  test('key capture rejects unsafe labels', () {
    expect(() => ProjectionKeypress('\x1b[2J'), throwsArgumentError);
    expect(() => ProjectionKeybind('  '), throwsArgumentError);
    expect(
      () => ProjectionKeybind('Sequence', modifiers: const []),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', modifiers: const ['Ctrl', 'Ctrl']),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', symbols: const []),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', symbols: const ['NotAKey']),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', symbols: const ['Ctrl+B']),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', initialValue: const ['B']),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind(
        'Sequence',
        initialValue: const ['Ctrl', 'Ctrl', 'B'],
      ),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', modifierKeyLimit: 0),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind('Sequence', modifierKeyLimit: 5),
      throwsArgumentError,
    );
    expect(
      () =>
          ProjectionKeybind('Sequence', symbols: const ['a', 'b'], keyLimit: 0),
      throwsArgumentError,
    );
    expect(
      () =>
          ProjectionKeybind('Sequence', symbols: const ['a', 'b'], keyLimit: 3),
      throwsArgumentError,
    );
    expect(
      () => ProjectionKeybind(
        'Sequence',
        modifierKeyLimit: 1,
        initialValue: const ['Ctrl', 'Shift', 'B'],
      ),
      throwsArgumentError,
    );
  });

  test(
    'declarations retain letter case in single and sequence prompts',
    () async {
      final gesture = parseDeclaredKeyGesture('Shift+a')!;
      expect(gesture.key, 'a');
      expect(gesture.modifiers, {KeyModifier.shift});
      expect(gesture.provenance, KeyGestureProvenance.declared);

      final sequence = await _keybind('Sequence').prompt(
        source: ScriptedInput(Stream.value('Ctrl,a,b\r'), StringBuffer()),
        mode: PromptMode.linear,
      );
      final tokens = (sequence as Accepted<List<String>>).value;
      expect(tokens, ['Ctrl', 'a', 'b']);
    },
  );

  test('scripted keybind selections retain received letter case', () async {
    final result = await _keybind('Sequence', symbols: const ['a', 'A']).prompt(
      source: ScriptedInput(
        Stream.value('\x1b[B\t\x1b[B\x1b[B\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    final tokens = (result as Accepted<List<String>>).value;
    expect(tokens, ['Ctrl', 'A']);
  });

  test('legacy arrow capture retains ambiguous provenance', () async {
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('c\x1b[A\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    final gesture = (result as Accepted<KeyGesture>).value;
    expect(gesture.key, 'ArrowUp');
    expect(gesture.provenance, KeyGestureProvenance.ambiguous);
  });

  test(
    'capture alone never submits and Ctrl+C interrupts when armed',
    () async {
      expect(
        await _keypress('Shortcut').prompt(
          source: ScriptedInput(
            Stream.value('ca'),
            StringBuffer(),
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        ),
        isA<InputEnded<KeyGesture>>(),
      );
      expect(
        await _keypress('Shortcut').prompt(
          source: ScriptedInput(
            Stream.value('c\x03'),
            StringBuffer(),
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        ),
        isA<Interrupted<KeyGesture>>(),
      );
    },
  );

  test('observation policy rejects ambiguous stream capture', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut', requireObservation: true).prompt(
      source: ScriptedInput(
        Stream.value('ca\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(result, isA<InputEnded<KeyGesture>>());
    expect(out.toString(), contains('Observation required'));
  });

  test('rich keybind cells can be added and removed before submit', () async {
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        Stream.value('\x1b[B+\x1b[B-\x1b[B\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'a']);
  });

  test('+ on a modifier cell grows the modifier region', () async {
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        // Down: cell0=Ctrl; +: new modifier cell focused; Down: Alt
        // (Ctrl is used); Tab: key cell; Down: a; Enter.
        Stream.value('\x1b[B+\x1b[B\t\x1b[B\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'Alt', 'a']);
  });

  test('+ on a modifier cell stops at modifierKeyLimit', () async {
    final out = StringBuffer();
    final result =
        await _keybind(
          'Sequence',
          symbols: const ['a', 'b'],
          modifierKeyLimit: 1,
        ).prompt(
          source: ScriptedInput(
            Stream.value('\x1b[B+\t\x1b[B\r'),
            out,
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'a']);
    expect(out.toString(), contains('at most 1 modifier'));
  });

  test('+ on a key cell stops at keyLimit', () async {
    final out = StringBuffer();
    final result =
        await _keybind(
          'Sequence',
          symbols: const ['a', 'b'],
          keyLimit: 1,
        ).prompt(
          source: ScriptedInput(
            Stream.value('\x1b[B\t+\x1b[B\r'),
            out,
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'a']);
    expect(out.toString(), contains('at most 1 key'));
  });

  test('- refuses to empty the modifier region', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        // cell0=Ctrl, cell1=a, + grows keys to [Ctrl,a,b]; focus back
        // on the lone modifier cell: - must refuse.
        Stream.value('\x1b[B\t\x1b[B+\x1b[B\x1b[Z\x1b[Z-\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'a', 'b']);
    expect(out.toString(), contains('at least one modifier'));
  });

  test('- refuses to empty the key region', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        // cell0=Ctrl, + grows modifiers and Down sets Alt on it; focus
        // the lone key cell: - must refuse, then Down sets a.
        Stream.value('\x1b[B+\x1b[B\t-\x1b[B\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'Alt', 'a']);
    expect(out.toString(), contains('at least one key'));
  });

  test('rich keybind never drops below two cells', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        Stream.value('---\x1b[B\t\x1b[B\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'a']);
    expect(out.toString(), contains('at least one modifier'));
  });

  test('Escape cancels armed capture before root cancellation', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('c\x1b\x1bx'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(result, isA<Cancelled<KeyGesture>>());
    expect(out.toString(), contains('Capture cancelled'));
  });

  test('linear declaration is reviewed and explicitly submitted', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(Stream.value('/declare\rCtrl+C\r/done\r'), out),
      mode: PromptMode.linear,
    );
    final gesture = (result as Accepted<KeyGesture>).value;
    expect(gesture.provenance, KeyGestureProvenance.declared);
    expect(gesture.warnings.join(' '), contains('reserved'));
    expect(out.toString(), contains('unverified'));
  });

  test('a declared Ctrl+T binding is accepted now that F1 owns help', () async {
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('/declare\rCtrl+T\r/done\r'),
        StringBuffer(),
      ),
      mode: PromptMode.linear,
    );
    final gesture = (result as Accepted<KeyGesture>).value;
    expect(gesture.key, 'T');
    expect(gesture.modifiers, {KeyModifier.control});
    expect(gesture.provenance, KeyGestureProvenance.declared);
  });

  test('Ctrl+T no longer opens help in the rich action stage', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('\x14ca\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<KeyGesture>).value.key, 'a');
    expect(out.toString(), isNot(contains('Help:')));
  });

  test(
    'reserved declarations retain unverified and reserved warnings',
    () async {
      final gesture = parseDeclaredKeyGesture('Ctrl+C')!;
      expect(gesture.warnings.join(' '), contains('reserved'));
      expect(gesture.warnings.join(' '), contains('unverified'));
    },
  );

  test('linear keybind accepts comma-separated gesture tokens', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(Stream.value('Ctrl,b\r'), out),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'b']);
    expect(out.toString(), contains('Sequence'));
  });

  test('linear keybind joins the tokens when the flag is set', () async {
    final result = await _joinedKeybind('Sequence', symbols: const ['a', 'b'])
        .prompt(
          source: ScriptedInput(Stream.value('Ctrl,a,b\r'), StringBuffer()),
          mode: PromptMode.linear,
        );
    expect((result as Accepted<String>).value, 'Ctrl+a+b');
  });

  test('rich keybind selects ordered symbols and submits explicitly', () async {
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(
        Stream.value('\x1b[B\t\x1b[B\x1b[B\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'b']);
  });

  test('rich joined keybind returns the plus declaration', () async {
    final result = await _joinedKeybind('Sequence', symbols: const ['a', 'b'])
        .prompt(
          source: ScriptedInput(
            Stream.value('\x1b[B\t\x1b[B\r'),
            StringBuffer(),
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        );
    expect((result as Accepted<String>).value, 'Ctrl+a');
  });

  test('rich capture returns to review before explicit submission', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('ca\r'),
        out,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<KeyGesture>).value.key, 'a');
    expect(out.toString(), contains('Review'));
  });

  test('linear keybind declarations resolve their ordered tokens', () async {
    final result = await _keybind('Sequence').prompt(
      source: ScriptedInput(Stream.value('Ctrl,B,C\r'), StringBuffer()),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'B', 'C']);
    final joined = await _joinedKeybind('Sequence').prompt(
      source: ScriptedInput(Stream.value('Ctrl+B+C\r'), StringBuffer()),
      mode: PromptMode.linear,
    );
    expect(
      joined as Accepted<String>,
      isA<Accepted<String>>().having((a) => a.value, 'value', 'Ctrl+B+C'),
    );
  });

  test('observation-required policy rejects declarations', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut', requireObservation: true).prompt(
      source: ScriptedInput(Stream.value('/declare\rCtrl+A\r'), out),
      mode: PromptMode.linear,
    );
    expect(result, isA<InputEnded<KeyGesture>>());
    expect(
      out.toString(),
      contains('does not satisfy the observation requirement'),
    );
  });

  test('invalid logical key names are rejected rather than invented', () {
    expect(parseDeclaredKeyGesture('Ctrl+NotAKey'), isNull);
  });

  test('parsed logical gesture remains a declaration', () {
    final gesture = parseDeclaredKeyGesture('Ctrl+A')!;
    expect(gesture.key, 'A');
    expect(gesture.modifiers, {KeyModifier.control});
    expect(gesture.provenance, KeyGestureProvenance.declared);
  });

  test('rich capture needs declared geometry and renders nothing when it is absent', () async {
    final unavailableOutput = StringBuffer();
    final unavailable = await _keypress('Shortcut').prompt(
      source: ScriptedInput(Stream.value('ca\r'), unavailableOutput),
      mode: PromptMode.rich,
    );
    expect(unavailable, isA<Unavailable<KeyGesture>>());
    expect(unavailableOutput.toString(), isEmpty);

    final accepted = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('ca\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((accepted as Accepted<KeyGesture>).value.key, 'a');
  });

  test(
    'a key capture prompt shares its session reader, writer and feedback',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();

      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Policy');
          spinner.start(session: session);
          final pending = _keybind(
            'Sequence',
            symbols: const ['a', 'b'],
          ).promptInSession(session);
          await Future<void>.delayed(Duration.zero);
          input.add('\x1b[B');
          await Future<void>.delayed(Duration.zero);
          input.add('\t');
          await Future<void>.delayed(Duration.zero);
          spinner.update('checking');
          await Future<void>.delayed(Duration.zero);
          input.add('\x1b[B\r');
          await input.close();
          spinner.finish(FeedbackOutcome.completed);
          return await pending;
        },
        source: ScriptedInput(
          input.stream,
          output,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<List<String>>).value, ['Ctrl', 'a']);
      expect(output.toString(), contains('[status] - Policy: checking'));
      expect(output.toString(), contains('Sequence'));
    },
  );

  test(
    'rich help is explicit, dismissible and never steals a candidate',
    () async {
      final helpOutput = StringBuffer();
      final result = await _keypress('Shortcut').prompt(
        source: ScriptedInput(
          Stream.value('\x1bOP\x1bca\r'),
          helpOutput,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<KeyGesture>).value.key, 'a');
      final help = helpOutput.toString();
      expect(help, contains('Help: Keypress'));
      expect(help, contains('Warnings:'));
      expect(help, contains('Restrictions:'));
      expect(help, contains('Shortcuts:'));
      expect(help.indexOf('Warnings:'), lessThan(help.indexOf('Shortcuts:')));
      expect(help, contains('Help dismissed'));
      expect(help, contains('reviewed'));
      expect(help, contains('reserved'));
      expect(help, contains('ambiguous'));
      expect(help, contains('unverified'));
      expect(help, contains('observation'));

      final keybindOutput = StringBuffer();
      final keybind = await _keybind('Sequence', symbols: const ['a', 'b'])
          .prompt(
            source: ScriptedInput(
              Stream.value('\x1bOP\x1b\x1b[B\t\x1b[B\r'),
              keybindOutput,
              outputProfile: _richProfile,
            ),
            mode: PromptMode.rich,
          );
      expect((keybind as Accepted<List<String>>).value, ['Ctrl', 'a']);
      final keybindHelp = keybindOutput.toString();
      expect(keybindHelp, contains('Help: Keybind'));
      expect(keybindHelp, contains('Warnings:'));
      expect(keybindHelp, contains('Restrictions:'));
      expect(keybindHelp, contains('Shortcuts:'));
      expect(keybindHelp, contains('cell 1 of 2'));
      expect(keybindHelp, contains('modifier cell'));
    },
  );

  test(
    'rich stage labels cell roles and groups key help by category',
    () async {
      final out = StringBuffer();
      final result = await _keybind('Sequence').prompt(
        source: ScriptedInput(
          Stream.value('\t\x1bOP\x1b\x1b[B\x02\x1b[B\r'),
          out,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<List<String>>).value, ['Ctrl', 'A']);
      final transcript = out.toString();
      expect(transcript, contains(RegExp(r'modifier *key')));
      expect(transcript, contains('letters'));
      expect(transcript, contains('function keys'));
      expect(transcript, contains('named keys'));
    },
  );

  test('linear help names the keybind workflow and catalog rules', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence', symbols: const ['a', 'b']).prompt(
      source: ScriptedInput(Stream.value('/help\rCtrl,b\r'), out),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<List<String>>).value, ['Ctrl', 'b']);
    final help = out.toString();
    expect(help, contains('modifier symbol'));
    expect(help, contains('key symbol'));
    expect(help, contains('/cancel'));
    expect(help, contains('backslash'));
    expect(help, contains('unverified'));
  });

  test('linear declaration entry has its own help and back-out', () async {
    final out = StringBuffer();
    final result = await _keypress('Shortcut').prompt(
      source: ScriptedInput(
        Stream.value('/declare\r/help\r\x1b/cancel\r'),
        out,
      ),
      mode: PromptMode.linear,
    );
    expect(result, isA<Cancelled<KeyGesture>>());
    expect(out.toString(), contains('F1-F12'));
    expect(out.toString(), contains('Cancel declaration entry'));
  });

  test('linear keybind cancels through the shared text contract', () async {
    final out = StringBuffer();
    final result = await _keybind('Sequence').prompt(
      source: ScriptedInput(Stream.value('/cancel\r'), out),
      mode: PromptMode.linear,
    );
    expect(result, isA<Cancelled<List<String>>>());
  });

  test('synthetic native records keep observed provenance', () async {
    final result = await _keypress('Shortcut', requireObservation: true).prompt(
      source: ScriptedInput(
        Stream.value('c\x1b[901;84;20;12~\r'),
        StringBuffer(),
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    final gesture = (result as Accepted<KeyGesture>).value;
    expect(gesture.key, 'T');
    expect(gesture.modifiers, {KeyModifier.control});
    expect(gesture.provenance, KeyGestureProvenance.observed);
  });

  test(
    'session help keeps background feedback until it is dismissed',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();

      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Policy');
          spinner.start(session: session);
          final pending = _keypress('Shortcut').promptInSession(session);
          await Future<void>.delayed(Duration.zero);
          input.add('\x1bOP');
          await Future<void>.delayed(Duration.zero);
          spinner.update('checking');
          await Future<void>.delayed(Duration.zero);
          input.add('\x1b');
          await Future<void>.delayed(Duration.zero);
          input.add('ca\r');
          await input.close();
          spinner.finish(FeedbackOutcome.completed);
          return await pending;
        },
        source: ScriptedInput(
          input.stream,
          output,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<KeyGesture>).value.key, 'a');
      final transcript = output.toString();
      expect(transcript, contains('Help dismissed.'));
      expect(transcript, contains('Policy: checking'));
      expect(
        transcript.indexOf('Help dismissed.'),
        lessThan(transcript.indexOf('Policy: checking')),
      );
    },
  );

  test(
    'an unrepresentable capture is unavailable rather than invented',
    () async {
      final out = StringBuffer();
      final result = await _keypress('Shortcut').prompt(
        source: ScriptedInput(
          Stream.value('c\x01\r'),
          out,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );
      expect(result, isA<InputEnded<KeyGesture>>());
      expect(out.toString(), contains('Gesture unavailable.'));
      expect(out.toString(), contains('Review: empty'));
    },
  );

  test(
    'observation policy rejects ambiguous reviews until one remains',
    () async {
      final out = StringBuffer();
      final result = await _keypress('Shortcut', requireObservation: true)
          .prompt(
            source: ScriptedInput(
              Stream.value('ca\rrc\x1b[901;66;0;0~\r'),
              out,
              outputProfile: _richProfile,
            ),
            mode: PromptMode.rich,
          );
      final gesture = (result as Accepted<KeyGesture>).value;
      expect(gesture.key, 'B');
      expect(gesture.provenance, KeyGestureProvenance.observed);
      expect(out.toString(), contains('Observation required'));
      expect(out.toString(), contains('ambiguous'));
    },
  );
}

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);
