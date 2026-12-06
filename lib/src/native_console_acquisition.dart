part of 'terminal_io.dart';

class _Console {
  final _dll = DynamicLibrary.open('kernel32.dll');
  late final int Function(int) getHandle = _dll
      .lookupFunction<IntPtr Function(Int32), int Function(int)>(
        'GetStdHandle',
      );
  late final int Function(int, Pointer<Uint32>) getMode = _dll
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)
      >('GetConsoleMode');
  late final int Function(int, Pointer<Uint32>) numberOfEvents = _dll
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)
      >('GetNumberOfConsoleInputEvents');
  late final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>) readInput =
      _dll.lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>),
        int Function(int, Pointer<Uint8>, int, Pointer<Uint32>)
      >('ReadConsoleInputW');
  late final int Function(int, int) setMode = _dll
      .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
        'SetConsoleMode',
      );
}

// Read from the already-authorized console handle without subscribing to stdin:
// cancelling Dart's stdin subscription closes the process handle on Windows.
final class NativeConsoleCaptureControl {
  bool armed = false;
}

Stream<String> _consoleInput(
  _Console console,
  int handle,
  NativeConsoleCaptureControl? Function() capture,
) {
  late StreamController<String> controller;
  Timer? timer;
  StreamSubscription<ProcessSignal>? signals;
  int? highSurrogate;
  final held = <int>{};
  final count = calloc<Uint32>();
  final read = calloc<Uint32>();
  final records = calloc<Uint8>(20 * 64);
  void poll(Timer _) {
    if (console.numberOfEvents(handle, count) == 0) {
      controller.addError(StateError('Cannot inspect console input.'));
      return;
    }
    final available = count.value.clamp(0, 1);
    if (available == 0) return;
    if (console.readInput(handle, records, available, read) == 0) {
      controller.addError(StateError('Cannot read console input.'));
      return;
    }
    final bytes = ByteData.sublistView(records.asTypedList(20 * read.value));
    final activeCapture = capture();
    for (var i = 0; i < read.value; i++) {
      final base = i * 20;
      if (bytes.getUint16(base, Endian.little) != 1) continue;
      final vk = bytes.getUint16(base + 10, Endian.little);
      if (bytes.getInt32(base + 4, Endian.little) == 0) {
        held.remove(vk);
        continue;
      }
      final firstDown = held.add(vk);
      final code = bytes.getUint16(base + 14, Endian.little);
      final state =
          bytes.getUint32(base + 16, Endian.little) |
          (held.contains(0x5b) || held.contains(0x5c) ? 0x1000000 : 0);
      if (activeCapture != null && !firstDown) continue;
      if (activeCapture != null &&
          ((vk == 0x43 && (state & 0x0c) != 0) || code == 3)) {
        controller.add('\x03');
        continue;
      }
      if (activeCapture?.armed == true) {
        if (vk == 0x10 ||
            vk == 0x11 ||
            vk == 0x12 ||
            vk == 0x5b ||
            vk == 0x5c) {
          continue;
        }
        activeCapture!.armed = false;
        if (vk == 0x1b) {
          controller.add('\x1b');
        } else {
          controller.add('\x1b[901;$vk;$code;$state~');
        }
        continue;
      }
      if (code >= 0xd800 && code <= 0xdbff) {
        highSurrogate = code;
        continue;
      }
      if (highSurrogate != null && code >= 0xdc00 && code <= 0xdfff) {
        controller.add(String.fromCharCodes([highSurrogate!, code]));
        highSurrogate = null;
        continue;
      }
      if (highSurrogate != null) {
        controller.add('\ufffd');
        highSurrogate = null;
      }
      final key = code != 0
          ? String.fromCharCode(code)
          : switch (vk) {
              0x25 => '\x1b[D',
              0x26 => '\x1b[A',
              0x27 => '\x1b[C',
              0x28 => '\x1b[B',
              0x24 => '\x1b[H',
              0x23 => '\x1b[F',
              0x2e => '\x1b[3~',
              0x70 => '\x1bOP',
              0x71 => '\x1bOQ',
              _ => '',
            };
      if (key.isNotEmpty) controller.add(key);
    }
  }

  controller = StreamController<String>(
    onListen: () {
      signals = ProcessSignal.sigint.watch().listen(
        (_) => controller.add('\x03'),
      );
      timer = Timer.periodic(const Duration(milliseconds: 5), poll);
    },
    onCancel: () async {
      timer?.cancel();
      await signals?.cancel();
      calloc.free(count);
      calloc.free(read);
      calloc.free(records);
    },
  );
  return controller.stream;
}

