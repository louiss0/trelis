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
    'unidentifiable overlapping owners are refused conservatively',
    () async {
      final firstInput = StreamController<String>();
      addTearDown(firstInput.close);
      final firstAdapter = _LifecycleAdapter(input: firstInput.stream);
      final secondAdapter = _LifecycleAdapter(
        input: const Stream<String>.empty(),
      );
      final firstTheme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => firstAdapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );
      final secondTheme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => secondAdapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final active = firstTheme.textInput('Name').prompt();
      await _waitUntil(() => firstAdapter.activeLeases > 0);

      final overlap = await secondTheme.textInput('Other').prompt();

      expect(overlap, isA<Unavailable<String>>());
      expect(
        (overlap as Unavailable<String>).reason,
        contains('ownership cannot be identified'),
      );
      expect(
        secondAdapter.acquired,
        0,
        reason: 'a refused overlap must not acquire the terminal',
      );

      firstInput.add('Ada\r');
      expect((await active as Accepted<String>).value, 'Ada');
      expect(firstAdapter.acquired, 2);
      expect(firstAdapter.maxActiveLeases, 2);
      expect(firstAdapter.restored, firstAdapter.leasesGranted);

      final later = await secondTheme.textInput('Other').prompt();
      expect(later, isA<InputEnded<String>>());
      expect(secondAdapter.acquired, 2);
      expect(secondAdapter.restored, secondAdapter.leasesGranted);
    },
  );

  test('scripted recipes without ownership identity refuse overlap', () async {
    final firstInput = StreamController<String>();
    addTearDown(firstInput.close);
    final firstOutput = StringBuffer();
    final secondOutput = StringBuffer();
    final firstTheme = PlainTheme(
      io: IoRecipe.scripted(input: firstInput.stream, output: firstOutput),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );
    final secondTheme = PlainTheme(
      io: IoRecipe.scripted(
        input: const Stream<String>.empty(),
        output: secondOutput,
      ),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );

    final active = firstTheme.textInput('Name').prompt();
    await _waitUntil(() => firstOutput.toString().contains('Name'));

    final overlap = await secondTheme.textInput('Other').prompt();

    expect(overlap, isA<Unavailable<String>>());
    expect(
      (overlap as Unavailable<String>).reason,
      contains('ownership cannot be identified'),
    );
    expect(secondOutput.toString(), isEmpty);

    firstInput.add('Ada\r');
    expect((await active as Accepted<String>).value, 'Ada');
    expect(
      await secondTheme.textInput('Other').prompt(),
      isA<InputEnded<String>>(),
    );
  });

  test('unidentifiable owners cannot overlap identified owners in either direction', () async {
    final identifiedInput = StreamController<String>();
    final unidentifiedInput = StreamController<String>();
    addTearDown(identifiedInput.close);
    addTearDown(unidentifiedInput.close);
    final identified = _IdentifiedLifecycleAdapter(
      input: identifiedInput.stream,
      ownershipIdentity: 'identified-output',
    );
    final unidentified = _LifecycleAdapter(input: unidentifiedInput.stream);
    final identifiedTheme = PlainTheme(
      io: IoRecipe.custom(createAdapter: () => identified),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );
    final unidentifiedTheme = PlainTheme(
      io: IoRecipe.custom(createAdapter: () => unidentified),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );

    final identifiedActive = identifiedTheme.textInput('Identified').prompt();
    await _waitUntil(() => identified.activeLeases > 0);
    expect(
      await unidentifiedTheme.textInput('Unidentified').prompt(),
      isA<Unavailable<String>>(),
    );
    expect(unidentified.acquired, 0);

    identifiedInput.add('Ada\r');
    expect((await identifiedActive as Accepted<String>).value, 'Ada');
    await _waitUntil(() => identified.restored == identified.leasesGranted);

    final unidentifiedActive = unidentifiedTheme
        .textInput('Unidentified')
        .prompt();
    await _waitUntil(() => unidentified.activeLeases > 0);
    expect(
      await identifiedTheme.textInput('Identified').prompt(),
      isA<Unavailable<String>>(),
    );
    expect(identified.acquired, 2);

    unidentifiedInput.add('Grace\r');
    expect((await unidentifiedActive as Accepted<String>).value, 'Grace');
    expect(unidentified.restored, unidentified.leasesGranted);
  });

  test('identified ownership conflicts remain refused while distinct identities overlap', () async {
    final firstInput = StreamController<String>();
    addTearDown(firstInput.close);
    final identity = Object();
    final first = _IdentifiedLifecycleAdapter(
      input: firstInput.stream,
      ownershipIdentity: identity,
    );
    final sameIdentity = _IdentifiedLifecycleAdapter(
      input: const Stream<String>.empty(),
      ownershipIdentity: identity,
    );
    final distinct = _IdentifiedLifecycleAdapter(
      input: const Stream<String>.empty(),
      ownershipIdentity: Object(),
    );
    PlainTheme themeFor(IoAdapter adapter) => PlainTheme(
      io: IoRecipe.custom(createAdapter: () => adapter),
      interaction: const InteractionPreferences(mode: PromptMode.linear),
    );
    final firstTheme = themeFor(first);
    final sameTheme = themeFor(sameIdentity);
    final distinctTheme = themeFor(distinct);

    final active = firstTheme.textInput('First').prompt();
    await _waitUntil(() => first.activeLeases > 0);

    final conflict = await sameTheme.textInput('Conflict').prompt();
    expect(conflict, isA<Unavailable<String>>());
    expect(
      (conflict as Unavailable<String>).reason,
      contains('active theme owner'),
    );
    expect(sameIdentity.acquired, 0);

    expect(
      await distinctTheme.textInput('Distinct').prompt(),
      isA<InputEnded<String>>(),
    );
    expect(distinct.acquired, 2);
    expect(distinct.restored, distinct.leasesGranted);

    firstInput.add('Ada\r');
    expect((await active as Accepted<String>).value, 'Ada');
    expect(first.restored, first.leasesGranted);
  });

  test('custom adapter leases balance across prompt outcomes', () async {
    Future<void> expectBalanced(
      Stream<String> input,
      Matcher matcher, {
      String? Function(String value)? validate,
    }) async {
      final adapter = _LifecycleAdapter(input: input);
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name', validate: validate).prompt();

      expect(result, matcher);
      expect(
        adapter.acquired,
        2,
        reason:
            'the active period and legacy prompt leases both remain balanced',
      );
      expect(adapter.maxActiveLeases, 2);
      expect(adapter.restored, adapter.leasesGranted);
    }

    await expectBalanced(Stream.value('Ada\r'), isA<Accepted<String>>());
    await expectBalanced(Stream.value('/cancel\r'), isA<Cancelled<String>>());
    await expectBalanced(Stream.value('\x03'), isA<Interrupted<String>>());
    await expectBalanced(
      const Stream<String>.empty(),
      isA<InputEnded<String>>(),
    );
    await expectBalanced(
      Stream.value('bad\r\x7f\x7f\x7fok\r'),
      isA<Accepted<String>>(),
      validate: (value) => value == 'ok' ? null : 'not ok',
    );
  });

  test(
    'feedback and a prompt share one custom adapter active period',
    () async {
      final input = StreamController<String>();
      addTearDown(input.close);
      final adapter = _LifecycleAdapter(input: input.stream);
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final feedback = await theme.spinner('Working').start();
      final prompt = theme.textInput('Name').prompt();
      input.add('Ada\r');

      expect((await prompt as Accepted<String>).value, 'Ada');
      expect(adapter.acquired, 2);
      expect(
        adapter.restored,
        1,
        reason: 'feedback keeps the period lease active',
      );

      await feedback.finish(FeedbackOutcome.completed);
      expect(adapter.acquired, 2);
      expect(adapter.maxActiveLeases, 2);
      expect(adapter.restored, adapter.leasesGranted);
    },
  );

  test(
    'acquisition failure closes no lease and does not retain ownership',
    () async {
      final failure = StateError('acquire failed');
      final adapter = _LifecycleAdapter(
        input: const Stream<String>.empty(),
        acquireError: failure,
      );
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      await expectLater(
        theme.textInput('Name').prompt(),
        throwsA(same(failure)),
      );
      expect(adapter.acquired, 1);
      expect(adapter.restored, 0);

      adapter.acquireError = null;
      expect(await theme.textInput('Name').prompt(), isA<InputEnded<String>>());
      expect(adapter.acquired, 3);
      expect(adapter.leasesGranted, 2);
      expect(adapter.restored, adapter.leasesGranted);
    },
  );

  test(
    'restoration failure is recorded while the committed outcome survives',
    () async {
      final failure = StateError('restore failed');
      final adapter = _LifecycleAdapter(
        input: Stream.value('Ada\r'),
        restoreError: failure,
        restoreFailureLease: 1,
      );
      final theme = PlainTheme(
        io: IoRecipe.custom(createAdapter: () => adapter),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
      expect(adapter.acquired, 2);
      expect(adapter.restored, 2);
      expect(theme.cleanupFailures, contains(same(failure)));
    },
  );
}

