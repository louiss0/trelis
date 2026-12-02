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
