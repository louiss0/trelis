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
enum ProjectionModalHelpPresentation {
  /// The projection neither opened nor dismissed modal help.
  notModal,

  /// Modal help owns painting for this projection.
  helpOwnsPainting,

  /// Linear help dismissed and the same projection must continue rendering.
  dismissalContinuesProjection,

  /// Rich help dismissed and repainting consumed the same projection.
  dismissalConsumedProjection,
}

final class ProjectionSessionRuntime {
  ProjectionSessionRuntime({
    required this.output,
    required this.keys,
    required this.session,
    required this.profile,
    required this.interaction,
    this.resizeObserver,
  });

  final StringSink output;
  final SharedTerminalReader keys;
  final TerminalSession? session;

  /// Optional live geometry observation carried by the owning environment.
  final TerminalResizeObserver? resizeObserver;

  /// The currently interpreted output profile. Centrally owned resize
  /// observation replaces its geometry; component behavior never sees it.
  OutputProfile? profile;

  final PromptSurfaceInteraction interaction;

  void Function()? _promptRepaint;
  _ProjectionResizeObservation? _resizeObservation;
  bool _modalHelpOpen = false;

  /// Whether this rendering session currently owns a registered rich repaint.
  bool get promptRepaintRegistered => _promptRepaint != null;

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

  /// Interprets one projection's modal-help state for this interaction.
  ///
  /// Family rendering supplies only its help-content and paint closures. This
  /// runtime decides whether the projection opens help, keeps it open,
  /// dismisses it, or is unrelated to help, and it applies the rich/linear
  /// ownership difference centrally: linear output continues with the current
  /// projection after dismissal, while a rich dismissal itself consumes the
  /// projection because dismissal repaints the live frame.
  ProjectionModalHelpPresentation presentModalHelp({
    required bool helpActive,
    required void Function() writeHelp,
    void Function()? repaintPrompt,
  }) {
    if (interaction == PromptSurfaceInteraction.rich) {
      if (helpActive) {
        if (session != null && _openProjectionModalHelp()) {
          writeHelp();
        }
        return ProjectionModalHelpPresentation.helpOwnsPainting;
      }
      if (session != null &&
          _dismissProjectionModalHelp(repaintPrompt: repaintPrompt)) {
        return ProjectionModalHelpPresentation.dismissalConsumedProjection;
      }
      return ProjectionModalHelpPresentation.notModal;
    }

    if (helpActive) {
      if (_openProjectionModalHelp()) {
        writeHelp();
      }
      return ProjectionModalHelpPresentation.helpOwnsPainting;
    }
    return _dismissProjectionModalHelp(repaintPrompt: repaintPrompt ?? () {})
        ? ProjectionModalHelpPresentation.dismissalContinuesProjection
        : ProjectionModalHelpPresentation.notModal;
  }

  /// Registers the rich-frame repaint owned by this rendering session.
  ///
  /// Family rendering supplies the idempotent paint closure; the registration,
  /// replacement and release are session concerns. Registering through this
  /// runtime prevents family adapters from manipulating `TerminalSession`
  /// repaint state directly.
  void registerPromptRepaint(void Function() repaint) {
    _promptRepaint = repaint;
    final geometry = profile?.geometry;
    if (geometry != null) session?._setPromptGeometry(geometry);
    session?._setPromptRepaint(repaint);
  }

  /// Releases the rich-frame repaint registration, if one is active.
  ///
  /// Composed line editors end and later recreate their editable region while
  /// the owning component continues through non-editing stages. Family
  /// adapters use this at an editing boundary; the runtime still owns the
  /// session interaction itself.
  void unregisterPromptRepaint() => _unregisterPromptRepaint();

  /// Releases the rich-frame repaint registration, if one is active.
  void _unregisterPromptRepaint() {
    if (_promptRepaint == null) return;
    _promptRepaint = null;
    session?._setPromptRepaint(null);
  }

  /// Schedules the registered repaint through the coordinated writer.
  ///
  /// Modal help owns painting while it is open, so resize observations and
  /// deferred session work do not paint the prompt into the help frame.
  void repaintPrompt() {
    if (_modalHelpOpen) return;
    final repaint = _promptRepaint;
    if (repaint == null) return;
    write(repaint);
  }

