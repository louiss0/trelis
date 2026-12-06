/// Internal input decoding shared by projection family adapters.
///
/// This library is the one place that knows how terminal input byte sequences
/// map to decoded prompt input events. It deliberately imports nothing but
/// the prompt-surface vocabulary: it performs no I/O, owns no terminal state,
/// and is not exported from the public package barrel.
///
/// Key-capture design resolution: capture components receive decoded logical
/// gesture events with provenance — [PromptGestureEvent] carries a logical
/// key name, a modifier set, and whether the transport positively observed
/// the modifiers — rather than terminal-specific escape sequences. Ordinary
/// components receive only semantically meaningful keys ([PromptSurfaceKey]),
/// text, paste and lifecycle events; modifier-bearing chords reach them only
/// when the family decoding profile opts in via [PromptInputDecoding.gestureChords].
library;

import 'prompt_surface.dart';

/// How one family adapter wants raw key input decoded.
///
/// The profile exists because control bytes and line endings have
/// family-specific meaning: a line feed is submission in single-line editing
/// but the finish chord in multiline entry, and Ctrl+A is a readline-style
/// home key in text editing but a selection chord in choice components.
final class PromptInputDecoding {
  const PromptInputDecoding({
    this.multilineFinish = false,
    this.captureGestures = false,
    this.gestureChords = false,
    this.editingControlKeys = true,
    this.preserveBackspaceDelete = false,
  });

  /// Single-line editing: carriage return and line feed submit.
  static const singleLine = PromptInputDecoding();

  /// Multiline entry: line feed is the finish chord (Ctrl+J on POSIX byte
  /// streams, Ctrl+Enter on the Windows console path) and carriage return
  /// inserts a newline into the draft.
  static const multiline = PromptInputDecoding(multilineFinish: true);

  /// Key capture: every decodable key arrives as a [PromptGestureEvent] with
  /// provenance. Workflow keys — enter, escape, interrupt, help and end of
  /// input — remain semantic events so capture behavior can finish, cancel
  /// and open help without parsing bytes either.
  static const capture = PromptInputDecoding(
    captureGestures: true,
    editingControlKeys: false,
  );

  /// Whether line feed decodes to the multiline finish chord and carriage
  /// return decodes to newline text.
  final bool multilineFinish;

  /// Whether decodable keys arrive as capture gestures with provenance.
  final bool captureGestures;

  /// Whether control bytes and modifier-bearing CSI sequences decode to
  /// [PromptGestureEvent] chords in ordinary decoding. When false they are
  /// ignored input, preserving single-line editing semantics exactly.
  final bool gestureChords;

  /// Whether the readline-style control bytes decode as editing keys:
  /// Ctrl+A (`\x01`) as home and Ctrl+E (`\x05`) as end.
  final bool editingControlKeys;

  /// Whether DEL (`\x7f`) keeps its byte identity distinct from Ctrl+H.
  ///
  /// This is a narrow legacy-compatibility decoding profile for masked input:
  /// both remain Backspace editing gestures, but the migrated family can
  /// preserve the pre-migration component's observable treatment of DEL as
  /// printable input after the erase attempt.
  final bool preserveBackspaceDelete;
}

/// Decodes one raw key — as assembled by the terminal input reader — into a
/// prompt input event according to [decoding].
///
/// The input is one logical key string, never a partial sequence: fragmented
/// CSI/SS3 sequences and bracketed paste frames are reassembled by the reader
/// before decoding. The output never exposes raw terminal byte sequences to
/// component behavior.
PromptInputEvent decodePromptInputKey(
  String key, [
  PromptInputDecoding decoding = PromptInputDecoding.singleLine,
]) {
  // Lifecycle events are family-independent.
  if (key == '\x1a') return const PromptInputEndedEvent();
  if (key == '\x03') return const PromptKeyEvent(PromptSurfaceKey.interrupt);

  // Bracketed paste frames arrive reassembled as one key.
  if (key == '\x1b[999~') {
    return const PromptRejectedInputEvent(
      'Paste rejected: exceeds 4096 UTF-16 code units.',
    );
  }
  if (key.startsWith('\x1b[200~')) {
    return PromptTextEvent(key.substring(6, key.length - 6), paste: true);
  }

  // The native capture record positively identifies key and modifiers.
  final observed = _decodeNativeCaptureRecord(key);
  if (observed != null) return observed;
  if (key.startsWith('\x1b[901;')) return const PromptIgnoredInputEvent();

  // Line endings carry family-specific meaning.
  if (key == '\r' || key == '\n') {
    if (decoding.multilineFinish) {
      return key == '\n'
          ? const PromptKeyEvent(PromptSurfaceKey.finish)
          : const PromptTextEvent('\n');
    }
    return const PromptKeyEvent(PromptSurfaceKey.enter);
  }

  // Workflow keys stay semantic even in capture decoding: capture behavior
  // finishes, cancels and opens help through the same vocabulary as every
  // other family.
  if (key == '\x1b') return const PromptKeyEvent(PromptSurfaceKey.escape);
  if (key == '\x1bOP' || key == '\x1b[11~') {
    return const PromptKeyEvent(PromptSurfaceKey.help);
  }

  if (decoding.captureGestures) return _decodeCaptureKey(key);
  return _decodeOrdinaryKey(key, decoding);
}

