import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_text_components.dart'
    show projectionMultilineSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection Multiline resize evidence', () {
    setUp(() => projectionMultilineSliceEnabled = true);
    tearDown(() => projectionMultilineSliceEnabled = true);

    test(
      'public themed rich multiline repaints at observed resize geometry',
      () async {
        final keys = StreamController<String>();
        final resized = StreamController<void>();
        final output = StringBuffer();
        final observer = _ResizeObserver(
          resized.stream,
          () => (columns: 20, rows: 6),
        );
        final theme = PlainTheme(
          io: IoRecipe.scripted(
            input: keys.stream,
            output: output,
            profile: OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 60, rows: 12),
            ),
            resizeObserver: observer,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );

        final result = theme
            .multiline('Notes', initialValue: 'abcdefghijklmnopqrstuvwxyz')
            .prompt();
        await pumpEventQueue();
        final beforeResize = output.toString().length;
        resized.add(null);
        await pumpEventQueue();

        // At twenty columns the live row cannot hold the whole line: the
        // repaint after the resize truncates with a truthful overflow marker.
        final repainted = output.toString().substring(beforeResize);
        expect(repainted, contains('Line 1: <'));

        keys.add('\n');
        expect(
          (await result as Accepted<String>).value,
          'abcdefghijklmnopqrstuvwxyz',
        );
        await keys.close();
        await resized.close();
      },
    );

    test('resize repaint bytes match the legacy implementation', () async {
      Future<String> outputFor(bool projection) async {
        projectionMultilineSliceEnabled = projection;
        final keys = StreamController<String>();
        final resized = StreamController<void>();
        final output = StringBuffer();
        var columns = 60;
        final observer = _ResizeObserver(
          resized.stream,
          () => (columns: columns, rows: 12),
        );
        final theme = PlainTheme(
          io: IoRecipe.scripted(
            input: keys.stream,
            output: output,
            profile: OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 60, rows: 12),
            ),
            resizeObserver: observer,
          ),
          interaction: const InteractionPreferences(mode: PromptMode.rich),
        );
        final result = theme
            .multiline('Notes', initialValue: 'abcdefghijklmnopqrstuvwxyz')
            .prompt();
        await pumpEventQueue();
        columns = 20;
        resized.add(null);
        await pumpEventQueue();
        keys.add('\n');
        await result;
        await keys.close();
        await resized.close();
        return output.toString();
      }

      expect(await outputFor(true), await outputFor(false));
    });

    test(
      'narrow-terminal initial geometry scrolls the focused line identically',
      () async {
        final narrowProfile = OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 20, rows: 6),
        );
        Future<String> outputFor(bool projection) async {
          projectionMultilineSliceEnabled = projection;
          final output = StringBuffer();
          final theme = PlainTheme(
            io: IoRecipe.scripted(
              input: Stream.value('abcdefghijklmnopqrstuvwxyz\n'),
              output: output,
              profile: narrowProfile,
              supportsRich: true,
            ),
            interaction: const InteractionPreferences(mode: PromptMode.rich),
          );
          final result = await theme.multiline('Notes').prompt();
          expect(result, isA<Accepted<String>>());
          return output.toString();
        }

        expect(await outputFor(true), await outputFor(false));
      },
    );

    test('resize observation stops when the prompt finishes', () async {
      final keys = StreamController<String>();
      late final _ResizeObserver observer;
      final resized = StreamController<void>(
        onCancel: () => observer.cancelled = true,
      );
      observer = _ResizeObserver(resized.stream, () => (columns: 20, rows: 6));
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: keys.stream,
          output: StringBuffer(),
          profile: OutputProfile(
            cursor: CapabilitySupport.supported,
            geometry: OutputGeometry.fixed(columns: 60, rows: 12),
          ),
          resizeObserver: observer,
        ),
        interaction: const InteractionPreferences(mode: PromptMode.rich),
      );
      final result = theme.multiline('Notes').prompt();
      await pumpEventQueue();
      keys.add('\n');
      await result;
      await pumpEventQueue();

      expect(observer.cancelled, isTrue);
      await keys.close();
      await resized.close();
    });
  });
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._read);

  var cancelled = false;

  @override
  final Stream<void> notifications;

  @override
  final Duration fallbackInterval = const Duration(days: 1);

  final ({int columns, int rows})? Function() _read;

  @override
  ({int columns, int rows})? readDimensions() => _read();
}
