import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native_resize.dart';
import 'output_profile.dart';

part 'native_console_acquisition.dart';

/// A replaceable terminal boundary for prompt input and selected output.
///
/// A caller supplies the input stream, selected output sink, observed rich
/// capability, and declared environment. The owner acquires the adapter only
/// for a scope that needs interactive input, then restores the returned lease
/// exactly once. This is an additive alternative to the legacy native
/// terminal path; it does not make a synthetic adapter a native terminal.
abstract interface class IoAdapter {
  /// The input selected by this adapter.
  ///
  /// The prompt listens lazily, after [acquire] succeeds.
  Stream<String> get input;

  /// The output selected by this adapter.
  StringSink get output;

  /// Whether this adapter currently supports the existing rich interaction.
  ///
  /// Finer output capabilities and geometry are intentionally not inferred at
  /// this seam; they are resolved by the output-profile layer.
  bool get supportsRich;

  /// Environment observations declared by this adapter.
  ///
  /// The map is exposed so adapters can be deterministic without consulting
  /// the host process. A non-empty `NO_COLOR` is applied as a hard colour
  /// restriction before an invocation resolves its profile, so a declared
  /// colour depth cannot re-enable colour. The remaining values are
  /// observations: no profile fact is resolved from them yet.
  Map<String, String?> get environment;

  /// Acquires interactive terminal state for one owned input scope.
  ///
  /// Implementations may throw when acquisition fails. The caller restores
  /// the returned lease after every supported scope exit.
  TerminalLease acquire();
}

/// Compatibility alias for the advanced adapter port.
typedef TerminalIo = IoAdapter;

/// Immutable instructions for creating one theme-owned I/O environment.
///
/// A recipe is composition configuration rather than a live terminal owner.
/// Each theme instance uses it to create its own environment, so stream,
/// acquisition and ownership lifetime stay outside component behavior.
sealed class IoRecipe {
  /// Selects the native console output for a theme.
  factory IoRecipe.native({Stdout? output}) => _NativeIoRecipe(output: output);

  /// Binds scripted or explicitly declared I/O without native acquisition.
  ///
  /// Geometry notifications are optional observer hints used to repaint rich
  /// prompts; the declared output profile remains the initial capability fact.
  factory IoRecipe.scripted({
    required Stream<String> input,
    required StringSink output,
    OutputProfile profile = const OutputProfile(),
    Object? ownershipIdentity,
    Map<String, String?> environment = const <String, String?>{},
    bool? supportsRich,
    TerminalResizeObserver? resizeObserver,
    void Function()? closeInput,
  }) => _ScriptedIoRecipe(
    input: input,
    output: output,
    profile: profile,
    ownershipIdentity: ownershipIdentity,
    environment: environment,
    supportsRich: supportsRich,
    resizeObserver: resizeObserver,
    closeInput: closeInput,
  );

  /// Creates a custom advanced adapter for each theme using this recipe.
  ///
  /// Adapters may also implement [IoAdapterOutputProfile],
  /// [IoAdapterOwnershipIdentity] or [IoAdapterResizeObserver]; those facts
  /// are carried into the theme-owned environment.
  factory IoRecipe.custom({
    required IoAdapter Function() createAdapter,
    void Function()? closeInput,
  }) => _CustomIoRecipe(createAdapter: createAdapter, closeInput: closeInput);
}

final class _NativeIoRecipe implements IoRecipe {
  const _NativeIoRecipe({this.output});

  final Stdout? output;
}

final class _ScriptedIoRecipe implements IoRecipe {
  const _ScriptedIoRecipe({
    required this.input,
    required this.output,
    this.profile = const OutputProfile(),
    this.ownershipIdentity,
    this.environment = const <String, String?>{},
    this.supportsRich,
    this.resizeObserver,
    this.closeInput,
  });

  final Stream<String> input;
  final StringSink output;
  final OutputProfile profile;
  final Object? ownershipIdentity;
  final Map<String, String?> environment;
  final bool? supportsRich;
  final TerminalResizeObserver? resizeObserver;
  final void Function()? closeInput;
}

