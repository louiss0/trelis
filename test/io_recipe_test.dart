import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/trelis.dart';

void main() {
  test('a native recipe selects an explicit native output', () {
    final theme = PlainTheme(io: IoRecipe.native(output: stderr));

    expect(theme, isA<PlainTheme>());
  });
  test('a scripted recipe drives a public theme prompt', () async {
    final output = StringBuffer();
    final theme = PlainTheme(
      io: IoRecipe.scripted(input: Stream.value('Ada\r'), output: output),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );

    final result = await theme.textInput('Name').prompt();

    expect((result as Accepted<String>).value, 'Ada');
    expect(output.toString(), contains('Name'));
  });

  test(
    'a scripted recipe carries resize observation into a rich prompt',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>();
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 10, rows: 4),
      );
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: keys.stream,
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 30, rows: 10),
          ),
          resizeObserver: observer,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final result = theme
          .textInput('A long label', initialValue: 'abcdefgh')
          .prompt();
      await pumpEventQueue();
      resized.add(null);
      await pumpEventQueue();

      expect(output.toString(), contains('> <cdefgh'));

      keys.add('\r');
      expect((await result as Accepted<String>).value, 'abcdefgh');
      await keys.close();
      await resized.close();
    },
  );

  test('a custom adapter contributes profile and resize observation', () async {
    final keys = StreamController<String>();
    final resized = StreamController<void>();
    final output = StringBuffer();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 10, rows: 4),
    );
    final adapters = <_ControlledAdapter>[];
    final theme = PlainTheme(
      io: IoRecipe.custom(
        createAdapter: () {
          final adapter = _ControlledAdapter(
            input: keys.stream,
            output: output,
            observer: observer,
          );
          adapters.add(adapter);
          return adapter;
        },
      ),
      interaction: const InteractionPreferences(mode: PromptMode.rich),
    );

    final result = theme
        .textInput('A long label', initialValue: 'abcdefgh')
        .prompt();
    await pumpEventQueue();
    resized.add(null);
    await pumpEventQueue();

    expect(output.toString(), contains('> <cdefgh'));

    keys.add('\r');
    expect((await result as Accepted<String>).value, 'abcdefgh');
    expect(adapters.single.acquired, greaterThan(0));
    expect(adapters.single.restored, adapters.single.acquired);
    await keys.close();
    await resized.close();
  });

  test(
    'one custom recipe creates a fresh adapter for each theme owner',
    () async {
      final adapters = <_EmptyAdapter>[];
      IoAdapter createAdapter() {
        final adapter = _EmptyAdapter();
        adapters.add(adapter);
        return adapter;
      }

      final recipe = IoRecipe.custom(createAdapter: createAdapter);
      PlainTheme(io: recipe);
      final prompted = PlainTheme(io: recipe);

      expect(adapters, hasLength(2));

      final result = await prompted.textInput('Name').prompt();

      expect(result, isA<InputEnded<String>>());
      expect(adapters[1].acquired, greaterThan(0));
      expect(adapters[1].restored, adapters[1].acquired);
    },
  );
}

final class _EmptyAdapter implements IoAdapter {
  @override
  Stream<String> get input => const Stream<String>.empty();

  final StringBuffer _output = StringBuffer();

  @override
  StringSink get output => _output;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {};

  var acquired = 0;
  var restored = 0;

  @override
  TerminalLease acquire() {
    acquired++;
    return TerminalLease(() => restored++);
  }
}

final class _ControlledAdapter
    implements IoAdapter, IoAdapterOutputProfile, IoAdapterResizeObserver {
  _ControlledAdapter({
    required this.input,
    required this.output,
    required this.observer,
  });

  @override
  final Stream<String> input;

  @override
  final StringSink output;

  final TerminalResizeObserver observer;

  @override
  OutputProfile get outputProfile => OutputProfile(
    cursor: CapabilitySupport.supported,
    geometry: OutputGeometry.fixed(columns: 30, rows: 10),
  );

  @override
  TerminalResizeObserver get resizeObserver => observer;

  @override
  bool get supportsRich => true;

  @override
  Map<String, String?> get environment => const {};

  var acquired = 0;
  var restored = 0;

  @override
  TerminalLease acquire() {
    acquired++;
    return TerminalLease(() => restored++);
  }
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