/// The libc bindings one POSIX invocation needs, resolved before acquisition.
///
/// Every symbol is looked up eagerly at construction: `cfmakeraw` is a BSD/GNU
/// extension rather than standard POSIX, and resolving `poll`/`read` after
/// termios raw mode is already set would fail a prompt mid-acquisition. A
/// platform missing any symbol resolves to null through [tryResolve], which
/// the caller maps to an acquisition refusal rather than an exception.
final class _PosixC {
  _PosixC._(DynamicLibrary libc)
    : tcgetattr = libc
          .lookupFunction<
            Int32 Function(Int32, Pointer<Void>),
            int Function(int, Pointer<Void>)
          >('tcgetattr'),
      tcsetattr = libc
          .lookupFunction<
            Int32 Function(Int32, Int32, Pointer<Void>),
            int Function(int, int, Pointer<Void>)
          >('tcsetattr'),
      cfmakeraw = libc
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('cfmakeraw'),
      poll = libc
          .lookupFunction<
            Int32 Function(Pointer<Void>, UintPtr, Int32),
            int Function(Pointer<Void>, int, int)
          >('poll'),
      read = libc
          .lookupFunction<
            IntPtr Function(Int32, Pointer<Uint8>, UintPtr),
            int Function(int, Pointer<Uint8>, int)
          >('read');

  /// The process's libc bindings, or null when a needed symbol is absent.
  static _PosixC? tryResolve() {
    try {
      return _PosixC._(DynamicLibrary.process());
    } catch (_) {
      return null;
    }
  }

  final int Function(int, Pointer<Void>) tcgetattr;
  final int Function(int, int, Pointer<Void>) tcsetattr;
  final void Function(Pointer<Void>) cfmakeraw;
  final int Function(Pointer<Void>, int, int) poll;
  final int Function(int, Pointer<Uint8>, int) read;
}

// Use the authorized terminal descriptor directly so cancelling one session
// does not close Dart's process-wide stdin stream before the next session.
Stream<String> _posixInput(_PosixC posix) {
  final poll = posix.poll;
  final read = posix.read;
  final descriptor = calloc<Uint8>(8);
  final data = ByteData.sublistView(descriptor.asTypedList(8));
  data.setInt32(0, 0, Endian.host);
  data.setInt16(4, 1, Endian.host); // POLLIN
  final buffer = calloc<Uint8>(4096);
  Timer? timer;
  StreamSubscription<ProcessSignal>? signals;
  late StreamController<List<int>> controller;
  controller = StreamController<List<int>>(
    onListen: () {
      try {
        signals = ProcessSignal.sigint.watch().listen((_) {
          if (!controller.isClosed) controller.add([3]);
        });
      } catch (_) {
        // A platform that cannot watch SIGINT still receives byte 3 typed at
        // the terminal; only an externally sent signal goes undelivered.
      }
      timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
        final ready = poll(descriptor.cast(), 1, 0);
        if (ready < 0) {
          controller.addError(StateError('Cannot poll terminal input.'));
          timer?.cancel();
        } else if (ready > 0) {
          final count = read(0, buffer, 4096);
          if (count < 0) {
            controller.addError(StateError('Cannot read terminal input.'));
            timer?.cancel();
          } else if (count == 0) {
            timer?.cancel();
            controller.close();
          } else {
            // Ctrl+D in raw mode is the conventional terminal EOF gesture.
            controller.add([
              for (final byte in buffer.asTypedList(count))
                byte == 4 ? 26 : byte,
            ]);
          }
        }
      });
    },
    onCancel: () async {
      timer?.cancel();
      await signals?.cancel();
      calloc.free(descriptor);
      calloc.free(buffer);
    },
  );
  return controller.stream.transform(utf8.decoder);
}

