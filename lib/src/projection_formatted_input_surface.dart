part of 'text_input.dart';

/// Session-backed entry points for the migrated formatted text-like input
/// families (port, IP address, email and number).
///
/// These families edit a single validated text line: their editing contract
/// is the proven text-input slice, so the existing
/// [ProjectionTextInputSessionAdapter] interprets their projections
/// unchanged. Family behavior across the seam composes the single-line
/// editing behavior with its own validation, cue, help and outcome
/// conversion; this file only wires session-owned rendering facts (the
/// adapter's cue label, requirement, instructions, palette and structure)
/// and outcome conversion ordering. It lives inside the legacy terminal
/// library during the expand phase because the coordination primitives are
/// still `TerminalSession` internals.
Future<PromptResult<T>> _promptProjectionTextLikeWithSession<T>(
  TerminalSession session, {
  required ProjectionTextInput blueprint,
  required Future<PromptResult<T>> Function(PromptSurface surface) run,
  required InstructionDisplay instructions,
  required ColorTheme colors,
  required PromptStructure structure,
  void Function(StringSink output, OutputProfile? profile)? afterAcceptance,
}) => session._promptRunner<T>((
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
    return Unavailable<T>(resolution.unavailableReason!);
  }
  final adapter = ProjectionTextInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: blueprint.label,
    required: blueprint.required,
    maxLength: blueprint.maxLength,
    instructions: instructions,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  final PromptResult<T> result;
  try {
    result = await run(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<T>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<T>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<T>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
  } finally {
    adapter.finish();
  }
  // Family content written after acceptance, such as the email domain
  // interpretation, follows the editable row exactly as the pre-migration
  // components wrote it after their delegated text input returned.
  if (result is Accepted<T>) {
    afterAcceptance?.call(scripted.output, effectiveProfile);
  }
  return result;
});

