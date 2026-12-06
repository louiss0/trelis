import 'package:test/test.dart';
import 'package:trelis/src/prompt_input_decoding.dart';
import 'package:trelis/src/prompt_surface.dart';

PromptInputEvent decode(
  String key, [
  PromptInputDecoding decoding = PromptInputDecoding.singleLine,
]) => decodePromptInputKey(key, decoding);

void main() {
  group('supplemental internal decoding evidence: single-line editing', () {
    test('decodes vertical navigation keys', () {
      for (final entry in {
        '\x1b[A': PromptSurfaceKey.arrowUp,
        '\x1b[B': PromptSurfaceKey.arrowDown,
      }.entries) {
        final event = decode(entry.key);
        expect(event, isA<PromptKeyEvent>());
        expect((event as PromptKeyEvent).key, entry.value);
      }
    });

    test('decodes paging keys', () {
      for (final entry in {
        '\x1b[5~': PromptSurfaceKey.pageUp,
        '\x1b[6~': PromptSurfaceKey.pageDown,
      }.entries) {
        final event = decode(entry.key);
        expect(event, isA<PromptKeyEvent>());
        expect((event as PromptKeyEvent).key, entry.value);
      }
    });

    test('decodes tab and backtab', () {
      final tab = decode('\t');
      expect((tab as PromptKeyEvent).key, PromptSurfaceKey.tab);
      final backtab = decode('\x1b[Z');
      expect((backtab as PromptKeyEvent).key, PromptSurfaceKey.backtab);
    });

    test('decodes insert and the pre-existing editing keys', () {
      for (final entry in {
        '\x1b[2~': PromptSurfaceKey.insert,
        '\x1b[D': PromptSurfaceKey.arrowLeft,
        '\x1b[C': PromptSurfaceKey.arrowRight,
        '\x1b[H': PromptSurfaceKey.home,
        '\x1b[F': PromptSurfaceKey.end,
        '\x01': PromptSurfaceKey.home,
        '\x05': PromptSurfaceKey.end,
        '\x7f': PromptSurfaceKey.backspace,
        '\x08': PromptSurfaceKey.backspace,
        '\x1b[3~': PromptSurfaceKey.delete,
        '\x1bOP': PromptSurfaceKey.help,
        '\x1b[11~': PromptSurfaceKey.help,
        '\x1bOQ': PromptSurfaceKey.f2,
        '\x1b[12~': PromptSurfaceKey.f2,
        '\x1b': PromptSurfaceKey.escape,
        '\x03': PromptSurfaceKey.interrupt,
        '\r': PromptSurfaceKey.enter,
        '\n': PromptSurfaceKey.enter,
      }.entries) {
        final event = decode(entry.key);
        expect(
          event,
          isA<PromptKeyEvent>(),
          reason: 'expected key event for ${entry.key.codeUnits}',
        );
        expect((event as PromptKeyEvent).key, entry.value);
      }
    });

    test('capture decoding keeps F2 a capturable gesture', () {
      for (final spelling in ['\x1bOQ', '\x1b[12~']) {
        final event = decodePromptInputKey(
          spelling,
          PromptInputDecoding.capture,
        );
        expect(
          event,
          isA<PromptGestureEvent>(),
          reason: 'expected gesture for ${spelling.codeUnits}',
        );
        expect((event as PromptGestureEvent).key, 'F2');
      }
    });

    test('decodes end of input', () {
      expect(decode('\x1a'), isA<PromptInputEndedEvent>());
    });

    test('decodes identified paste and paste rejection', () {
      final paste = decode('\x1b[200~hello\x1b[201~');
      expect(paste, isA<PromptTextEvent>());
      expect((paste as PromptTextEvent).text, 'hello');
      expect(paste.paste, isTrue);

      final rejected = decode('\x1b[999~');
      expect(rejected, isA<PromptRejectedInputEvent>());
    });

    test('decodes printable input as text', () {
      final event = decode('a');
      expect(event, isA<PromptTextEvent>());
      expect((event as PromptTextEvent).paste, isFalse);
    });

    test('ignores control bytes and unknown sequences by default', () {
      expect(decode('\x02'), isA<PromptIgnoredInputEvent>());
      expect(decode('\x12'), isA<PromptIgnoredInputEvent>());
      expect(decode('\x1b[1;5A'), isA<PromptIgnoredInputEvent>());
      expect(decode('\x1b[99~'), isA<PromptIgnoredInputEvent>());
    });

    test('decodes modifier-bearing chords as gestures when enabled', () {
      const decoding = PromptInputDecoding(gestureChords: true);

      final ctrlUp = decode('\x1b[1;5A', decoding);
      expect(ctrlUp, isA<PromptGestureEvent>());
      final gesture = ctrlUp as PromptGestureEvent;
      expect(gesture.key, 'ArrowUp');
      expect(gesture.modifiers, {PromptKeyModifier.control});
      expect(gesture.provenance, PromptGestureProvenance.ambiguous);

      final shiftLeft = decode('\x1b[1;2D', decoding);
      expect((shiftLeft as PromptGestureEvent).modifiers, {
        PromptKeyModifier.shift,
      });

      final ctrlAltDelete = decode('\x1b[3;5~', decoding);
      final chord = ctrlAltDelete as PromptGestureEvent;
      expect(chord.key, 'Delete');
      expect(chord.modifiers, {PromptKeyModifier.control});

      final ctrlA = decode('\x01', decoding);
      // \x01 stays the editing-home key in the default editing profile;
      // without editing control keys it is a control chord.
      expect(ctrlA, isA<PromptKeyEvent>());
      const noEditing = PromptInputDecoding(
        gestureChords: true,
        editingControlKeys: false,
      );
      final gestureA = decode('\x01', noEditing) as PromptGestureEvent;
      expect(gestureA.key, 'A');
      expect(gestureA.modifiers, {PromptKeyModifier.control});
      expect(gestureA.provenance, PromptGestureProvenance.ambiguous);

      final ctrlR = decode('\x12', noEditing) as PromptGestureEvent;
      expect(ctrlR.key, 'R');
      expect(ctrlR.modifiers, {PromptKeyModifier.control});
    });

    test('decodes the native observed capture record', () {
      // Windows capture record: vk 0x41 'A', character 'a', control state.
      final event = decode('\x1b[901;65;97;8~');
      expect(event, isA<PromptGestureEvent>());
      final gesture = event as PromptGestureEvent;
      expect(gesture.key, 'A');
      expect(gesture.modifiers, contains(PromptKeyModifier.control));
      expect(gesture.provenance, PromptGestureProvenance.observed);
    });

    test('decodes shift+tab as backtab rather than a chord', () {
      expect(
        (decode('\x1b[Z') as PromptKeyEvent).key,
        PromptSurfaceKey.backtab,
      );
    });
  });

  group('supplemental internal decoding evidence: multiline', () {
    test('decodes the finish chord and newline entry', () {
      final finish = decode('\n', PromptInputDecoding.multiline);
      expect((finish as PromptKeyEvent).key, PromptSurfaceKey.finish);

      final newline = decode('\r', PromptInputDecoding.multiline);
      expect(newline, isA<PromptTextEvent>());
      expect((newline as PromptTextEvent).text, '\n');
    });
  });

  group('supplemental internal decoding evidence: capture', () {
    test('decodes printable keys as ambiguous gestures', () {
      final event = decode('a', PromptInputDecoding.capture);
      expect(event, isA<PromptGestureEvent>());
      final gesture = event as PromptGestureEvent;
      expect(gesture.key, 'a');
      expect(gesture.modifiers, isEmpty);
      expect(gesture.provenance, PromptGestureProvenance.ambiguous);
    });

    test('decodes special keys as named gestures', () {
      for (final entry in {
        '\x1b[A': 'ArrowUp',
        '\x1b[B': 'ArrowDown',
        '\x1b[C': 'ArrowRight',
        '\x1b[D': 'ArrowLeft',
        '\x1b[H': 'Home',
        '\x1b[F': 'End',
        '\x1b[2~': 'Insert',
        '\x1b[3~': 'Delete',
        '\x1b[5~': 'PageUp',
        '\x1b[6~': 'PageDown',
        ' ': 'Space',
      }.entries) {
        final event = decode(entry.key, PromptInputDecoding.capture);
        expect(
          event,
          isA<PromptGestureEvent>(),
          reason: 'expected gesture for ${entry.key.codeUnits}',
        );
        expect((event as PromptGestureEvent).key, entry.value);
        expect(event.provenance, PromptGestureProvenance.ambiguous);
      }
    });

    test('decodes tab gestures with shift provenance for backtab', () {
      final tab =
          decode('\t', PromptInputDecoding.capture) as PromptGestureEvent;
      expect(tab.key, 'Tab');
      expect(tab.modifiers, isEmpty);

      final backtab =
          decode('\x1b[Z', PromptInputDecoding.capture) as PromptGestureEvent;
      expect(backtab.key, 'Tab');
      expect(backtab.modifiers, {PromptKeyModifier.shift});
    });

    test('keeps workflow keys semantic rather than capturing them', () {
      expect(
        (decode('\r', PromptInputDecoding.capture) as PromptKeyEvent).key,
        PromptSurfaceKey.enter,
      );
      expect(
        (decode('\x1b', PromptInputDecoding.capture) as PromptKeyEvent).key,
        PromptSurfaceKey.escape,
      );
      expect(
        (decode('\x03', PromptInputDecoding.capture) as PromptKeyEvent).key,
        PromptSurfaceKey.interrupt,
      );
      expect(
        decode('\x1a', PromptInputDecoding.capture),
        isA<PromptInputEndedEvent>(),
      );
    });

    test('decodes control bytes as control-letter gestures', () {
      final event = decode('\x12', PromptInputDecoding.capture);
      final gesture = event as PromptGestureEvent;
      expect(gesture.key, 'R');
      expect(gesture.modifiers, {PromptKeyModifier.control});
      expect(gesture.provenance, PromptGestureProvenance.ambiguous);
    });

    test('decodes the native capture record as observed', () {
      final event = decode('\x1b[901;38;0;8~', PromptInputDecoding.capture);
      final gesture = event as PromptGestureEvent;
      expect(gesture.key, 'ArrowUp');
      expect(gesture.modifiers, contains(PromptKeyModifier.control));
      expect(gesture.provenance, PromptGestureProvenance.observed);
    });
  });

  group('supplemental internal decoding evidence: gesture events', () {
    test('carry no terminal byte sequences', () {
      final event = decode(
        '\x1b[1;5A',
        const PromptInputDecoding(gestureChords: true),
      );
      final gesture = event as PromptGestureEvent;
      expect(gesture.key, isNot(contains('\x1b')));
    });
  });
}
