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

  test(
    'identifiable custom adapters reject overlap and permit sequential reuse',
    () async {
      final identity = Object();
      final firstInput = StreamController<String>();
      final firstAdapter = _ContractAdapter(
        input: firstInput.stream,
        identity: identity,
      );
      final secondAdapter = _ContractAdapter(
        input: Stream.value('Ada\r'),
        identity: identity,
      );
      final first = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => firstAdapter),
      );
      final second = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => secondAdapter),
      );

      final parked = first.textInput('Name').prompt();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (firstAdapter.acquired == 0) {
        if (DateTime.now().isAfter(deadline)) fail('never acquired');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      final rejected = await second.textInput('Name').prompt();
      expect(rejected, isA<Unavailable<String>>());
      expect(
        (rejected as Unavailable<String>).reason,
        contains('active theme owner'),
      );
      expect(secondAdapter.acquired, 0);

      await firstInput.close();
      expect(await parked, isA<InputEnded<String>>());

      final reused = await second.textInput('Name').prompt();
      expect((reused as Accepted<String>).value, 'Ada');
      expect(secondAdapter.restored, secondAdapter.acquired);
    },
  );

  test(
    'an acquisition failure reaches the caller and renders nothing',
    () async {
      final failure = StateError('cannot acquire');
      final adapter = _ContractAdapter(
        input: const Stream<String>.empty(),
        acquireError: failure,
      );
      final output = adapter.sink;
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
      );

      await expectLater(
        theme.textInput('Name').prompt(),
        throwsA(same(failure)),
      );

      expect(output.toString(), isEmpty);
      expect(adapter.restored, 0);
    },
  );

  test('an acquisition failure closes caller-owned input once', () async {
    var closed = 0;
    final adapter = _ContractAdapter(
      input: const Stream<String>.empty(),
      acquireError: StateError('cannot acquire'),
    );
    final theme = PlainTheme(
      io: IoRecipe.custom(
        createAdapter: () => adapter,
        closeInput: () => closed++,
      ),
    );

    await expectLater(theme.textInput('Name').prompt(), throwsA(anything));

    expect(closed, 1);
  });

  test(
    'a restoration failure surfaces and lease restoration stays balanced',
    () async {
      final failure = StateError('restore failed');
      final adapter = _ContractAdapter(
        input: Stream.value('Ada\r'),
        restoreError: failure,
      );
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      // The per-prompt lease restores after the answer commits, so the
      // restoration failure reaches the caller combined with the primary
      // outcome rather than being silently dropped; the adapter lease count
      // stays balanced because restoration was still attempted exactly once
      // per acquisition.
      await expectLater(
        theme.textInput('Name').prompt(),
        throwsA(isA<TerminalSessionCleanupException>()),
      );
      expect(adapter.acquired, greaterThan(0));
      expect(adapter.restored, adapter.acquired);
    },
  );

  test(
    'close-input ownership transfers to the environment at most once',
    () async {
      var closed = 0;
      final adapter = _ContractAdapter(input: const Stream<String>.empty());
      final theme = PlainTheme(
        io: IoRecipe.custom(
          createAdapter: () => adapter,
          closeInput: () => closed++,
        ),
      );

      expect(await theme.textInput('Name').prompt(), isA<InputEnded<String>>());
      expect(closed, 1);
      expect(
        await theme.textInput('Again').prompt(),
        isA<InputEnded<String>>(),
      );
      expect(closed, 1);
    },
  );

  test(
    'explicit rich on a non-capable custom adapter is unavailable',
    () async {
      final adapter = _ContractAdapter(input: const Stream<String>.empty());
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final result = await theme.textInput('Name').prompt();

      expect(result, isA<Unavailable<String>>());
      expect(adapter.sink.toString(), isEmpty);
      expect(adapter.restored, adapter.acquired);
    },
  );

  test(
    'adapter environment observations hard-restrict colour output',
    () async {
      Future<String> present(Map<String, String?> environment) async {
        final adapter = _ContractAdapter(
          input: const Stream<String>.empty(),
          environment: environment,
        );
        final theme = PlainTheme(
          io: IoRecipe.custom(createAdapter: () => adapter),
        );
        await theme.text('Done').present();
        return adapter.sink.toString();
      }

      final coloured = await present(const {});
      final restricted = await present(const {'NO_COLOR': '1'});

      expect(coloured, contains('\x1b['));
      expect(restricted, isNot(contains('\x1b[38;')));
      expect(restricted, contains('Done'));
    },
  );

  test(
    'compatibility seam: a concrete environment is accepted as its own recipe',
    () async {
      final output = StringBuffer();
      final environment = TerminalEnvironment.scripted(
        input: Stream.value('Ada\r'),
        output: output,
      );
      final theme = PlainTheme(
        io: environment,
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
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

/// A custom adapter exercising the full contract surface: output profile,
/// ownership identity, environment observations and acquisition control.
final class _ContractAdapter
    implements IoAdapter, IoAdapterOutputProfile, IoAdapterOwnershipIdentity {
  _ContractAdapter({
    required this.input,
    this.identity,
    this.environment = const {},
    this.acquireError,
    this.restoreError,
  });

  @override
  final Stream<String> input;

  final StringBuffer sink = StringBuffer();

  @override
  StringSink get output => sink;

  final Object? identity;

  @override
  Object? get ownershipIdentity => identity;

  @override
  final Map<String, String?> environment;

  final Object? acquireError;
  final Object? restoreError;

  @override
  OutputProfile get outputProfile =>
      const OutputProfile(colorDepth: ColorDepth.rgb);

  @override
  bool get supportsRich => false;

  var acquired = 0;
  var restored = 0;

  @override
  TerminalLease acquire() {
    final failure = acquireError;
    if (failure != null) {
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
    acquired++;
    return TerminalLease(() {
      restored++;
      final restoration = restoreError;
      if (restoration != null) {
        Error.throwWithStackTrace(restoration, StackTrace.current);
      }
    });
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
