import 'dart:async';
import 'dart:io';

import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:trelis/src/native_resize.dart';
import 'package:test/test.dart';

import 'support/bounded_wait.dart';
import 'support/projection_text_input_fixture.dart';

void main() {
  test('a console observation reports the live geometry it reads', () {
    var reads = 0;
    final observer = NativeConsoleResizeObserver(() {
      reads++;
      return (columns: 40, rows: 12);
    });

    expect(observer.readDimensions(), (columns: 40, rows: 12));
    expect(reads, 1);
  });

  test('unknown, zero, negative and failing readings are unusable', () {
    final readings = <({int columns, int rows})? Function()>[
      () => null,
      () => (columns: 0, rows: 12),
      () => (columns: 40, rows: 0),
      () => (columns: -1, rows: 12),
      () => throw const FileSystemException('console geometry unavailable'),
    ];

    for (final read in readings) {
      expect(NativeConsoleResizeObserver(read).readDimensions(), isNull);
    }
  });

  test('a console observation coalesces by reporting, not by remembering', () {
    var dimensions = (columns: 80, rows: 24);
    final observer = NativeConsoleResizeObserver(() => dimensions);

    expect(observer.readDimensions(), (columns: 80, rows: 24));
    dimensions = (columns: 30, rows: 10);
    expect(observer.readDimensions(), (columns: 30, rows: 10));
  });

  test('a native observation reads the console the prompt paints to', () {
    expect(
      nativeConsoleResizeObserver(_FakeStdout(columns: 30, rows: 8))
          .readDimensions(),
      (columns: 30, rows: 8),
    );
    expect(
      nativeConsoleResizeObserver(_FakeStdout(hasTerminal: false))
          .readDimensions(),
      isNull,
    );
    expect(
      nativeConsoleResizeObserver(_FakeStdout(fails: true)).readDimensions(),
      isNull,
    );
  });

  test('a native observation keeps a bounded fallback cadence', () {
    final observer = nativeConsoleResizeObserver(_FakeStdout());

    expect(
      observer.fallbackInterval,
      greaterThanOrEqualTo(const Duration(milliseconds: 100)),
    );
    expect(
      observer.fallbackInterval,
      lessThanOrEqualTo(const Duration(seconds: 30)),
    );
  });

  test(
    'a console that cannot install a signal source observes nothing',
    () async {
      final observer = nativeConsoleResizeObserver(
        _FakeStdout(),
        notificationSource: () =>
            throw UnsupportedError('signal watching unsupported'),
      );

      await expectLater(observer.notifications, emitsDone);
      expect(
        observer.fallbackInterval,
        greaterThanOrEqualTo(const Duration(milliseconds: 100)),
      );
      expect(observer.readDimensions(), (columns: 80, rows: 24));
    },
  );

  test('a POSIX console observation is woken by a window change', () async {
    final observer = nativeConsoleResizeObserver(_FakeStdout());
    final seen = Completer<void>();
    final subscription = observer.notifications.listen((_) {
      if (!seen.isCompleted) seen.complete();
    });

    expect(Process.killPid(pid, ProcessSignal.sigwinch), isTrue);
    await seen.future.timeout(const Duration(seconds: 10));
    await subscription.cancel();
  }, skip: !Platform.isWindows ? false : 'requires a POSIX host');

  test('a Windows console observation has no signal source', () async {
    await expectLater(
      nativeConsoleResizeObserver(_FakeStdout()).notifications,
      emitsDone,
    );
  }, skip: Platform.isWindows ? false : 'requires a Windows host');

  test(
    'an idle prompt reflows from a polling-only console observation',
    () async {
      final keys = StreamController<String>();
      final output = StringBuffer();
      var columns = 80;
      final draft = '0123456789' * 6;
      final observer = NativeConsoleResizeObserver(
        () => (columns: columns, rows: 8),
      );

      final result = projectionTextInput('Name', initialValue: draft).prompt(
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 80, rows: 8),
          ),
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      expect(output.toString(), contains('> $draft'));
      expect(output.toString(), isNot(contains('> <')));

      // The console shrinks and raises nothing: no key is sent, so only the
      // bounded fallback poll can notice the new geometry. Bounded-wait for
      // the observable reflow instead of assuming one poll interval passed.
      columns = 30;
      await awaitOutputContains(output, '> <');
      keys.add('\r');
      expect((await result as Accepted<String>).value, draft);
      await keys.close();
    },
  );
}

final class _FakeStdout implements Stdout {
  _FakeStdout({
    this.columns = 80,
    this.rows = 24,
    this.hasTerminal = true,
    this.fails = false,
  });

  final int columns;
  final int rows;
  final bool fails;

  @override
  final bool hasTerminal;

  @override
  int get terminalColumns =>
      fails ? throw const StdoutException('geometry unavailable') : columns;

  @override
  int get terminalLines =>
      fails ? throw const StdoutException('geometry unavailable') : rows;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
