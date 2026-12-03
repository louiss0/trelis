import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/prompt_surface.dart' show ChoiceProjectionKind;
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  Future<PromptResult<String>> promptChoice(
    TerminalSession session,
    List<Choice<String>> choices,
  ) => promptProjectionSingleChoiceWithSession<String>(
    session,
    label: 'Pick',
    kind: ChoiceProjectionKind.select,
    choices: choices,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  );

  final choices = [Choice('a', 'Alpha'), Choice('b', 'Beta')];

  test(
    'rich choice frames repaint through the centralized resize observer',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 12, rows: 5),
      );

      final result = TerminalSession.run(
        (session) => promptChoice(session, choices),
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 40, rows: 10),
          ),
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      expect('1. Alpha'.allMatches(output.toString()).length, 1);

      resized.add(null);
      await pumpEventQueue();

      expect(
        '1. Alpha'.allMatches(output.toString()).length,
        2,
        reason: 'the session-owned resize observer repaints the current frame',
      );
      expect(output.toString(), contains('2. Beta'));

      keys.add('\r');
      expect((await result as Accepted<String>).value, 'a');
      await keys.close();
      await resized.close();
    },
  );

  test(
    'invalid or unchanged resize observations do not repaint choice frames',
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
        (session) => promptChoice(session, choices),
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 40, rows: 10),
          ),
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

      expect('1. Alpha'.allMatches(output.toString()).length, 1);

      keys.add('\r');
      expect((await result as Accepted<String>).value, 'a');
      await keys.close();
      await resized.close();
    },
  );

  test('fallback polling repaints a rich choice frame', () async {
    final keys = StreamController<String>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      const Stream<void>.empty(),
      () => (columns: 30, rows: 8),
      fallbackInterval: const Duration(milliseconds: 100),
    );

    final result = TerminalSession.run(
      (session) => promptChoice(session, choices),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 40, rows: 10),
        ),
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    final wait = Stopwatch()..start();
    while ('1. Alpha'.allMatches(output.toString()).length < 2 &&
        wait.elapsed < const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect('1. Alpha'.allMatches(output.toString()).length, 2);

    keys.add('\r');
    expect((await result as Accepted<String>).value, 'a');
    await keys.close();
  });

  test(
    'writer failure during choice resize repaint reaches the prompt',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = _ControlledFailingSink();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 30, rows: 8),
      );

      final result = TerminalSession.run(
        (session) => promptChoice(session, choices),
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 40, rows: 10),
          ),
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

  test(
    'choice resize observation is cancelled when the prompt exits',
    () async {
      final keys = StreamController<String>();
      late final _ResizeObserver observer;
      final resized = StreamController<void>(
        onCancel: () => observer.cancelled = true,
      );
      observer = _ResizeObserver(resized.stream, () => (columns: 40, rows: 10));

      final result = TerminalSession.run(
        (session) => promptChoice(session, choices),
        source: ScriptedInput(
          keys.stream,
          StringBuffer(),
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 40, rows: 10),
          ),
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      keys.add('\r');
      expect((await result as Accepted<String>).value, 'a');
      await pumpEventQueue();

      expect(observer.cancelled, isTrue);
      await keys.close();
      await resized.close();
    },
  );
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