/// One environment-owned acquisition of the native console input transport.
///
/// This type is internal implementation detail. It is deliberately not part
/// of the public barrel: applications compose only the narrow native recipe,
/// while the theme-owned environment supplies input, capability, geometry and
/// restoration facts for one invocation scope.
final class NativeConsoleInputLease {
  NativeConsoleInputLease._({
    required this.supportsRich,
    required this.outputProfile,
    required this.resizeObserver,
    required this.hardColorDisabled,
    required this.richInteraction,
    required this.lease,
    required this.attachCapture,
  });

  /// Whether the selected output is currently rich-capable.
  final bool supportsRich;

  /// Native output facts observed at acquisition time.
  final OutputProfile outputProfile;

  /// Live resize facts for the selected output.
  final TerminalResizeObserver resizeObserver;

  /// Whether colour is hard-disabled independent of the declared profile.
  final bool hardColorDisabled;

  /// Whether this acquisition selected rich rather than linear interaction.
  final bool richInteraction;

  /// The balanced restoration lease for terminal mode and paste control.
  final TerminalLease lease;

  /// Attaches or replaces the prompt-scoped native gesture capture control.
  ///
  /// Capture changes which console records must remain observable, but it does
  /// not transfer terminal ownership away from the environment lease.
  final void Function(NativeConsoleCaptureControl? capture) attachCapture;
}

/// The result of attempting native console acquisition.
final class NativeConsoleInputAcquisition {
  NativeConsoleInputAcquisition._acquired(this.acquired)
    : unavailableReason = null;

  NativeConsoleInputAcquisition._unavailable(this.unavailableReason)
    : acquired = null;

  final NativeConsoleInputLease? acquired;
  final String? unavailableReason;
}

/// An environment acquisition refusal that corresponds to a prompt
/// unavailable outcome rather than an unexpected programmatic failure.
final class NativeConsoleInputUnavailableException implements Exception {
  const NativeConsoleInputUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'Native console input unavailable: $reason';
}

/// Relays per-acquisition native input into one stable environment stream.
///
/// A native console cannot expose meaningful input before acquisition, but a
/// theme-owned environment still owns one input identity across sequential
/// acquisition scopes. The relay lets session reader ownership buffer input
/// across those scopes without components subscribing to stdin themselves.
final class NativeConsoleInputRelay {
  final _pending = <({String? data, Object? error, StackTrace? stackTrace})>[];
  StreamSubscription<String>? _subscription;
  MultiStreamController<String>? _listener;

  /// One stable, re-listenable input identity for sequential session readers.
  ///
  /// Events are buffered while acquisition has started before the session
  /// reader subscribes. Only one reader may participate at a time; overlapping
  /// readers are an ownership defect rather than independent input consumers.
  late final Stream<String> stream = Stream.multi((controller) {
    if (_listener != null) {
      throw StateError('Native console input already has an active reader.');
    }
    _listener = controller;
    for (final event in _pending) {
      final data = event.data;
      if (data != null) {
        controller.add(data);
      } else {
        controller.addError(event.error!, event.stackTrace);
      }
    }
    _pending.clear();
    controller.onCancel = () {
      if (identical(_listener, controller)) _listener = null;
    };
  });

  void _add(String data) {
    final listener = _listener;
    if (listener == null) {
      _pending.add((data: data, error: null, stackTrace: null));
    } else {
      listener.add(data);
    }
  }

  void _addError(Object error, StackTrace stackTrace) {
    final listener = _listener;
    if (listener == null) {
      _pending.add((data: null, error: error, stackTrace: stackTrace));
    } else {
      listener.addError(error, stackTrace);
    }
  }

  void attach(Stream<String> input) {
    detach();
    _subscription = input.listen(
      _add,
      onError: _addError,
      // End-of-transport is represented by the decoded input events for the
      // console EOF gesture. The relay itself stays open because a later
      // acquisition scope may continue the same environment.
      onDone: () {},
    );
  }

  void detach() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }
}

