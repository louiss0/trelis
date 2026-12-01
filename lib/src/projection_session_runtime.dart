part of 'text_input.dart';

/// Shared projection-runtime scaffolding for family session adapters.
///
/// This runtime is the sanctioned internal seam through which projection
/// family adapters coordinate with the owning session: session-coordinated
/// writing, modal help, resize repaint, interaction interpretation, and
/// writer-failure propagation. It lives inside the legacy terminal library
/// during the expand phase because the coordination primitives are still
/// `TerminalSession` internals; component behavior across the prompt-surface
/// seam never sees any of this.
final class ProjectionSessionRuntime {
  ProjectionSessionRuntime({
    required this.output,
    required this.keys,
    required this.session,
    required this.profile,
    required this.interaction,
  });

  final StringSink output;
  final SharedTerminalReader keys;
  final TerminalSession? session;

  /// The currently interpreted output profile. Resize observation replaces
  /// its geometry through [resizeTo]; component behavior never sees it.
  OutputProfile? profile;

  final PromptSurfaceInteraction interaction;

  /// Writes through the owning session's coordinated writer when one exists,
  /// so prompt output stays coherent with feedback and modal help.
  void write(void Function() action) {
    final activeSession = session;
    if (activeSession == null) {
      action();
    } else {
      activeSession._writeShared(action);
    }
  }

  /// Whether modal help can use the alternate screen on this output.
  bool get alternateScreenTransient =>
      profile?.alternateScreen == CapabilitySupport.supported;

  /// Opens modal help through session coordination, or enters the alternate
  /// screen directly when no session owns this output.
  void openModalHelp() {
    final transient = alternateScreenTransient;
    final activeSession = session;
    if (activeSession != null) {
      activeSession._openModalHelp(useAlternateScreen: transient);
    } else if (transient) {
      output.write('\x1b[?1049h\x1b[H');
    }
  }

  /// Dismisses modal help, replaying deferred feedback in order through the
  /// session or writing the standalone fallback.
  void dismissModalHelp({required void Function() repaintPrompt}) {
    final transient = alternateScreenTransient;
    final activeSession = session;
    if (activeSession != null) {
      activeSession._dismissModalHelp(
        showTranscriptDismissal: !transient,
        repaintPrompt: repaintPrompt,
      );
    } else if (transient) {
      output.write('\x1b[?1049l');
    } else {
      output.writeln('Help dismissed.');
    }
  }

  /// Aborts modal help without dismissal evidence when input ends,
  /// interruption, or cancellation closes the prompt while help is open.
  void abortModalHelp() {
    final activeSession = session;
    if (activeSession != null) {
      activeSession._abortModalHelp();
    } else if (alternateScreenTransient) {
      output.write('\x1b[?1049l');
    }
  }

  /// Repaints against newly observed output geometry.
  ///
  /// Resize is a terminal fact carried through the environment; only the
  /// geometry fact is updated here and the repaint decision stays in the
  /// family adapter's rendering interpretation.
  void resizeTo(({int columns, int rows}) dimensions) {
    final current = profile;
    if (current == null) return;
    profile = OutputProfile(
      cursor: current.cursor,
      alternateScreen: current.alternateScreen,
      styles: current.styles,
      colorDepth: current.colorDepth,
      glyphs: current.glyphs,
      geometry: OutputGeometry.fixed(
        columns: dimensions.columns,
        rows: dimensions.rows,
      ),
      ambiguousWidth: current.ambiguousWidth,
    );
  }
}

/// The interaction one projection family adapter should interpret, or the
/// reason rich interaction is unavailable on the selected output.
final class ProjectionInteractionResolution {
  const ProjectionInteractionResolution.unavailable(this.unavailableReason)
    : interaction = null;

  const ProjectionInteractionResolution.interpret(this.interaction)
    : unavailableReason = null;

  final String? unavailableReason;
  final PromptSurfaceInteraction? interaction;
}

/// Resolves rich/linear/screen-reader interpretation at the session seam.
///
/// Rich interaction on a non-capable output is an explicit unavailable
/// outcome rather than broken escape sequences; automatic interaction falls
/// back to linear so the task can still be completed.
ProjectionInteractionResolution resolveProjectionInteraction({
  required OutputProfile profile,
  required PromptMode mode,
  required bool screenReader,
}) {
  if (mode == PromptMode.rich && !profile.supportsRichInteraction) {
    return const ProjectionInteractionResolution.unavailable(
      'Rich interaction unavailable; declare cursor support and positive geometry, or use linear or automatic mode.',
    );
  }
  final effectiveMode = mode == PromptMode.automatic
      ? (profile.supportsRichInteraction ? PromptMode.rich : PromptMode.linear)
      : mode;
  return ProjectionInteractionResolution.interpret(
    screenReader
        ? PromptSurfaceInteraction.screenReader
        : effectiveMode == PromptMode.rich
        ? PromptSurfaceInteraction.rich
        : PromptSurfaceInteraction.linear,
  );
}

/// Resize observation wiring shared by projection family adapters.
///
/// Subscriptions, fallback polling, dimension validation and writer-failure
/// propagation are owned here instead of being copied into every family
/// adapter. A failed repaint stops observation and propagates the failure
/// through the input reader, so the prompt ends with the original failure
/// instead of writing to a dead output.
final class ProjectionResizeObservation {
  ProjectionResizeObservation._();

  StreamSubscription<void>? _subscription;
  Timer? _fallback;

  /// Starts observing [observer], invoking [applyResize] with validated
  /// dimensions. [currentGeometry] reports the adapter's current geometry so
  /// unchanged observations do not repaint; [failInput] propagates repaint
  /// failures through the prompt's input.
  static ProjectionResizeObservation? start({
    required TerminalResizeObserver? observer,
    required OutputGeometry? Function() currentGeometry,
    required void Function(({int columns, int rows}) dimensions) applyResize,
    required void Function(Object error, StackTrace stackTrace) failInput,
  }) {
    if (observer == null) return null;
    final observation = ProjectionResizeObservation._();

    void observe() {
      final ({int columns, int rows})? dimensions;
      try {
        dimensions = observer.readDimensions();
      } catch (_) {
        return;
      }
      if (dimensions == null ||
          dimensions.columns <= 0 ||
          dimensions.rows <= 0) {
        return;
      }
      final old = currentGeometry();
      if (old != null &&
          !old.isAutomatic &&
          old.columns == dimensions.columns &&
          old.rows == dimensions.rows) {
        return;
      }
      try {
        applyResize(dimensions);
      } catch (error, stackTrace) {
        observation.stop();
        failInput(error, stackTrace);
      }
    }

    observation._subscription = observer.notifications.listen(
      (_) => observe(),
      onError: (_, _) {},
    );
    final milliseconds = observer.fallbackInterval.inMilliseconds.clamp(
      100,
      30000,
    );
    observation._fallback = Timer.periodic(
      Duration(milliseconds: milliseconds),
      (_) {
        observe();
      },
    );
    return observation;
  }

  /// Stops notifications and fallback polling exactly once.
  void stop() {
    _fallback?.cancel();
    _fallback = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }
}