final class _CustomIoRecipe implements IoRecipe {
  const _CustomIoRecipe({required this.createAdapter, this.closeInput});

  final IoAdapter Function() createAdapter;
  final void Function()? closeInput;
}

/// Instantiates the theme-owned environment described by [recipe].
///
/// This function is exported from this implementation library for theme
/// composition, but it is intentionally omitted from the public package
/// barrel. A concrete [TerminalEnvironment] is accepted during migration as
/// its own recipe; new composition should use declarative [IoRecipe] values.
TerminalEnvironment instantiateIoRecipe(IoRecipe recipe) => switch (recipe) {
  TerminalEnvironment environment => environment,
  _NativeIoRecipe recipe => nativeThemeDefault(
    output: recipe.output,
  ),
  _ScriptedIoRecipe recipe => TerminalEnvironment.scripted(
    input: recipe.input,
    output: recipe.output,
    profile: recipe.profile,
    ownershipIdentity: recipe.ownershipIdentity,
    environment: recipe.environment,
    supportsRich: recipe.supportsRich,
    resizeObserver: recipe.resizeObserver,
    closeInput: recipe.closeInput,
  ),
  _CustomIoRecipe recipe => TerminalEnvironment.custom(
    adapter: recipe.createAdapter(),
    closeInput: recipe.closeInput,
  ),
};

/// The internal theme-owned I/O environment vocabulary.
///
/// This is currently an alias while the legacy concrete name remains as a
/// compatibility seam. New implementation should depend on this narrower
/// domain term rather than treating the migration name as the end state.
typedef IoEnvironment = TerminalEnvironment;

/// The default environment for public theme instances.
///
/// This keeps native acquisition, geometry and colour derivation in the
/// terminal seam so the public theme surface exposes no invocation-level I/O
/// configuration. It is internal implementation machinery: the public barrel
/// exports [TerminalEnvironment] only as a migration-compatibility recipe
/// type, never as an instantiation seam.
TerminalEnvironment nativeThemeDefault({Stdout? output}) {
  final selected = output ?? stdout;
  final inputRelay = NativeConsoleInputRelay();
  return TerminalEnvironment._(
    input: inputRelay.stream,
    output: selected,
    ownershipIdentity: selected,
    environment: Map.unmodifiable(Platform.environment),
    resizeObserver: nativeConsoleResizeObserver(selected),
    acquire: () => TerminalLease(null),
    isNativeConsole: true,
    nativeInputRelay: inputRelay,
  );
}


/// Optional declared output facts for an [IoAdapter] implementation.
///
/// Implement this alongside [IoAdapter] when an adapter owns a synthetic or
/// otherwise explicitly declared output profile. It remains separate so
/// existing terminal adapters keep their source-compatible contract.
abstract interface class IoAdapterOutputProfile {
  OutputProfile get outputProfile;
}

/// Compatibility alias for the previous adapter-profile name.
typedef TerminalIoOutputProfile = IoAdapterOutputProfile;

