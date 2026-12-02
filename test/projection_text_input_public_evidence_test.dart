import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/trelis.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);

final _alternateRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  alternateScreen: CapabilitySupport.supported,
  colorDepth: ColorDepth.none,
  glyphs: GlyphSet.ascii,
  geometry: OutputGeometry.fixed(columns: 80, rows: 24),
);

void main() {
  group('public declarative automatic interaction evidence', () {
    Future<String> outputFor({
      required PromptMode mode,
      required OutputProfile profile,
    }) async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value('Ada\r'),
          output: output,
          profile: profile,
        ),
        interaction: InteractionPreferences(mode: mode),
      );

      final result = await theme.textInput('Name').prompt();

      expect((result as Accepted<String>).value, 'Ada');
      return output.toString();
    }

    test('automatic mode is byte-identical to explicit rich mode on rich-capable output', () async {
      expect(
        await outputFor(mode: PromptMode.automatic, profile: _richProfile),
        await outputFor(mode: PromptMode.rich, profile: _richProfile),
      );
    });

    test('automatic mode is byte-identical to explicit linear fallback on non-rich output', () async {
      final automatic = await outputFor(
        mode: PromptMode.automatic,
        profile: const OutputProfile(),
      );

      expect(
        automatic,
        await outputFor(
          mode: PromptMode.linear,
          profile: const OutputProfile(),
        ),
      );
      expect(automatic, contains('Current text: Ada'));
      expect(automatic, isNot(contains('\x1b[2K')));
    });
  });

  group('public fragmented input evidence', () {
    Future<String> acceptedValue(List<String> chunks) async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.fromIterable(chunks),
          output: output,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.linear),
      );

      final result = await theme.textInput('Name').prompt();
      return (result as Accepted<String>).value;
    }

    test('fragmented bracketed-paste frames reassemble before command interpretation', () async {
      expect(
        await acceptedValue(const [
          '\x1b',
          '[2',
          '00~/cancel',
          '\x1b',
          '[2',
          '01~',
          '\r',
        ]),
        '/cancel',
      );
    });

    test(
      'fragmented terminal key sequences decode before editing observes them',
      () async {
        expect(await acceptedValue(const ['a', '\x1b', '[D', 'X', '\r']), 'Xa');
      },
    );

    test(
      'fragmented Unicode code points resegment into one editable grapheme',
      () async {
        final output = StringBuffer();
        final theme = PlainTheme(
          io: IoRecipe.scripted(
            input: Stream.fromIterable(const ['e', '́', '\x7f', 'x', '\r']),
            output: output,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final result = await theme.textInput('Name').prompt();

        expect((result as Accepted<String>).value, 'x');
        expect(
          output.toString(),
          contains(
            'Current text: é\n'
            'Cursor position: 1 of 1 graphemes.',
          ),
        );
      },
    );
  });

  group('public distinct outcome evidence', () {
    Future<PromptResult<String>> runOutcome({
      required InteractionPreferences interaction,
      required Stream<String> input,
      OutputProfile profile = const OutputProfile(),
    }) async {
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: input,
          output: StringBuffer(),
          profile: profile,
        ),
        interaction: interaction,
      );
      return theme.textInput('Name').prompt();
    }

    test(
      'acceptance is distinct in rich, linear and screen-reader forms',
      () async {
        const forms = [
          InteractionPreferences(mode: PromptMode.linear),
          InteractionPreferences(mode: PromptMode.rich),
          InteractionPreferences(screenReader: ScreenReaderPreference.on),
        ];

        for (final interaction in forms) {
          final result = await runOutcome(
            interaction: interaction,
            input: Stream.value('ok\r'),
            profile: _richProfile,
          );
          expect((result as Accepted<String>).value, 'ok');
        }
      },
    );

    test(
      'cancellation is distinct in linear, rich and screen-reader forms',
      () async {
        final cases = [
          (const InteractionPreferences(mode: PromptMode.linear), '/cancel\r'),
          (const InteractionPreferences(mode: PromptMode.rich), 'x\x1bignored'),
          (
            const InteractionPreferences(
              screenReader: ScreenReaderPreference.on,
            ),
            '/cancel\r',
          ),
        ];

        for (final (interaction, input) in cases) {
          expect(
            await runOutcome(
              interaction: interaction,
              input: Stream.value(input),
              profile: _richProfile,
            ),
            isA<Cancelled<String>>(),
          );
        }
      },
    );

    test(
      'interruption and EOF are distinct in rich and linear forms',
      () async {
        for (final mode in [PromptMode.linear, PromptMode.rich]) {
          final interaction = InteractionPreferences(mode: mode);
          expect(
            await runOutcome(
              interaction: interaction,
              input: Stream.value('draft\x03'),
              profile: _richProfile,
            ),
            isA<Interrupted<String>>(),
          );
          expect(
            await runOutcome(
              interaction: interaction,
              input: const Stream<String>.empty(),
              profile: _richProfile,
            ),
            isA<InputEnded<String>>(),
          );
        }
      },
    );

    test('explicit rich interaction on non-capable output is distinctly unavailable', () async {
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value('ignored\r'),
          output: output,
          profile: const OutputProfile(),
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final result = await theme.textInput('Name').prompt();

      expect(result, isA<Unavailable<String>>());
      expect(
        (result as Unavailable<String>).reason,
        contains('Rich interaction'),
      );
      expect(output.toString(), isEmpty);
    });
  });

  group('public failure, resize and lifecycle evidence', () {
    test(
      'custom input failure propagates and restoration stays balanced',
      () async {
        final input = StreamController<String>();
        final failure = StateError('input failed');
        final adapter = _LifecycleAdapter(input: input.stream);
        final theme = PlainTheme(
          io: IoRecipe.custom(createAdapter: () => adapter),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final result = theme.textInput('Name').prompt();
        await pumpEventQueue();
        input.addError(failure);

        await expectLater(result, throwsA(same(failure)));
        await pumpEventQueue();
        expect(adapter.restored, adapter.acquired);
        await input.close();
      },
    );

    test(
      'writer failure during resize repaint reaches a public projection prompt',
      () async {
        final input = StreamController<String>();
        final resized = StreamController<void>();
        final output = _ControlledFailingSink();
        final observer = _ResizeObserver(
          resized.stream,
          () => (columns: 10, rows: 4),
        );
        final adapter = _ResizeLifecycleAdapter(
          input: input.stream,
          output: output,
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 30, rows: 10),
          ),
          resizeObserver: observer,
        );
        final theme = PlainTheme(
          io: IoRecipe.custom(createAdapter: () => adapter),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );

        final result = theme
            .textInput('Name', initialValue: 'abcdefgh')
            .prompt();
        await pumpEventQueue();
        output.fail = true;
        resized.add(null);

        await expectLater(result, throwsA(isStateError));
        await pumpEventQueue();
        expect(adapter.restored, adapter.acquired);
        await input.close();
        await resized.close();
      },
    );
  });

  group('public modal-help coordination evidence', () {
    test(
      'linear dismissal replays deferred feedback before continuing the prompt',
      () async {
        final input = StreamController<String>();
        final output = StringBuffer();
        final theme = PlainTheme(
          io: IoRecipe.scripted(input: input.stream, output: output),
          interaction: const InteractionPreferences(mode: PromptMode.linear),
        );

        final prompt = theme.textInput('Name').prompt();
        await pumpEventQueue();
        input.add('ab\x1bOP');
        await pumpEventQueue();
        expect(output.toString(), contains('Help:'));

        await theme.text('deferred work').present();
        expect(output.toString(), isNot(contains('deferred work')));

        input.add('\x1bok\r');
        final result = await prompt;
        expect((result as Accepted<String>).value, 'abok');

        final transcript = output.toString();
        final dismissal = transcript.indexOf('Help dismissed.');
        final deferred = transcript.indexOf('deferred work');
        expect(dismissal, isNonNegative);
        expect(deferred, greaterThan(dismissal));
        expect(
          transcript.indexOf('Current text: ab', deferred),
          greaterThan(deferred),
        );
        await input.close();
      },
    );

    test('rich alternate-screen dismissal restores deferred feedback after leaving help', () async {
      final input = StreamController<String>();
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: input.stream,
          output: output,
          profile: _alternateRichProfile,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );

      final prompt = theme.textInput('Name').prompt();
      await pumpEventQueue();
      input.add('ab\x1bOP');
      await pumpEventQueue();
      expect(output.toString(), contains('\x1b[?1049h'));

      await theme.text('deferred work').present();
      expect(output.toString(), isNot(contains('deferred work')));

      input.add('\x1bok\r');
      final result = await prompt;
      expect((result as Accepted<String>).value, 'abok');

      final transcript = output.toString();
      final enterAlternate = transcript.indexOf('\x1b[?1049h');
      final help = transcript.indexOf('Help:');
      final exitAlternate = transcript.indexOf('\x1b[?1049l');
      final deferred = transcript.indexOf('deferred work');
      expect(enterAlternate, isNonNegative);
      expect(help, greaterThan(enterAlternate));
      expect(exitAlternate, greaterThan(help));
      expect(deferred, greaterThan(exitAlternate));
      expect(transcript, isNot(contains('Help dismissed.')));
      await input.close();
    });

    for (final interruption in [false, true]) {
      test(
        'rich alternate-screen ${interruption ? 'interruption' : 'EOF'} aborts help, restores feedback, and balances leases',
        () async {
          final input = StreamController<String>();
          final output = StringBuffer();
          final adapter = _LifecycleAdapter(
            input: input.stream,
            output: output,
            profile: _alternateRichProfile,
          );
          final theme = PlainTheme(
            io: IoRecipe.custom(createAdapter: () => adapter),
            interaction: const InteractionPreferences(mode: PromptMode.rich),
          );

          final prompt = theme.textInput('Name').prompt();
          await pumpEventQueue();
          input.add('ab\x1bOP');
          await pumpEventQueue();
          expect(output.toString(), contains('\x1b[?1049h'));

          await theme.text('deferred work').present();
          expect(output.toString(), isNot(contains('deferred work')));

          if (interruption) {
            input.add('\x03');
          } else {
            await input.close();
          }
          final result = await prompt;
          expect(
            result,
            interruption
                ? isA<Interrupted<String>>()
                : isA<InputEnded<String>>(),
          );
          await _waitUntil(() => adapter.restored == adapter.acquired);

          final transcript = output.toString();
          final enterAlternate = transcript.indexOf('\x1b[?1049h');
          final help = transcript.indexOf('Help:');
          final exitAlternate = transcript.indexOf('\x1b[?1049l');
          final deferred = transcript.indexOf('deferred work');
          expect(enterAlternate, isNonNegative);
          expect(help, greaterThan(enterAlternate));
          expect(exitAlternate, greaterThan(help));
          expect(deferred, greaterThan(exitAlternate));
          expect(transcript, isNot(contains('Help dismissed.')));
          if (interruption) await input.close();
        },
      );
    }

    for (final interruption in [false, true]) {
      test(
        'linear ${interruption ? 'interruption' : 'EOF'} aborts help, restores feedback, and balances leases',
        () async {
          final input = StreamController<String>();
          final output = StringBuffer();
          final adapter = _LifecycleAdapter(
            input: input.stream,
            output: output,
          );
          final theme = PlainTheme(
            io: IoRecipe.custom(createAdapter: () => adapter),
            interaction: const InteractionPreferences(mode: PromptMode.linear),
          );

          final prompt = theme.textInput('Name').prompt();
          await pumpEventQueue();
          input.add('ab\x1bOP');
          await pumpEventQueue();
          expect(output.toString(), contains('Help:'));

          await theme.text('deferred work').present();
          expect(output.toString(), isNot(contains('deferred work')));

          if (interruption) {
            input.add('\x03');
          } else {
            await input.close();
          }
          final result = await prompt;
          expect(
            result,
            interruption
                ? isA<Interrupted<String>>()
                : isA<InputEnded<String>>(),
          );
          await _waitUntil(() => adapter.restored == adapter.acquired);

          final transcript = output.toString();
          final help = transcript.indexOf('Help:');
          final deferred = transcript.indexOf('deferred work');
          expect(help, isNonNegative);
          expect(deferred, greaterThan(help));
          expect(transcript, isNot(contains('Help dismissed.')));
          if (interruption) await input.close();
        },
      );
    }
  });
}