/// Ordinary decoding: semantic keys, text, and ignored input, with optional
/// gesture chords for families that act on modifier-bearing input.
PromptInputEvent _decodeOrdinaryKey(String key, PromptInputDecoding decoding) {
  final plain = _plainKeys[key];
  if (plain != null) return PromptKeyEvent(plain);
  if (key == '\x1bOQ' || key == '\x1b[12~') {
    return const PromptKeyEvent(PromptSurfaceKey.f2);
  }
  if (key == '\t') return const PromptKeyEvent(PromptSurfaceKey.tab);
  if (key == '\x1b[Z') return const PromptKeyEvent(PromptSurfaceKey.backtab);
  if (key == '\x7f') {
    return PromptKeyEvent(
      decoding.preserveBackspaceDelete
          ? PromptSurfaceKey.backspaceDelete
          : PromptSurfaceKey.backspace,
    );
  }
  if (key == '\x08') return const PromptKeyEvent(PromptSurfaceKey.backspace);
  if (decoding.editingControlKeys) {
    if (key == '\x01') return const PromptKeyEvent(PromptSurfaceKey.home);
    if (key == '\x05') return const PromptKeyEvent(PromptSurfaceKey.end);
  }

  final chord = _decodeModifiedCsi(key) ?? _decodeControlByte(key);
  if (chord != null) {
    return decoding.gestureChords ? chord : const PromptIgnoredInputEvent();
  }

  if (!key.startsWith('\x1b') && key.codeUnitAt(0) >= 32) {
    return PromptTextEvent(key);
  }
  return const PromptIgnoredInputEvent();
}

/// Capture decoding: every decodable key becomes a logical gesture event
/// with honest provenance. Byte-stream input is always ambiguous because it
/// cannot identify all modifiers; only the native capture record is observed.
PromptInputEvent _decodeCaptureKey(String key) {
  final chord = _decodeModifiedCsi(key);
  if (chord != null) return chord;

  final name = _captureNames[key];
  if (name != null) {
    return PromptGestureEvent(name);
  }
  if (key == '\t') return const PromptGestureEvent('Tab');
  if (key == '\x1b[Z') {
    return const PromptGestureEvent(
      'Tab',
      modifiers: {PromptKeyModifier.shift},
    );
  }
  if (key == '\x7f' || key == '\x08') {
    return const PromptGestureEvent('Backspace');
  }

  final controlChord = _decodeControlByte(key);
  if (controlChord != null) return controlChord;

  if (!key.startsWith('\x1b') && key.codeUnitAt(0) >= 32) {
    return PromptGestureEvent(key == ' ' ? 'Space' : key);
  }
  return const PromptIgnoredInputEvent();
}

const _plainKeys = {
  '\x1b[A': PromptSurfaceKey.arrowUp,
  '\x1b[B': PromptSurfaceKey.arrowDown,
  '\x1b[C': PromptSurfaceKey.arrowRight,
  '\x1b[D': PromptSurfaceKey.arrowLeft,
  '\x1b[H': PromptSurfaceKey.home,
  '\x1b[F': PromptSurfaceKey.end,
  '\x1b[2~': PromptSurfaceKey.insert,
  '\x1b[3~': PromptSurfaceKey.delete,
  '\x1b[5~': PromptSurfaceKey.pageUp,
  '\x1b[6~': PromptSurfaceKey.pageDown,
};

const _captureNames = {
  '\x1bOQ': 'F2',
  '\x1b[12~': 'F2',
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
};