/// An internal binding of input, one selected output, that output's declared
/// profile, acquisition and a stable ownership identity when one is available.
///
/// This is a theme-owner seam, not invocation-level prompt configuration.
/// Public themes compose it through an [IoRecipe]; a concrete environment is
/// also accepted as its own recipe only during the compatibility migration.
/// Callers of the internal component API can still pass it as an [IoAdapter]
/// until the coordinated cutover. A null [ownershipIdentity] means the
/// environment cannot identify the shared terminal, so theme ownership
/// conservatively refuses to overlap it with any other active owner.
///
/// Externally supplied streams stay open by default. Supplying [closeInput]
/// transfers ownership: the environment then closes it at most once when the
/// acquired lease is restored or acquisition fails. Cancelling the reader's
/// subscription can still invoke the caller stream's own cancellation behavior;
/// that is distinct from the environment closing the stream.
final class TerminalEnvironment
    implements IoRecipe, IoAdapter, IoAdapterOutputProfile {
  TerminalEnvironment._({
    required this.input,
    required this.output,
    this._profile,
    required this.ownershipIdentity,
    this.environment = const <String, String?>{},
    this._supportsRich,
    this.resizeObserver,
    required this._acquire,
    this.closeInput,
    this._isNativeConsole = false,
    this._nativeInputRelay,
  });

  /// Declares the conservative profile for observed native-output facts.
  ///
  /// A redirected or otherwise non-interactive output does not gain cursor,
  /// geometry, alternate-screen or colour capability from a caller's rich
  /// hint. Geometry and terminal-style observations are hints; they never
  /// enlarge an output that reports itself as redirected. Colour observations
  /// are independent of cursor support: COLORTERM/Windows Terminal can declare
  /// RGB, TERM can declare indexed or basic ANSI colour, and an ANSI-capable
  /// stream supplies only the basic palette. Unknown output remains colourless.
  static OutputProfile nativeProfile({
    required bool hasTerminal,
    required bool supportsRich,
    String term = '',
    String colorTerm = '',
    bool windowsTerminal = false,
    bool supportsAnsiEscapes = false,
    int? columns,
    int? rows,
    bool colorDisabled = false,
  }) {
    final capable = hasTerminal && term != 'dumb';
    final rich = capable && supportsRich;
    final declaredColor = colorTerm.toLowerCase();
    final colorDepth = switch (term) {
      _ when !capable || colorDisabled => ColorDepth.none,
      _
          when windowsTerminal ||
              declaredColor == 'truecolor' ||
              declaredColor == '24bit' ||
              term.endsWith('-direct') ||
              term.endsWith('-truecolor') =>
        ColorDepth.rgb,
      _ when term.contains('256color') => ColorDepth.indexed256,
      _
          when supportsAnsiEscapes ||
              RegExp(r'^(xterm|screen|tmux|rxvt|linux|ansi|vt100|cygwin)(-|$)')
                  .hasMatch(term) =>
        ColorDepth.ansi16,
      _ => ColorDepth.none,
    };
    final usableGeometry =
        hasTerminal &&
        columns != null &&
        columns > 0 &&
        rows != null &&
        rows > 0;
    return OutputProfile(
      cursor: rich
          ? CapabilitySupport.supported
          : CapabilitySupport.unsupported,
      alternateScreen:
          rich &&
              (Platform.isWindows ||
                  RegExp(r'^(xterm|screen|tmux|rxvt)(-|$)').hasMatch(term))
          ? CapabilitySupport.supported
          : CapabilitySupport.unsupported,
      geometry: usableGeometry
          ? OutputGeometry.fixed(columns: columns, rows: rows)
          : const OutputGeometry.automatic(),
      colorDepth: colorDepth,
    );
  }

  /// Observes terminal facts for one native [output] under [observations].
  ///
  /// A redirected or otherwise non-interactive output reports no terminal
  /// capability. Geometry probing is fallible; a failed probe leaves geometry
  /// unknown rather than failing the environment.
  static OutputProfile _observedNativeProfile(
    Stdout output,
    Map<String, String?> observations, {
    String? term,
    bool? supportsRich,
  }) {
    final selectedTerm = term ?? observations['TERM'] ?? '';
    int? columns;
    int? rows;
    if (output.hasTerminal) {
      try {
        columns = output.terminalColumns;
        rows = output.terminalLines;
      } on FileSystemException {
        // Capability probing is fallible; geometry remains unknown.
      } on UnsupportedError {
        // Capability probing is fallible; geometry remains unknown.
      }
    }
    return nativeProfile(
      hasTerminal: output.hasTerminal,
      supportsRich:
          supportsRich ?? (output.hasTerminal && selectedTerm != 'dumb'),
      term: selectedTerm,
      colorTerm: observations['COLORTERM'] ?? '',
      windowsTerminal: observations['WT_SESSION']?.isNotEmpty == true,
      supportsAnsiEscapes: output.supportsAnsiEscapes,
      columns: columns,
      rows: rows,
      colorDisabled:
          !output.hasTerminal || observations['NO_COLOR']?.isNotEmpty == true,
    );
  }

  /// Binds an observed native selected output and its acquisition callback.
  ///
  /// Acquisition belongs to the shared terminal seam; this environment records
  /// its lease without creating a second native reader. The selected [output]
  /// is the default identity because it is a stable object for one process.
  factory TerminalEnvironment.native({
    required Stream<String> input,
    required Stdout output,
    required TerminalLease Function() acquire,
    Object? ownershipIdentity,
    void Function()? closeInput,
    Map<String, String?>? environment,
    OutputProfile? profile,
    String? term,
    bool? supportsRich,
  }) {
    final observations = environment ?? Platform.environment;
    final selectedProfile =
        profile ??
        _observedNativeProfile(
          output,
          observations,
          term: term,
          supportsRich: supportsRich,
        );
    return TerminalEnvironment._(
      input: input,
      output: output,
      profile: selectedProfile,
      ownershipIdentity: ownershipIdentity ?? output,
      environment: observations,
      supportsRich:
          supportsRich ?? selectedProfile.cursor == CapabilitySupport.supported,
      acquire: acquire,
      closeInput: closeInput,
    );
  }

  /// Adapts a native or custom [adapter] without changing its public contract.
  ///
  /// A [profile] override is the explicit seam for scripted declarations; an
  /// adapter without a declared profile remains automatic. An explicit
  /// [ownershipIdentity] overrides one the adapter exposes.
  factory TerminalEnvironment.custom({
    required IoAdapter adapter,
    OutputProfile? profile,
    Object? ownershipIdentity,
    Map<String, String?>? environment,
    bool? supportsRich,
    TerminalResizeObserver? resizeObserver,
    void Function()? closeInput,
  }) => TerminalEnvironment._(
    input: adapter.input,
    output: adapter.output,
    profile:
        profile ??
        (adapter is IoAdapterOutputProfile
            ? (adapter as IoAdapterOutputProfile).outputProfile
            : const OutputProfile()),
    ownershipIdentity:
        ownershipIdentity ??
        (adapter is IoAdapterOwnershipIdentity
            ? (adapter as IoAdapterOwnershipIdentity).ownershipIdentity
            : null),
    environment: environment ?? adapter.environment,
    supportsRich: supportsRich ?? adapter.supportsRich,
    resizeObserver:
        resizeObserver ??
        (adapter is IoAdapterResizeObserver
            ? (adapter as IoAdapterResizeObserver).resizeObserver
            : null),
    acquire: adapter.acquire,
    closeInput: closeInput,
  );

  /// Binds scripted or explicitly declared I/O without native acquisition.
  factory TerminalEnvironment.scripted({
    required Stream<String> input,
    required StringSink output,
    OutputProfile profile = const OutputProfile(),
    Object? ownershipIdentity,
    Map<String, String?> environment = const <String, String?>{},
    bool? supportsRich,
    TerminalResizeObserver? resizeObserver,
    void Function()? closeInput,
  }) => TerminalEnvironment._(
    input: input,
    output: output,
    profile: profile,
    ownershipIdentity: ownershipIdentity,
    environment: environment,
    supportsRich: supportsRich,
    resizeObserver: resizeObserver,
    acquire: () => TerminalLease(null),
    closeInput: closeInput,
  );

  @override
  final Stream<String> input;

  @override
  final StringSink output;

  final OutputProfile? _profile;

  /// The declared capabilities of [output].
  ///
  /// A native console marker has no stored profile: the getter re-observes
  /// the selected output each call so terminal, geometry and colour facts
  /// reflect the console at use rather than at theme creation.
  OutputProfile get profile {
    final stored = _profile;
    if (stored != null) return stored;
    return _observedNativeProfile(output as Stdout, environment);
  }

  /// Whether this environment owns the process-native console transport.
  ///
  /// Only [nativeThemeDefault] selects this; scripted and custom adapters can
  /// never opt into native console input. The environment exposes one stable
  /// input identity and creates each acquisition scope itself, so component
  /// behavior never subscribes to stdin or restores console modes directly.
  /// This bit is reached only through internal library-level helper functions
  /// so the exported environment surface carries no native transport control.
  final bool _isNativeConsole;
  final NativeConsoleInputRelay? _nativeInputRelay;

  NativeConsoleInputLease? _activeNativeInput;
  bool _nativeExplicitRich = false;
  bool _nativeAutomatic = true;
  bool _nativeLinearPasteControl = false;

  /// Supplies interaction facts before the environment's owned acquisition.
  ///
  /// Acquisition itself remains parameterless at the public adapter boundary.
  /// The theme owner resolves interaction first, then provides those immutable
  /// facts here so native console mode selection and automatic fallback stay
  /// environment-owned instead of being re-decided by each component.
  void _prepareNativeInput({
    required bool explicitRich,
    required bool automatic,
    bool enableLinearPasteControl = false,
  }) {
    if (!_isNativeConsole) {
      throw StateError(
        'Only a native console environment can prepare native input.',
      );
    }
    _nativeExplicitRich = explicitRich;
    _nativeAutomatic = automatic;
    _nativeLinearPasteControl = enableLinearPasteControl;
  }

  TerminalLease _acquireNativeThemeInput() {
    final existing = _activeNativeInput;
    if (existing != null) {
      // Nested compatibility entry shares the active-period acquisition. Its
      // lease is deliberately inert so restoration remains owned by the outer
      // environment lease rather than being duplicated per prompt.
      return TerminalLease(null);
    }
    final acquisition = acquireNativeConsoleInput(
      output: output as Stdout,
      explicitRich: _nativeExplicitRich,
      automatic: _nativeAutomatic,
      enableLinearPasteControl: _nativeLinearPasteControl,
      inputRelay: _nativeInputRelay!,
    );
    final native = acquisition.acquired;
    if (native == null) {
      throw NativeConsoleInputUnavailableException(
        acquisition.unavailableReason!,
      );
    }
    _activeNativeInput = native;
    return TerminalLease(() {
      try {
        native.lease.restore();
      } finally {
        if (identical(_activeNativeInput, native)) {
          _activeNativeInput = null;
        }
      }
    });
  }

  /// Attaches prompt-scoped gesture capture to the active native input scope.
  void _attachNativeCapture(NativeConsoleCaptureControl? capture) {
    _activeNativeInput?.attachCapture(capture);
  }

  @override
  OutputProfile get outputProfile => profile;

  /// A stable identity for coordination, or null when unavailable.
  ///
  /// Callers that wrap the same resource should supply the same value. Distinct
  /// wrappers without a shared identity cannot be proven to refer to one
  /// physical terminal.
  final Object? ownershipIdentity;

  @override
  final Map<String, String?> environment;

  final bool? _supportsRich;

  @override
  bool get supportsRich =>
      _supportsRich ?? profile.cursor == CapabilitySupport.supported;

  /// Optional live geometry observation supplied by a scripted or custom
  /// adapter. Native console input observes geometry through its own transport.
  final TerminalResizeObserver? resizeObserver;

  /// Closes an externally supplied stream only when ownership was transferred.
  final void Function()? closeInput;

  final TerminalLease Function() _acquire;
  bool _inputClosed = false;

  void _closeInputOnce() {
    if (_inputClosed) return;
    _inputClosed = true;
    closeInput?.call();
  }

  @override
  TerminalLease acquire() {
    late final TerminalLease delegate;
    try {
      delegate = _isNativeConsole ? _acquireNativeThemeInput() : _acquire();
    } catch (error, stackTrace) {
      try {
        _closeInputOnce();
      } catch (_) {
        // The acquisition failure remains the primary error.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    return TerminalLease(() {
      Object? failure;
      StackTrace? failureStackTrace;
      try {
        delegate.restore();
      } catch (error, stackTrace) {
        failure = error;
        failureStackTrace = stackTrace;
      }
      try {
        _closeInputOnce();
      } catch (error, stackTrace) {
        failure ??= error;
        failureStackTrace ??= stackTrace;
      }
      if (failure != null) {
        Error.throwWithStackTrace(failure, failureStackTrace!);
      }
    });
  }
}