Future<void> _waitUntil(bool Function() predicate) async {
  for (var i = 0; i < 200; i++) {
    if (predicate()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('condition was not met before the test deadline');
}

class _LifecycleAdapter
    implements IoAdapter, IoAdapterOutputProfile, IoAdapterOwnershipIdentity {
  _LifecycleAdapter({
    required this.input,
    StringSink? output,
    OutputProfile profile = const OutputProfile(),
  }) : output = output ?? StringBuffer(),
       outputProfile = profile;

  @override
  final Stream<String> input;

  @override
  final StringSink output;

  @override
  final OutputProfile outputProfile;

  final Object identity = Object();
  var acquired = 0;
  var restored = 0;

  @override
  Object get ownershipIdentity => identity;

  @override
  bool get supportsRich => outputProfile.cursor == CapabilitySupport.supported;

  @override
  Map<String, String?> get environment => const {};

  @override
  TerminalLease acquire() {
    acquired++;
    return TerminalLease(() => restored++);
  }
}

final class _ResizeLifecycleAdapter extends _LifecycleAdapter
    implements IoAdapterResizeObserver {
  _ResizeLifecycleAdapter({
    required super.input,
    super.output,
    super.profile,
    required this.resizeObserver,
  });

  @override
  final TerminalResizeObserver resizeObserver;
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
  _ResizeObserver(this.notifications, this._read);

  @override
  final Stream<void> notifications;

  final ({int columns, int rows})? Function() _read;

  @override
  Duration get fallbackInterval => const Duration(days: 1);

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
