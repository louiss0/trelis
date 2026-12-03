import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:trelis/trelis.dart' as public_api;

void main() {
  test('supplemental internal prompt-session evidence: rich input repaints at observed resize geometry', () async {
    final keys = StreamController<String>();
    final resized = StreamController<void>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 10, rows: 4),
    );

    final result = TerminalSession.run(
      (session) => promptProjectionTextInputWithSession(
        session,
        label: 'A long label',
        initialValue: 'abcdefgh',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 30, rows: 10),
        ),
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    resized.add(null);
    await pumpEventQueue();

    expect(output.toString(), contains('> <cdefgh'));

    keys.add('\r');
    expect((await result as Accepted<String>).value, 'abcdefgh');
    await keys.close();
    await resized.close();
  });

  test(
    'public themed rich input repaints at observed resize geometry',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 10, rows: 4),
      );
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(
          input: keys.stream,
          output: output,
          profile: public_api.OutputProfile(
            cursor: public_api.CapabilitySupport.supported,
            geometry: public_api.OutputGeometry.fixed(columns: 30, rows: 10),
          ),
          resizeObserver: observer,
        ),
        interaction: const public_api.InteractionPreferences(
          mode: public_api.PromptMode.rich,
        ),
      );

      final result = theme
          .textInput('A long label', initialValue: 'abcdefgh')
          .prompt();
      await pumpEventQueue();
      resized.add(null);
      await pumpEventQueue();

      expect(output.toString(), contains('> <cdefgh'));

      keys.add('\r');
      expect((await result as public_api.Accepted<String>).value, 'abcdefgh');
      await keys.close();
      await resized.close();
    },
  );

  test('fallback polling repaints a public themed rich input', () async {
    final keys = StreamController<String>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      const Stream<void>.empty(),
      () => (columns: 10, rows: 4),
      fallbackInterval: const Duration(milliseconds: 100),
    );
    final theme = public_api.PlainTheme(
      io: public_api.IoRecipe.scripted(
        input: keys.stream,
        output: output,
        profile: public_api.OutputProfile(
          cursor: public_api.CapabilitySupport.supported,
          geometry: public_api.OutputGeometry.fixed(columns: 30, rows: 10),
        ),
        resizeObserver: observer,
      ),
      interaction: const public_api.InteractionPreferences(
        mode: public_api.PromptMode.rich,
      ),
    );

    final result = theme
        .textInput('A long label', initialValue: 'abcdefgh')
        .prompt();
    await pumpEventQueue();
    final wait = Stopwatch()..start();
    while (!output.toString().contains('> <cdefgh') &&
        wait.elapsed < const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(output.toString(), contains('> <cdefgh'));

    keys.add('\r');
    expect((await result as public_api.Accepted<String>).value, 'abcdefgh');
    await keys.close();
  });

  test('supplemental internal prompt-session evidence: invalid or unchanged resize observations do not repaint', () async {
    final keys = StreamController<String>();
    final resized = StreamController<void>();
    final output = StringBuffer();
    var calls = 0;
    final observer = _ResizeObserver(resized.stream, () {
      calls++;
      return switch (calls) {
        1 => (columns: 20, rows: 4),
        2 => null,
        3 => (columns: 0, rows: 4),
        _ => throw StateError('dimension probe failed'),
      };
    });

    final result = TerminalSession.run(
      (session) => promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        initialValue: 'abcdefgh',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 20, rows: 4),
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

    expect(RegExp(r'> abcdefgh').allMatches(output.toString()).length, 1);

    keys.add('\r');
    expect((await result as Accepted<String>).value, 'abcdefgh');
    await keys.close();
    await resized.close();
  });

  test('supplemental internal prompt-session evidence: writer failure during resize repaint fails the active prompt', () async {
    final keys = StreamController<String>();
    final resized = StreamController<void>();
    final output = _ControlledFailingSink();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 10, rows: 4),
    );

    final result = TerminalSession.run(
      (session) => promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        initialValue: 'abcdefgh',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 30, rows: 10),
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
  });

  test('supplemental internal prompt-session evidence: resize observation is cancelled when the prompt exits', () async {
    final keys = StreamController<String>();
    late final _ResizeObserver observer;
    final resized = StreamController<void>(
      onCancel: () => observer.cancelled = true,
    );
    observer = _ResizeObserver(resized.stream, () => (columns: 20, rows: 4));

    final result = TerminalSession.run(
      (session) => promptProjectionTextInputWithSession(
        session,
        label: 'Name',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        keys.stream,
        StringBuffer(),
        outputProfile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 20, rows: 4),
        ),
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    keys.add('\r');
    expect((await result as Accepted<String>).value, '');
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
