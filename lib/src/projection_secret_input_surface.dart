part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for secret
/// entry.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. It owns
/// every disclosure decision at the presentation boundary — the secret draft,
/// its undisclosed length and caret, and its paste provenance never reach
/// output or transcript history; only the masking contract's intentional
/// length disclosure is rendered.
final class ProjectionSecretInputSessionAdapter implements PromptSurface {
  ProjectionSecretInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.required,
    required this.mask,
    required this.prefilled,
    this.transcript,
  }) : runtime = ProjectionSessionRuntime(
         output: output,
         keys: keys,
         session: session,
         profile: profile,
         interaction: interaction,
         resizeObserver: resizeObserver,
       );

  /// The shared runtime seam: session-coordinated writing, modal help,
  /// resize repaint and writer-failure propagation.
  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final String label;
  final bool required;
  final bool mask;

  /// Whether the secret contract opened with a retained prefill.
  final bool prefilled;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  SecretInputProjection? _projection;
  bool _helpActive = false;

  /// The persistent workflow spine, mirroring the pre-migration component's
  /// single spine for openings, disclosure lines, action prompts and action
  /// workflow messages. Editor notices and help content use fresh spines
  /// exactly as the legacy editor's event writes did.
  _StructureSpine? _workflowSpine;

  _StructureSpine _spine() => _structureSpine(
    profile,
    structure: structure,
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    session: runtime.session,
  );

  /// A fresh spine for editor events, mirroring the legacy editor's
  /// per-event spine construction: no session, so screen-reader suppression
  /// never applies to editor notices or help content.
  _StructureSpine _eventSpine() => _StructureSpine(
    structure: structure,
    ascii: _structureAscii(profile),
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    outputProfile: profile,
  );

  void open() {
    void writeOpening() {
      final spine = _workflowSpine = _spine();
      spine.opening(
        runtime.output,
        title: '$label (${required ? 'Required' : 'Optional'}).',
        body: spine.screenReader ? '' : 'Hidden entry; Enter opens actions. F1 opens help; Escape cancels; Ctrl+C interrupts.',
        foreground: colors.foreground,
        bodyForeground: colors.muted,
        closes: !mask && !prefilled,
      );
      if (mask) {
        spine.write(
          runtime.output,
          'Masking is enabled and discloses length.',
          foreground: colors.muted,
          closes: !prefilled,
        );
      }
      if (prefilled) {
        spine.write(
          runtime.output,
          'Secret prefill is enabled; the secret is retained in memory.',
          foreground: colors.muted,
          closes: true,
        );
      }
    }

    runtime.write(writeOpening);
    transcript?._event(TextInputPresentationEventKind.opened, text: label);
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) {
        return const PromptInputEndedEvent();
      }
      final event = decodePromptInputKey(key);
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          !_helpActive) {
        // Hidden entry ends its line on submission exactly like the legacy
        // editor did; while modal help owns input the gesture is swallowed
        // before reaching the editor and no line ending is written.
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! SecretInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Secret input behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    _helpActive = projection.helpActive;
    // Private entries never cross the recording boundary as their draft,
    // length, caret or paste provenance; the transcript keeps only the safe
    // marker the pre-migration component recorded.
    transcript?._view(
      const TextInputCurrentView(
        text: '<private entry>',
        caret: 0,
        containsPaste: false,
      ),
    );
    if (projection.submission != null) {
      transcript?._event(
        TextInputPresentationEventKind.submitted,
        text: null,
        isLiteral: false,
        containsPaste: false,
      );
    }
    final notice = projection.notice;
    if (notice != null &&
        notice.kind == SecretInputNoticeKind.validationFailure) {
      transcript?._event(
        TextInputPresentationEventKind.validation,
        text: notice.text.value,
      );
    }
    if (projection.help != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }

    final modalHelp = runtime.presentModalHelp(
      helpActive: projection.helpActive,
      writeHelp: () {
        runtime.write(() {
          _eventSpine().write(
            runtime.output,
            projection.help?.map((line) => line.value).join('\n') ?? '',
            foreground: colors.muted,
            closes: true,
            prose: true,
          );
        });
      },
      repaintPrompt: _repaintEcho,
    );
    if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
    if (modalHelp ==
        ProjectionModalHelpPresentation.dismissalConsumedProjection) {
      return;
    }

    if (!runtime.promptRepaintRegistered &&
        interaction == PromptSurfaceInteraction.rich) {
      runtime.registerPromptRepaint(_repaintEcho);
    }
    runtime.write(() {
      if (notice != null) {
        switch (notice.kind) {
          case SecretInputNoticeKind.editorWarning:
            _eventSpine().write(
              runtime.output,
              notice.text.value,
              foreground: colors.muted,
              closes: true,
              compact: true,
              event: StageEvent.warning,
              prose: true,
            );
          case SecretInputNoticeKind.validationFailure:
            _workflowSpine?.write(
              runtime.output,
              notice.text.value,
              foreground: colors.error,
              closes: true,
              event: StageEvent.warning,
            );
          case SecretInputNoticeKind.actionWarning:
            _workflowSpine?.write(
              runtime.output,
              notice.text.value,
              foreground: colors.warning,
              closes: true,
              event: StageEvent.warning,
            );
          case SecretInputNoticeKind.actionGuidance:
            _workflowSpine?.write(
              runtime.output,
              notice.text.value,
              foreground: colors.muted,
              closes: true,
            );
        }
      }
      if (projection.actionPrompt) {
        _workflowSpine?.hint(
          runtime.output,
          'Actions: submit, clear, help, cancel. Escape reopens the secret. /help and /cancel are also available. Enter an action:',
          foreground: colors.foreground,
          suppressInScreenReader: false,
        );
      }
      final maskedLength = projection.maskedLength;
      if (projection.echoSecret && maskedLength != null) {
        runtime.output.writeln('*' * maskedLength);
      }
    });
  }

  /// Re-echoes the masking contract's disclosed length. Hidden entry has no
  /// live frame to repaint: the only visible echo the contract ever draws is
  /// the asterisk line, and only while the entry phase is active.
  void _repaintEcho() {
    final maskedLength = _projection?.maskedLength;
    if (maskedLength == null) return;
    runtime.output.writeln('*' * maskedLength);
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Runs the projection-based secret-entry behavior through the owned session.
Future<PromptResult<String>> promptProjectionSecretInputWithSession(
  TerminalSession session, {
  required String label,
  String initialValue = '',
  bool mask = false,
  bool required = false,
  String? Function(String)? validate,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<String>((
  source,
  mode, {
  outputProfile,
  keys,
  session,
}) async {
  final scripted = source as ScriptedInput;
  final effectiveProfile = _effectiveOutputProfile(scripted, outputProfile);
  final resolution = resolveProjectionInteraction(
    profile: effectiveProfile,
    mode: mode,
    screenReader: session?._screenReader == true,
  );
  final interaction = resolution.interaction;
  if (interaction == null) {
    return Unavailable<String>(resolution.unavailableReason!);
  }
  final adapter = ProjectionSecretInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: interaction == PromptSurfaceInteraction.rich
        ? scripted.resizeObserver
        : null,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    required: required,
    mask: mask,
    prefilled: initialValue.isNotEmpty,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await ProjectionSecretInput(
      label,
      initialValue: initialValue,
      mask: mask,
      required: required,
      validate: validate,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<String>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<String>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<String>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
    return result;
  } finally {
    adapter.finish();
  }
});