/// Acquires the process console for one environment-owned input scope.
///
/// The implementation lives at the I/O environment boundary rather than in a
/// component family. [explicitRich] and [automatic] carry only interaction
/// selection facts already resolved by the session; component behavior cannot
/// mutate acquisition. Restoration is synchronous and balanced through the
/// returned [TerminalLease].
NativeConsoleInputAcquisition acquireNativeConsoleInput({
  required Stdout output,
  required bool explicitRich,
  required bool automatic,
  bool enableLinearPasteControl = false,
  required NativeConsoleInputRelay inputRelay,
}) {
  if (!stdin.hasTerminal) {
    return NativeConsoleInputAcquisition._unavailable(
      'Interactive console input is unavailable; supply an explicit input source.',
    );
  }
  if (!Platform.isWindows) {
    return _acquirePosixConsoleInput(
      output: output,
      explicitRich: explicitRich,
      automatic: automatic,
      enableLinearPasteControl: enableLinearPasteControl,
      inputRelay: inputRelay,
    );
  }
  return _acquireWindowsConsoleInput(
    output: output,
    explicitRich: explicitRich,
    automatic: automatic,
    inputRelay: inputRelay,
  );
}

NativeConsoleInputAcquisition _acquirePosixConsoleInput({
  required Stdout output,
  required bool explicitRich,
  required bool automatic,
  required bool enableLinearPasteControl,
  required NativeConsoleInputRelay inputRelay,
}) {
  final capable = output.hasTerminal && Platform.environment['TERM'] != 'dumb';
  final rich = explicitRich || (automatic && capable);
  if (rich && !capable) {
    return NativeConsoleInputAcquisition._unavailable(
      'Rich interaction unavailable on the selected output; use linear or automatic mode.',
    );
  }
  final posix = _PosixC.tryResolve();
  if (posix == null) {
    return NativeConsoleInputAcquisition._unavailable(
      'Terminal capability unavailable.',
    );
  }

  // termios is platform-specific; reserve more than its size on both supported
  // POSIX platforms and let libc interpret the opaque storage.
  final original = calloc<Uint64>(64);
  final raw = calloc<Uint64>(64);
  var acquired = false;
  var pasteEnabled = false;
  var leaseCreated = false;

  void freeMemory() {
    calloc.free(original);
    calloc.free(raw);
  }

  void restore() {
    try {
      if (pasteEnabled) {
        pasteEnabled = false;
        output.write('\x1b[?2004l\n');
      }
    } finally {
      if (acquired) {
        acquired = false;
        if (posix.tcsetattr(0, 0, original.cast()) != 0) {
          throw StateError('Cannot restore terminal input.');
        }
      }
    }
  }

  try {
    if (posix.tcgetattr(0, original.cast()) != 0 ||
        posix.tcgetattr(0, raw.cast()) != 0) {
      return NativeConsoleInputAcquisition._unavailable(
        'Terminal capability unavailable.',
      );
    }
    posix.cfmakeraw(raw.cast());
    if (posix.tcsetattr(0, 0, raw.cast()) != 0) {
      return NativeConsoleInputAcquisition._unavailable(
        'Cannot acquire terminal input.',
      );
    }
    acquired = true;
    // Bracketed paste is an input-safety protocol, not an in-place redraw.
    // Request it for screen-reader linear input when the terminal can support it.
    if (rich || (enableLinearPasteControl && capable)) {
      output.write('\x1b[?2004h');
      pasteEnabled = true;
    }
    final profile = IoEnvironment._observedNativeProfile(
      output,
      Platform.environment,
      supportsRich: capable,
    );
    final input = _posixInput(posix);
    inputRelay.attach(input);
    final lease = TerminalLease(() {
      try {
        inputRelay.detach();
        restore();
      } finally {
        freeMemory();
      }
    });
    leaseCreated = true;
    return NativeConsoleInputAcquisition._acquired(
      NativeConsoleInputLease._(
        supportsRich: capable,
        outputProfile: profile,
        resizeObserver: nativeConsoleResizeObserver(output),
        hardColorDisabled:
            !output.hasTerminal ||
            Platform.environment['NO_COLOR']?.isNotEmpty == true,
        richInteraction: rich,
        lease: lease,
        // POSIX console input is byte-oriented; capture provenance does not
        // require a mode change or a different record source.
        attachCapture: (_) {},
      ),
    );
  } finally {
    if (!leaseCreated) {
      try {
        restore();
      } finally {
        freeMemory();
      }
    }
  }
}