/// Runs the projection-based port-entry behavior through the owned session.
Future<PromptResult<int>> promptProjectionPortInputWithSession(
  TerminalSession session, {
  required String label,
  bool allowZero = false,
  String initialValue = '',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final behavior = ProjectionPortInput(
    label,
    allowZero: allowZero,
    initialValue: initialValue,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionTextLikeWithSession<int>(
    session,
    blueprint: behavior.textInput(),
    run: behavior.prompt,
    instructions: instructions,
    colors: colors,
    structure: structure,
  );
}

/// Runs the projection-based IP-address entry behavior through the session.
Future<PromptResult<IPAddressValue>> promptProjectionIPAddressInputWithSession(
  TerminalSession session, {
  required String label,
  bool cidr = false,
  bool scoped = false,
  String initialValue = '',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final behavior = ProjectionIPAddressInput(
    label,
    cidr: cidr,
    scoped: scoped,
    initialValue: initialValue,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionTextLikeWithSession<IPAddressValue>(
    session,
    blueprint: behavior.textInput(),
    run: behavior.prompt,
    instructions: instructions,
    colors: colors,
    structure: structure,
  );
}

/// Runs the projection-based email entry behavior through the owned session.
Future<PromptResult<String>> promptProjectionEmailInputWithSession(
  TerminalSession session, {
  required String label,
  bool smtpUtf8 = false,
  String initialValue = '',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final behavior = ProjectionEmailInput(
    label,
    smtpUtf8: smtpUtf8,
    initialValue: initialValue,
    supplementaryHelp: supplementaryHelp,
  );
  String? acceptedValue;
  return _promptProjectionTextLikeWithSession<String>(
    session,
    blueprint: behavior.textInput(),
    run: (surface) async {
      final result = await behavior.prompt(surface);
      if (result is Accepted<String>) acceptedValue = result.value;
      return result;
    },
    instructions: instructions,
    colors: colors,
    structure: structure,
    afterAcceptance: (output, profile) {
      // The accepted value is already validated, so the interpretation is a
      // pure function of it. The write mirrors the pre-migration component:
      // a raw row outside heading structures, a compact muted body row
      // inside them.
      final accepted = acceptedValue;
      if (accepted == null) return;
      final text = ProjectionEmailInput.interpretationOf(accepted);
      if (!usesStructureHeading(structure)) {
        output.writeln(text);
        return;
      }
      _structureSpine(
        profile,
        structure: structure,
        width: profile == null ? null : _textInputWidth(profile),
        background: colors.background,
        border: colors.border,
      ).write(
        output,
        text,
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
      );
    },
  );
}

/// Runs the projection-based numeric entry behavior through the owned
/// session. Convention resolution happens before the active period opens,
/// exactly as the pre-migration component resolved it before delegating:
/// when no convention can be resolved the outcome is unavailable without
/// any output.
Future<PromptResult<NumericAnswer?>> promptProjectionNumberInputWithSession(
  TerminalSession session, {
  required String label,
  NumericConvention? convention,
  NumericConvention? Function()? conventionProvider,
  bool decimal = false,
  String? minimum,
  String? maximum,
  int? precision,
  bool required = true,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final behavior = ProjectionNumberInput(
    label,
    convention: convention,
    conventionProvider: conventionProvider ?? _systemNumericConvention,
    decimal: decimal,
    minimum: minimum,
    maximum: maximum,
    precision: precision,
    required: required,
    supplementaryHelp: supplementaryHelp,
  );
  final resolved = behavior.resolveConvention();
  if (resolved == null) {
    return Future.value(
      Unavailable<NumericAnswer?>(ProjectionNumberInput.unavailableReason),
    );
  }
  return _promptProjectionTextLikeWithSession<NumericAnswer?>(
    session,
    blueprint: behavior.textInputFor(resolved),
    run: (surface) => behavior.promptWithConvention(surface, resolved),
    instructions: instructions,
    colors: colors,
    structure: structure,
  );
}

/// Session-backed adapter implementing the prompt-surface seam for protected
/// URL entry.
///
/// Hidden URL entry echoes no draft content in any interaction form, so this
/// adapter owns a small presentation surface: the structural opening, the
/// line ending each submission produces, validation and editor notices,
/// modal help, and the post-acceptance host interpretation. The draft, its
/// length, its caret and its paste provenance never reach output or
/// transcript history.
final class ProjectionURLInputSessionAdapter implements PromptSurface {
  ProjectionURLInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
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
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  bool _helpActive = false;

  /// The persistent workflow spine, mirroring the pre-migration component's
  /// single spine for the opening, validation lines and the host
  /// interpretation. Editor notices and help content use fresh spines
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
      _writeStructureIntro(
        spine,
        runtime.output,
        parts: (
          title: '$label.',
          guidance: 'Enter an absolute URL. Draft is hidden to avoid disclosing embedded credentials. F1 opens help. No network check is performed.',
        ),
        foreground: colors.foreground,
      );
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
    if (projection is! URLInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'URL input behavior submitted an unknown projection.',
      );
    }
    _helpActive = projection.helpActive;
    // Protected entries never cross the recording boundary as their draft,
    // length, caret or paste provenance; the transcript keeps only the safe
    // marker.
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
    if (notice != null && notice.kind == URLInputNoticeKind.validationFailure) {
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
      repaintPrompt: () {},
    );
    if (modalHelp != ProjectionModalHelpPresentation.notModal) return;

    if (notice == null) return;
    runtime.write(() {
      switch (notice.kind) {
        case URLInputNoticeKind.editorWarning:
          _eventSpine().write(
            runtime.output,
            notice.text.value,
            foreground: colors.muted,
            closes: true,
            compact: true,
            event: StageEvent.warning,
            prose: true,
          );
        case URLInputNoticeKind.validationFailure:
          _workflowSpine?.write(
            runtime.output,
            notice.text.value,
            foreground: colors.error,
            closes: true,
            event: StageEvent.warning,
          );
      }
    });
  }

  /// Writes the post-acceptance host interpretation through the workflow
  /// spine, exactly as the pre-migration component wrote it after its hidden
  /// editing session returned. Bracketed literal hosts produce no line.
  void writeAcceptanceInterpretation(String value) {
    final text = ProjectionURLInput.interpretationOf(value);
    if (text == null) return;
    runtime.write(() {
      _workflowSpine?.write(
        runtime.output,
        text,
        foreground: colors.success,
        closes: true,
        event: StageEvent.state,
      );
    });
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Runs the projection-based color-entry behavior through the owned
/// session.
Future<PromptResult<ColorValue?>> promptProjectionColorInputWithSession(
  TerminalSession session, {
  required String label,
  bool required = true,
  String initialValue = '',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final behavior = ProjectionColorInput(
    label,
    required: required,
    initialValue: initialValue,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionTextLikeWithSession<ColorValue?>(
    session,
    blueprint: behavior.textInput(),
    run: behavior.prompt,
    instructions: instructions,
    colors: colors,
    structure: structure,
  );
}

/// Runs the projection-based protected URL entry behavior through the owned
/// session.
Future<PromptResult<String>> promptProjectionURLInputWithSession(
  TerminalSession session, {
  required String label,
  required Set<String> allowedSchemes,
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
  final adapter = ProjectionURLInputSessionAdapter(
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
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  final PromptResult<String> result;
  try {
    result = await ProjectionURLInput(
      label,
      allowedSchemes: allowedSchemes,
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
  } finally {
    adapter.finish();
  }
  if (result is Accepted<String>) {
    adapter.writeAcceptanceInterpretation(result.value);
  }
  return result;
});
