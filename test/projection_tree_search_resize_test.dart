import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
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

  final orderChoices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];
  final searchChoices = [Choice('a', 'Apple'), Choice('b', 'Banana')];

  final richProfile = OutputProfile(
    cursor: CapabilitySupport.supported,
    geometry: OutputGeometry.fixed(columns: 40, rows: 10),
  );

  Future<PromptResult<String>> treePrompt(TerminalSession session) {
    return promptProjectionTreeSelectWithSession<String>(
      session,
      label: 'Pick',
      nodes: nodes(),
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    );
  }

  Future<PromptResult<List<String>>> orderPrompt(TerminalSession session) {
    return promptProjectionOrderWithSession<String>(
      session,
      label: 'Order',
      choices: orderChoices,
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

  /// Runs one rich projection prompt through a resize notification and
  /// returns the transcript bytes for renderer assertions.
  Future<String> runResizeScenario(
    Future<PromptResult<Object?>> Function(TerminalSession) promptFor, {
    required String keys,
  }) async {
    final input = StreamController<String>();
    final resized = StreamController<void>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 24, rows: 8),
    );
    await TerminalSession.run(
      (session) async {
        final prompt = promptFor(session);
        await pumpEventQueue();
        resized.add(null);
        await pumpEventQueue();
        input.add(keys);
        await input.close();
        await prompt;
      },
      source: ScriptedInput(
        input.stream,
        output,
        outputProfile: richProfile,
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    return output.toString();
  }

  test('rich tree resize repaint uses centralized machinery', () async {
    final output = await runResizeScenario(treePrompt, keys: '\r');

    expect(
      'Branch'.allMatches(output).length,
      greaterThan(1),
      reason: 'the resize observer repaints the current frame',
    );
  });

  test('rich order resize repaint uses centralized machinery', () async {
    final output = await runResizeScenario(orderPrompt, keys: '\r');

    expect(
      'Alpha'.allMatches(output).length,
      greaterThan(1),
      reason: 'the resize observer repaints the current ordering frame',
    );
  });

  test('rich search resize repaint uses centralized machinery', () async {
    final output = await runResizeScenario(searchPrompt, keys: 'banana\r\r');

    expect(
      'Fruit'.allMatches(output).length,
      greaterThan(1),
      reason: 'the resize observer repaints the current search frame',
    );
    expect(output, contains('Banana'));
  });

  test(
    'invalid or unchanged resize observations do not repaint tree frames',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = StringBuffer();
      var calls = 0;
      final observer = _ResizeObserver(resized.stream, () {
        calls++;
        return switch (calls) {
          1 => (columns: 40, rows: 10),
          2 => null,
          3 => (columns: 0, rows: 10),
          _ => throw StateError('dimension probe failed'),
        };
      });

      final result = TerminalSession.run(
        (session) => treePrompt(session),
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: richProfile,
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      resized.addError(StateError('watcher failed'));
      await pumpEventQueue();
      for (var i = 0; i != 4; i++) {
        resized.add(null);
        await pumpEventQueue();
      }

      expect('Branch'.allMatches(output.toString()).length, 1);

      keys.add('\r');
      expect((await result as Accepted<String>).value, 'branch');
      await keys.close();
      await resized.close();
    },
  );

  test('fallback polling repaints a rich order frame', () async {
    final keys = StreamController<String>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      const Stream<void>.empty(),
      () => (columns: 30, rows: 8),
      fallbackInterval: const Duration(milliseconds: 100),
    );

    final result = TerminalSession.run(
      (session) => orderPrompt(session),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: richProfile,
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    final wait = Stopwatch()..start();
    while ('Alpha'.allMatches(output.toString()).length < 2 &&
        wait.elapsed < const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect('Alpha'.allMatches(output.toString()).length, 2);

    keys.add('\r');
    expect((await result as Accepted<List<String>>).value, ['a', 'b']);
    await keys.close();
  });

  test(
    'writer failure during tree resize repaint reaches the prompt',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = _ControlledFailingSink();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 30, rows: 8),
      );

      final result = TerminalSession.run(
        (session) => treePrompt(session),
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: richProfile,
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      output.fail = true;
      resized.add(null);

      await expectLater(result, throwsA(isStateError));
      await keys.close();
      await resized.close();
    },
  );

  test('tree resize observation is cancelled when the prompt exits', () async {
    final keys = StreamController<String>();
    late final _ResizeObserver observer;
    final resized = StreamController<void>(
      onCancel: () => observer.cancelled = true,
    );
    observer = _ResizeObserver(resized.stream, () => (columns: 40, rows: 10));

    final result = TerminalSession.run(
      (session) => treePrompt(session),
      source: ScriptedInput(
        keys.stream,
        StringBuffer(),
        outputProfile: richProfile,
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    keys.add('\r');
    expect((await result as Accepted<String>).value, 'branch');
    await pumpEventQueue();

    expect(observer.cancelled, isTrue);
    await keys.close();
    await resized.close();
  });
}

final class _ControlledFailingSink implements StringSink {
  final StringBuffer buffer = StringBuffer();
  var fail = false;

  void _writeObject(Object? object) {
    if (fail) throw StateError('writer failed');
    buffer.write(object);
  }

  @override
  void write(Object? object) => _writeObject(object);

  @override
  void writeAll(Iterable objects, [String separator = '']) {
    if (fail) throw StateError('writer failed');
    buffer.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    if (fail) throw StateError('writer failed');
    buffer.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) => _writeObject('$object\n');
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(
    this.notifications,
    this._read, {
    this.fallbackInterval = const Duration(days: 1),
  });

  var cancelled = false;

  @override
  final Stream<void> notifications;

  @override
  final Duration fallbackInterval;

  final ({int columns, int rows})? Function() _read;

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