NativeConsoleInputAcquisition _acquireWindowsConsoleInput({
  required Stdout output,
  required bool explicitRich,
  required bool automatic,
  required NativeConsoleInputRelay inputRelay,
}) {
  var capable = output.hasTerminal && Platform.environment['TERM'] != 'dumb';
  var rich = explicitRich || (automatic && capable);
  if (rich && !capable) {
    return NativeConsoleInputAcquisition._unavailable(
      'Rich interaction unavailable on the selected output; use linear or automatic mode.',
    );
  }
  final console = _Console();
  final input = console.getHandle(-10);
  final outputHandle = console.getHandle(identical(output, stdout) ? -11 : -12);
  final inputMode = calloc<Uint32>();
  final outputMode = calloc<Uint32>();
  var inputAcquired = false;
  var outputAcquired = false;
  var leaseCreated = false;
  NativeConsoleCaptureControl? activeCapture;

  void attachCapture(NativeConsoleCaptureControl? control) {
    activeCapture = control;
    if (!inputAcquired || !outputAcquired) return;
    final baseMode = inputMode.value & ~0x207;
    final selectedMode = control == null ? baseMode | 0x200 : baseMode;
    if (console.setMode(input, selectedMode) == 0 && control != null) {
      // Arming capture without the required records would silently lose the
      // gesture, so attachment is fatal. Detachment is only a best-effort
      // return to paste decoding; the balanced lease restores the original
      // console mode immediately afterwards and must not mask the prompt.
      throw StateError('Cannot change console input capture mode.');
    }
  }

  void freeMemory() {
    calloc.free(inputMode);
    calloc.free(outputMode);
  }

  void restore() {
    try {
      if (outputAcquired) {
        outputAcquired = false;
        try {
          output.write('\x1b[?2004l\n');
        } finally {
          if (console.setMode(outputHandle, outputMode.value) == 0) {
            throw StateError('Cannot restore console output.');
          }
        }
      }
    } finally {
      if (inputAcquired) {
        inputAcquired = false;
        if (console.setMode(input, inputMode.value) == 0) {
          throw StateError('Cannot restore console input.');
        }
      }
    }
  }

  NativeConsoleInputAcquisition unavailable(String reason) {
    try {
      restore();
    } finally {
      freeMemory();
      // Memory has intentionally been released here, so the outer finally
      // must not release it again.
      leaseCreated = true;
    }
    return NativeConsoleInputAcquisition._unavailable(reason);
  }

  try {
    if (console.getMode(input, inputMode) == 0) {
      return unavailable('Console capability unavailable.');
    }
    if (console.setMode(input, inputMode.value & ~0x207) == 0) {
      return unavailable('Cannot acquire console input.');
    }
    inputAcquired = true;
    if (capable) {
      if (console.getMode(outputHandle, outputMode) == 0 ||
          console.setMode(outputHandle, outputMode.value | 4) == 0) {
        if (explicitRich) {
          return unavailable('Cannot enable terminal cursor addressing.');
        }
        capable = false;
        rich = false;
      } else {
        outputAcquired = true;
        // ConPTY strips bracketed-paste markers unless VT input is enabled.
        // Gesture capture is attached after acquisition and clears this bit
        // while it needs native virtual-key and modifier records instead.
        // If unsupported, retain native input and the unframed-paste grammar.
        console.setMode(input, (inputMode.value & ~0x207) | 0x200);
        output.write('\x1b[?2004h');
      }
    }
    final profile = IoEnvironment._observedNativeProfile(
      output,
      Platform.environment,
      supportsRich: capable,
    );
    final inputStream = _consoleInput(console, input, () => activeCapture);
    inputRelay.attach(inputStream);
    final lease = TerminalLease(() {
      try {
        inputRelay.detach();
        restore();
      } finally {
        freeMemory();
      }
    });
    leaseCreated = true;
    return NativeConsoleInputAcquisition._acquired(
      NativeConsoleInputLease._(
        supportsRich: capable,
        outputProfile: profile,
        resizeObserver: nativeConsoleResizeObserver(output),
        hardColorDisabled:
            !output.hasTerminal ||
            Platform.environment['NO_COLOR']?.isNotEmpty == true,
        richInteraction: rich,
        lease: lease,
        attachCapture: attachCapture,
      ),
    );
  } finally {
    if (!leaseCreated) {
      try {
        restore();
      } finally {
        freeMemory();
      }
    }
  }
}