const _modifiedCsiNames = {
  'A': 'ArrowUp',
  'B': 'ArrowDown',
  'C': 'ArrowRight',
  'D': 'ArrowLeft',
  'H': 'Home',
  'F': 'End',
};

const _modifiedTildeNames = {
  2: 'Insert',
  3: 'Delete',
  5: 'PageUp',
  6: 'PageDown',
};

/// Decodes modifier parameters of xterm-style CSI sequences such as
/// `\x1b[1;5A` (Ctrl+Up) or `\x1b[3;5~` (Ctrl+Delete). The modifier parameter
/// is one plus a bitmask of shift=1, alt=2, control=4 and meta=8.
///
/// Provenance stays ambiguous even though the parameter encodes modifiers:
/// byte-stream terminals differ in what they encode at all, so the absence of
/// a parameter never proves modifiers were not held.
PromptGestureEvent? _decodeModifiedCsi(String key) {
  final arrow = RegExp(r'^\x1b\[1;(\d+)([A-H])$').firstMatch(key);
  if (arrow != null) {
    final modifiers = _csiModifiers(int.parse(arrow[1]!));
    final name = _modifiedCsiNames[arrow[2]!];
    if (modifiers == null || name == null) return null;
    return PromptGestureEvent(name, modifiers: modifiers);
  }
  final tilde = RegExp(r'^\x1b\[(\d+);(\d+)~$').firstMatch(key);
  if (tilde != null) {
    final modifiers = _csiModifiers(int.parse(tilde[2]!));
    final name = _modifiedTildeNames[int.parse(tilde[1]!)];
    if (modifiers == null || name == null) return null;
    return PromptGestureEvent(name, modifiers: modifiers);
  }
  return null;
}

Set<PromptKeyModifier>? _csiModifiers(int parameter) {
  if (parameter < 2 || parameter > 16) return null;
  final mask = parameter - 1;
  return {
    if (mask & 1 != 0) PromptKeyModifier.shift,
    if (mask & 2 != 0) PromptKeyModifier.alt,
    if (mask & 4 != 0) PromptKeyModifier.control,
    if (mask & 8 != 0) PromptKeyModifier.meta,
  };
}

/// Decodes a control byte as a control-plus-letter chord. Control bytes
/// conflate shift states — Ctrl+A and Ctrl+Shift+A are the same byte — so the
/// gesture is always ambiguous.
PromptGestureEvent? _decodeControlByte(String key) {
  if (key.length != 1) return null;
  final code = key.codeUnitAt(0);
  if (code >= 1 && code <= 26) {
    return PromptGestureEvent(
      String.fromCharCode(code + 64),
      modifiers: const {PromptKeyModifier.control},
    );
  }
  return null;
}

/// Decodes the native console capture record produced by the Windows capture
/// path (`\x1b[901;<vk>;<code>;<state>~`). The record positively identifies
/// the key and every held modifier, so the gesture is observed.
PromptGestureEvent? _decodeNativeCaptureRecord(String key) {
  final match = RegExp(r'^\x1b\[901;(\d+);(\d+);(\d+)~$').firstMatch(key);
  if (match == null) return null;
  final vk = int.parse(match[1]!);
  final code = int.parse(match[2]!);
  final state = int.parse(match[3]!);
  final name = switch (vk) {
    >= 0x41 && <= 0x5a => String.fromCharCode(vk),
    >= 0x30 && <= 0x39 => String.fromCharCode(vk),
    >= 0x70 && <= 0x7b => 'F${vk - 0x6f}',
    0x0d => 'Enter',
    0x09 => 'Tab',
    0x20 => 'Space',
    0x08 => 'Backspace',
    0x2e => 'Delete',
    0x2d => 'Insert',
    0x24 => 'Home',
    0x23 => 'End',
    0x21 => 'PageUp',
    0x22 => 'PageDown',
    0x25 => 'ArrowLeft',
    0x26 => 'ArrowUp',
    0x27 => 'ArrowRight',
    0x28 => 'ArrowDown',
    _ => '',
  };
  if (name.isEmpty || (code >= 0xd800 && code <= 0xdfff)) {
    return null;
  }
  return PromptGestureEvent(
    name,
    modifiers: {
      if ((state & 0x0c) != 0) PromptKeyModifier.control,
      if ((state & 0x03) != 0) PromptKeyModifier.alt,
      if ((state & 0x10) != 0) PromptKeyModifier.shift,
      if ((state & 0x1000000) != 0) PromptKeyModifier.meta,
    },
    provenance: PromptGestureProvenance.observed,
  );
}
