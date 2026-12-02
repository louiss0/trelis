part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for the
/// boolean family.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. All
/// output interpretation here mirrors the boolean family's legacy rendering
/// exactly; session-coordinated writing, modal help, resize repaint and
/// writer-failure propagation go through the shared [ProjectionSessionRuntime].
final class ProjectionBooleanSessionAdapter implements PromptSurface {
  ProjectionBooleanSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.kind,
    required this.initialValue,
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
  final BooleanProjectionKind kind;
  final bool initialValue;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  BooleanProjection? _projection;
  bool _helpActive = false;

  /// The one structural stage writer this prompt reuses for opening, draft,
  /// outcome and notice lines, exactly as the legacy boolean rendering did.
  /// Entry-view and help-event writes build their own fresh spines.
  _StructureSpine? _spine;

  String _state(bool value) => switch (kind) {
    BooleanProjectionKind.confirm => value ? 'Yes' : 'No',
    BooleanProjectionKind.checkbox => value ? 'checked' : 'unchecked',
    BooleanProjectionKind.toggle => value ? 'on' : 'off',
  };

  String get _richControl => kind == BooleanProjectionKind.confirm
      ? 'Y/N changes the draft'
      : 'Space toggles the draft';

  void open() {
    final width = switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    };
    _spine = _structureSpine(
      profile,
      structure: structure,
      width: width,
      background: colors.background,
      border: colors.border,
      session: runtime.session,
    );
    runtime.write(() {
      _spine!.opening(
        runtime.output,
        title: '$label.',
        body:
            'Default: ${_state(initialValue)}. Draft: ${_state(initialValue)}.',
        foreground: colors.foreground,
        bodyForeground: colors.foreground,
        event: StageEvent.state,
      );
      _spine!.hint(
        runtime.output,
        interaction == PromptSurfaceInteraction.rich
            ? '$_richControl; Enter submits. F1 opens help; Escape cancels; Ctrl+C interrupts.'
            : r'Enter yes/y or no/n, or an empty line for the displayed default. /help opens help. /cancel cancels. Both are exact commands. Quote commands with a backslash and double a leading backslash. Identified paste is literal.',
        foreground: colors.muted,
      );
    });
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
      // The shared line editor ends the entry row when a submission arrives
      // outside modal help; rich interaction has no entry row to end.
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          interaction != PromptSurfaceInteraction.rich &&
          !_helpActive) {
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  /// Writes one line through the prompt's shared stage writer, exactly as the
  /// legacy boolean `writeStyled` helper did.
  void _writeStyled(
    String text,
    TerminalColor foreground, {
    bool closes = false,
    StageEvent event = StageEvent.body,
  }) => _spine!.write(
    runtime.output,
    text,
    foreground: foreground,
    closes: closes,
    event: event,
  );

  /// A fresh spine for one entry-view or help-event write, exactly as the
  /// shared line editor built one per write.
  _StructureSpine _eventSpine() => _StructureSpine(
    structure: structure,
    ascii: _structureAscii(profile),
    width: profile == null ? null : _textInputWidth(profile!),
    background: colors.background,
    border: colors.border,
    outputProfile: profile,
  );

  void _writeEvent(
    String text, {
    bool closes = false,
    bool compact = false,
    StageEvent event = StageEvent.body,
  }) {
    _eventSpine().write(
      runtime.output,
      text,
      foreground: colors.muted,
      closes: closes,
      compact: compact,
      event: event,
      prose: true,
    );
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! BooleanProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Boolean behavior submitted an unknown projection.',
      );
    }
    final previousHelpActive = _helpActive;
    _projection = projection;
    _helpActive = projection.helpActive;
    final entry = projection.entry;
    transcript?._view(
      TextInputCurrentView(
        text: entry == null
            ? _state(projection.draft)
            : entry.beforeCaret.value + entry.afterCaret.value,
        caret: projection.caret,
        containsPaste: projection.containsPaste,
      ),
    );
    final submission = projection.submission;
    if (submission != null) {
      transcript?._event(
        TextInputPresentationEventKind.submitted,
        text: submission.entry,
        isLiteral: submission.isLiteral,
        containsPaste: submission.containsPaste,
      );
    }
    if (projection.validation != null) {
      transcript?._event(
        TextInputPresentationEventKind.validation,
        text: projection.validation!.value,
      );
    }
    if (projection.helpActive || projection.transcriptHelp != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }
    if (interaction == PromptSurfaceInteraction.rich) {
      _presentRich(projection, previousHelpActive);
    } else {
      _presentLinear(projection);
    }
  }

  void _presentRich(BooleanProjection projection, bool previousHelpActive) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    runtime.write(() {
      final submission = projection.submission;
      if (submission != null && submission.accepted) {
        _writeStyled(
          'Accepted: ${_state(submission.value!)}.',
          colors.success,
          event: StageEvent.result,
        );
        return;
      }
      if (projection.helpActive && !previousHelpActive) {
        _spine!.write(
          runtime.output,
          projection.help?.map((line) => line.value).join('\n') ?? '',
          foreground: colors.foreground,
          prose: true,
        );
        return;
      }
      if (!projection.helpActive && previousHelpActive) {
        _writeStyled(
          'Help dismissed. Default: ${_state(projection.defaultValue)}. Draft: ${_state(projection.draft)}.',
          colors.foreground,
        );
        return;
      }
      if (projection.helpActive) return;
      _writeStyled(
        'Draft: ${_state(projection.draft)}.',
        colors.accent,
        event: StageEvent.state,
      );
    });
  }

  /// The registered rich repaint: the boolean family announces its draft as
  /// transcript state rather than repainting a live frame, exactly as the
  /// legacy implementation's repaint callback did.
  void _repaintRich() {
    final projection = _projection;
    if (projection == null || projection.helpActive) return;
    if (projection.submission != null && projection.submission!.accepted) {
      return;
    }
    _writeStyled(
      'Draft: ${_state(projection.draft)}.',
      colors.accent,
      event: StageEvent.state,
    );
  }

  void _presentLinear(BooleanProjection projection) {
    runtime.write(() {
      final submission = projection.submission;
      if (submission != null && submission.accepted) {
        _writeStyled(
          'Accepted: ${_state(submission.value!)}.',
          colors.success,
          event: StageEvent.result,
        );
        return;
      }
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          _writeEvent(
            projection.help?.map((line) => line.value).join('\n') ?? '',
            closes: true,
          );
        },
        repaintPrompt: () {},
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) {
        return;
      }
      final transcriptHelp = projection.transcriptHelp;
      if (transcriptHelp != null) {
        _writeEvent(
          transcriptHelp.map((line) => line.value).join('\n'),
          closes: true,
        );
      }
      final validation = projection.validation?.value;
      if (validation != null) {
        if (projection.validationIsNotice) {
          _writeEvent(
            validation,
            closes: true,
            compact: true,
            event: StageEvent.warning,
          );
        } else {
          _writeStyled(validation, colors.warning, event: StageEvent.warning);
        }
      }
      final entry = projection.entry;
      final text = entry == null
          ? ''
          : entry.beforeCaret.value + entry.afterCaret.value;
      final spine = _eventSpine();
      spine.write(
        runtime.output,
        'Current text: ${DisplayText.from(text).value}',
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
      );
      spine.write(
        runtime.output,
        'Cursor position: ${projection.caret} of ${projection.entryLength} graphemes.',
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
        closes: true,
      );
    });
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Runs the projection-based boolean family behavior through the owned
/// session.
Future<PromptResult<bool>> promptProjectionBooleanWithSession(
  TerminalSession session, {
  required String label,
  required BooleanProjectionKind kind,
  bool initialValue = false,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<bool>((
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
    return Unavailable<bool>(resolution.unavailableReason!);
  }
  final adapter = ProjectionBooleanSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    kind: kind,
    initialValue: initialValue,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await ProjectionBoolean(
      label,
      kind: kind,
      initialValue: initialValue,
    ).prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<bool>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<bool>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<bool>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
    return result;
  } finally {
    adapter.finish();
  }
});