  /// Opens projection modal help exactly once for this rendering session.
  ///
  /// Returns whether this call performed the transition. Repeated projections
  /// of the same open help state are repaints of identical facts and must not
  /// re-enter the alternate screen or duplicate transcript ordering.
  bool _openProjectionModalHelp() {
    if (_modalHelpOpen) return false;
    _modalHelpOpen = true;
    try {
      _openModalHelp();
    } catch (_) {
      _modalHelpOpen = false;
      rethrow;
    }
    return true;
  }

  /// Dismisses projection modal help exactly once and restores deferred work
  /// before repainting the prompt.
  bool _dismissProjectionModalHelp({void Function()? repaintPrompt}) {
    if (!_modalHelpOpen) return false;
    _modalHelpOpen = false;
    _dismissModalHelp(repaintPrompt: repaintPrompt ?? this.repaintPrompt);
    return true;
  }

  /// Aborts projection modal help for EOF, interruption, cancellation or an
  /// exceptional exit. Unlike dismissal this produces no dismissal evidence,
  /// but still restores deferred feedback through the owning session.
  bool _abortProjectionModalHelp() {
    if (!_modalHelpOpen) return false;
    _modalHelpOpen = false;
    _abortModalHelp();
    return true;
  }

  /// Whether modal help can use the alternate screen on this output.
  bool get alternateScreenTransient =>
      profile?.alternateScreen == CapabilitySupport.supported;

  /// Opens modal help through session coordination, or enters the alternate
  /// screen directly when no session owns this output.
  void _openModalHelp() {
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
  void _dismissModalHelp({required void Function() repaintPrompt}) {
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
  void _abortModalHelp() {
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
  /// geometry fact is updated here. The family adapter supplies the paint
  /// closure, while this runtime owns when resize schedules it.
  void _resizeTo(({int columns, int rows}) dimensions) {
    final current = profile;
    if (current == null) return;
    final updated = OutputProfile(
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
    profile = updated;
    session?._setPromptGeometry(updated.geometry);
  }

  /// Starts rendering-session observation for the resolved interaction.
  ///
  /// Resize observation is meaningful only for a rich live frame. Linear and
  /// screen-reader output append reviewable transcript instead of repainting,
  /// so this runtime deliberately does not subscribe there.
  void startRendering() {
    if (interaction != PromptSurfaceInteraction.rich) return;
    _startResizeObservation();
  }

  /// Starts centrally owned resize observation for this rendering session.
  ///
  /// The observer is a terminal fact supplied by the environment or adapter.
  /// This runtime owns subscription lifetime, fallback polling, validation,
  /// unchanged-dimension suppression, geometry application, repaint
  /// scheduling, observer-error isolation and writer-failure propagation;
  /// family behavior never receives those terminal facts.
  void _startResizeObservation() {
    _stopResizeObservation();
    _resizeObservation = _ProjectionResizeObservation.start(
      observer: resizeObserver,
      currentGeometry: () => profile?.geometry,
      applyResize: (dimensions) {
        if (profile == null) return;
        _resizeTo(dimensions);
        repaintPrompt();
      },
      failInput: keys.fail,
    );
  }

  /// Stops the centrally owned resize observation, if one is active.
  void _stopResizeObservation() {
    final observation = _resizeObservation;
    _resizeObservation = null;
    observation?.stop();
  }

  /// Finishes rendering ownership in prompt-exit order.
  ///
  /// Observation stops first so no late resize can repaint during cleanup.
  /// [beforeModalAbort] lets family rendering finish its own visible rows
  /// before modal ownership is released; repaint registration is then removed
  /// exactly once. This ordering is shared rather than copied into family
  /// adapters.
  void finishRendering({void Function()? beforeModalAbort}) {
    _stopResizeObservation();
    try {
      beforeModalAbort?.call();
    } finally {
      _abortProjectionModalHelp();
      _unregisterPromptRepaint();
    }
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
final class _ProjectionResizeObservation {
  _ProjectionResizeObservation._();

  StreamSubscription<void>? _subscription;
  Timer? _fallback;

  /// Starts observing [observer], invoking [applyResize] with validated
  /// dimensions. [currentGeometry] reports the adapter's current geometry so
  /// unchanged observations do not repaint; [failInput] propagates repaint
  /// failures through the prompt's input.
  static _ProjectionResizeObservation? start({
    required TerminalResizeObserver? observer,
    required OutputGeometry? Function() currentGeometry,
    required void Function(({int columns, int rows}) dimensions) applyResize,
    required void Function(Object error, StackTrace stackTrace) failInput,
  }) {
    if (observer == null) return null;
    final observation = _ProjectionResizeObservation._();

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