/// Whether [environment] is the internal native-console environment created
/// for public native recipes.
///
/// This helper is deliberately absent from the public barrel. Keeping the bit
/// behind a library-level internal seam prevents callers of the exported
/// compatibility [TerminalEnvironment] type from treating native transport
/// state as public configuration.
bool environmentOwnsNativeConsoleInput(TerminalEnvironment environment) =>
    environment._isNativeConsole;

/// The native input scope currently owned by [environment], if acquired.
NativeConsoleInputLease? environmentActiveNativeInput(
  TerminalEnvironment environment,
) => environment._activeNativeInput;

/// Supplies interaction facts before environment-owned native acquisition.
void prepareEnvironmentNativeInput(
  TerminalEnvironment environment, {
  required bool explicitRich,
  required bool automatic,
  bool enableLinearPasteControl = false,
}) => environment._prepareNativeInput(
  explicitRich: explicitRich,
  automatic: automatic,
  enableLinearPasteControl: enableLinearPasteControl,
);

/// Attaches prompt-scoped gesture capture to environment-owned native input.
void attachEnvironmentNativeCapture(
  TerminalEnvironment environment,
  NativeConsoleCaptureControl? capture,
) => environment._attachNativeCapture(capture);

/// Optional stable identity for an I/O adapter.
///
/// Adapters that wrap the same physical terminal should expose the same value.
/// An adapter that cannot make that guarantee should not implement this
/// interface; theme ownership treats it conservatively and refuses overlap
/// with any other active owner.
abstract interface class IoAdapterOwnershipIdentity {
  Object? get ownershipIdentity;
}