Future<void> _waitUntil(bool Function() predicate) async {
  for (var i = 0; i < 200; i++) {
    if (predicate()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('condition was not met before the test deadline');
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

class _LifecycleAdapter implements IoAdapter {
  _LifecycleAdapter({
    required this.input,
    StringSink? output,
    this.acquireError,
    this.restoreError,
    this.restoreFailureLease,
  }) : output = output ?? StringBuffer();

  @override
  final Stream<String> input;

  @override
  final StringSink output;

  Object? acquireError;
  Object? restoreError;
  final int? restoreFailureLease;
  var acquired = 0;
  var leasesGranted = 0;
  var restored = 0;
  var activeLeases = 0;
  var maxActiveLeases = 0;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {};

  @override
  TerminalLease acquire() {
    acquired++;
    final acquisitionFailure = acquireError;
    if (acquisitionFailure != null) throw acquisitionFailure;
    leasesGranted++;
    final leaseNumber = leasesGranted;
    activeLeases++;
    if (activeLeases > maxActiveLeases) maxActiveLeases = activeLeases;
    return TerminalLease(() {
      activeLeases--;
      restored++;
      final restorationFailure = restoreError;
      if (restorationFailure != null && leaseNumber == restoreFailureLease) {
        throw restorationFailure;
      }
    });
  }
}

final class _IdentifiedLifecycleAdapter extends _LifecycleAdapter
    implements IoAdapterOwnershipIdentity {
  _IdentifiedLifecycleAdapter({
    required super.input,
    required this.ownershipIdentity,
  });

  @override
  final Object ownershipIdentity;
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
