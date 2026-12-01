import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/testing/compat_api.dart';

void main() {
  test('projection rich input repaints at observed resize geometry', () async {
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

  test('invalid or unchanged resize observations do not repaint', () async {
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

  test('resize observation is cancelled when the prompt exits', () async {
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

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._read);

  var cancelled = false;

  @override
  final Stream<void> notifications;

  final ({int columns, int rows})? Function() _read;

  @override
  Duration get fallbackInterval => const Duration(days: 1);

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