/// Compatibility alias for the previous ownership-identity name.
typedef TerminalOwnershipIdentity = IoAdapterOwnershipIdentity;

/// Optional live geometry observation for a selected terminal output.
///
/// Notifications are only hints: callers must read dimensions again and ignore
/// unknown, zero, or otherwise incomplete results. [fallbackInterval] is a
/// bounded polling backstop for terminals that lose a notification; it is not
/// a promise that every terminal can report resize events.
abstract interface class TerminalResizeObserver {
  /// Resize notifications from the selected output, if the platform supports
  /// them. A stream error is treated as a lost notification, not geometry.
  Stream<void> get notifications;

  /// The latest raw dimensions. Null, zero, and negative values are unusable.
  ({int columns, int rows})? readDimensions();

  /// Requested polling cadence. Prompt code bounds it before scheduling.
  Duration get fallbackInterval;
}

/// Optional live geometry observation owned by an [IoAdapter].
abstract interface class IoAdapterResizeObserver {
  TerminalResizeObserver get resizeObserver;
}

/// Compatibility alias for the previous adapter resize-observer name.
typedef TerminalIoResizeObserver = IoAdapterResizeObserver;

/// Reports both a prompt failure and a failure while restoring its terminal.
///
/// The original operation error remains available to callers instead of being
/// replaced by a cleanup error. Its diagnostic deliberately does not stringify
/// either error because application failures can contain sensitive input.
final class TerminalRestorationException implements Exception {
  TerminalRestorationException(this.operationError, this.restorationError);

  final Object operationError;
  final Object restorationError;

  @override
  String toString() =>
      'TerminalRestorationException: prompt operation and terminal restoration failed.';
}

/// Reports both a scoped-session operation failure and a cleanup failure.
///
/// A session may have already acquired a reader, registered live regions, or
/// entered a temporary screen when its callback fails. Callers retain both
/// errors for programmatic handling; the diagnostic intentionally omits their
/// text so a failure does not expose application data or secret drafts.
final class TerminalSessionCleanupException implements Exception {
  TerminalSessionCleanupException(this.operationError, this.cleanupError);

  final Object operationError;
  final Object cleanupError;

  @override
  String toString() =>
      'TerminalSessionCleanupException: session operation and cleanup failed.';
}

/// A native or synthetic terminal acquisition that must be restored.
final class TerminalLease {
  TerminalLease(this._onRestore);

  final void Function()? _onRestore;
  bool _restored = false;

  /// Restores acquired state once, even when nested cleanup reaches this lease.
  void restore() {
    if (_restored) return;
    _restored = true;
    _onRestore?.call();
  }
}
