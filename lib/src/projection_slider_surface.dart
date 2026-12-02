part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for the slider
/// family. Terminal input decoding, structure, width, colour, measurement,
/// resize and modal-help ownership live here; behavior across the seam sees
/// only logical events and emits typed task state.
final class ProjectionSliderSessionAdapter implements PromptSurface {
  ProjectionSliderSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.isRange,
    required this.label,
    required this.minimum,
    required this.maximum,
    required this.step,
    this.minimumGap = '0',
    this.precision,
    this.units,
  }) : runtime = ProjectionSessionRuntime(
         output: output,
         keys: keys,
         session: session,
         profile: profile,
         interaction: interaction,
         resizeObserver: resizeObserver,
       );

  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final bool isRange;
  final String label;
  final String minimum;
  final String maximum;
  final String step;
  final String minimumGap;
  final int? precision;
  final String? units;

  OutputProfile? get profile => runtime.profile;

  SliderProjection? _sliderProjection;
  RangeSliderProjection? _rangeProjection;
  _StructureSpine? _spine;
  SliderEditorEndpoint? _linearEndpoint;
  bool _linearEditorStarted = false;
  bool _outerHelpWasActive = false;

  String get _unitsCue => units == null ? '' : ', units $units';
  String get _precisionCue => precision == null
      ? ''
      : ', maximum $precision decimal place${precision == 1 ? '' : 's'}';
  String get _cue =>
      'minimum $minimum, maximum $maximum, step $step$_unitsCue$_precisionCue';
  String get _title =>
      isRange ? '$label ($_cue), minimum gap $minimumGap.' : '$label ($_cue).';

  _StructureSpine _spineWriter({bool rich = false}) {
    final existing = _spine;
    if (existing != null) {
      existing.width = _textInputWidthOrNull(profile);
      return existing;
    }
    final created = _structureSpine(
      profile,
      structure: structure,
      width: _textInputWidthOrNull(profile),
      background: colors.background,
      border: colors.border,
      rich: rich,
      session: runtime.session,
    );
    _spine = created;
    return created;
  }

  int? _textInputWidthOrNull(OutputProfile? value) =>
      value == null ? null : _textInputWidth(value);

  void open({
    required String initialValue,
    String initialLower = '',
    String initialUpper = '',
  }) {
    final linear = interaction != PromptSurfaceInteraction.rich;
    runtime.write(() {
      final spine = _spineWriter(rich: !linear);
      spine.opening(
        runtime.output,
        title: _title,
        body: isRange
            ? 'Lower: ${initialLower.isEmpty ? 'not set' : initialLower}; Upper: ${initialUpper.isEmpty ? 'not set' : initialUpper}.'
            : 'Current value: ${initialValue.isEmpty ? 'not set' : initialValue}.',
        foreground: colors.foreground,
        bodyForeground: colors.foreground,
        event: StageEvent.state,
      );
      spine.hint(
        runtime.output,
        linear
            ? (isRange
                  ? 'Lower is asked first, then Upper; the pair is reviewed before submission. /help explains the bounds; /cancel cancels.'
                  : 'Enter an exact value, then submit. /help explains the bounds; /cancel cancels.')
            : (isRange
                  ? 'Focus: Lower. Tab moves; arrows adjust endpoints; Enter activates Edit or Submit; F1 opens help; Escape cancels; Ctrl+C interrupts.'
                  : 'Tab moves through Slider, Edit and Submit; arrows adjust; Enter activates Edit or Submit; F1 opens help; Escape cancels; Ctrl+C interrupts.'),
        foreground: colors.foreground,
        suppressInScreenReader: !isRange,
      );
    });
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) return const PromptInputEndedEvent();
      return decodePromptInputKey(key);
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is SliderProjection && !isRange) {
      _sliderProjection = projection;
      if (interaction == PromptSurfaceInteraction.rich) {
        _presentSliderRich(projection);
      } else {
        _presentEditorLinear(
          projection.editor,
          validation: projection.validation,
          message: projection.message,
          messageIsWarning: projection.messageIsWarning,
          transientHelp: projection.helpActive ? null : projection.help,
        );
      }
      return;
    }
    if (projection is RangeSliderProjection && isRange) {
      _rangeProjection = projection;
      if (interaction == PromptSurfaceInteraction.rich) {
        _presentRangeRich(projection);
      } else {
        _presentEditorLinear(
          projection.editor,
          validation: projection.validation,
          message: projection.message,
          messageIsWarning: projection.messageIsWarning,
          transientHelp: projection.helpActive ? null : projection.help,
        );
      }
      return;
    }
    throw ArgumentError.value(
      projection,
      'projection',
      'Slider behavior submitted an unknown projection.',
    );
  }

  void _writeWarningOrMessage(
    DisplayText? validation,
    DisplayText? message,
    bool warning,
  ) {
    final spine = _spineWriter();
    final validationText = validation?.value;
    if (validationText != null) {
      spine.write(
        runtime.output,
        validationText,
        foreground: colors.foreground,
        closes: true,
        event: StageEvent.warning,
      );
    }
    final messageText = message?.value;
    if (messageText != null) {
      spine.write(
        runtime.output,
        messageText,
        foreground: colors.foreground,
        closes: true,
        event: warning ? StageEvent.warning : StageEvent.body,
      );
    }
  }

  void _presentEditorLinear(
    SliderEditorProjection? editor, {
    required DisplayText? validation,
    required DisplayText? message,
    required bool messageIsWarning,
    List<DisplayText>? transientHelp,
  }) {
    runtime.write(() {
      if (editor != null) {
        final modalHelp = runtime.presentModalHelp(
          helpActive: editor.helpActive,
          writeHelp: () => _spineWriter().write(
            runtime.output,
            editor.help?.map((line) => line.value).join('\n') ?? '',
            foreground: colors.muted,
            closes: true,
            prose: true,
          ),
          repaintPrompt: () {},
        );
        if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) {
          return;
        }
      }

      if (editor != null) {
        if (!_linearEditorStarted || _linearEndpoint != editor.endpoint) {
          if (editor.endpoint == SliderEditorEndpoint.lower) {
            _spineWriter().write(
              runtime.output,
              'Lower endpoint:',
              foreground: colors.foreground,
              closes: true,
            );
          } else if (editor.endpoint == SliderEditorEndpoint.upper) {
            _spineWriter().write(
              runtime.output,
              'Upper endpoint:',
              foreground: colors.foreground,
              closes: true,
            );
          }
          _linearEndpoint = editor.endpoint;
          _linearEditorStarted = true;
        }
      }

      _writeWarningOrMessage(validation, message, messageIsWarning);

      final helpLines = transientHelp ?? editor?.help;
      if (helpLines != null && editor?.helpActive != true) {
        _spineWriter().write(
          runtime.output,
          helpLines.map((line) => line.value).join('\n'),
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
      }

      if (editor != null && !editor.helpActive) {
        final text =
            editor.editable.beforeCaret.value +
            editor.editable.afterCaret.value;
        final spine = _spineWriter();
        spine.write(
          runtime.output,
          'Current text: $text',
          foreground: colors.muted,
          compact: true,
          event: StageEvent.state,
        );
        spine.write(
          runtime.output,
          'Cursor position: ${editor.caret} of ${editor.length} graphemes.',
          foreground: colors.muted,
          compact: true,
          event: StageEvent.state,
          closes: true,
        );
      }
    });
  }

  void _presentSliderRich(SliderProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintSliderRich);
    }
    final editor = projection.editor;
    final modalHelp = editor == null
        ? ProjectionModalHelpPresentation.notModal
        : runtime.presentModalHelp(
            helpActive: editor.helpActive,
            writeHelp: () => runtime.write(
              () => _spineWriter(rich: true).write(
                runtime.output,
                editor.help?.map((line) => line.value).join('\n') ?? '',
                foreground: colors.foreground,
                closes: true,
                prose: true,
              ),
            ),
            repaintPrompt: _repaintSliderRich,
          );
    if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
    runtime.repaintPrompt();
  }

  void _repaintSliderRich() {
    final projection = _sliderProjection;
    if (projection == null) return;
    final spine = _spineWriter(rich: true);
    spine.reset(runtime.output);
    spine.opening(
      runtime.output,
      title: _title,
      body:
          'Value: ${projection.value.isEmpty ? 'not set' : projection.value}.',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    const focusNames = {
      SliderControlFocus.slider: 'Slider',
      SliderControlFocus.edit: 'Edit',
      SliderControlFocus.submit: 'Submit',
    };
    spine.hint(
      runtime.output,
      'Focus: ${focusNames[projection.focus]}. Tab moves; arrows adjust Slider; Enter activates Edit or Submit; F1 opens help; Escape cancels; Ctrl+C interrupts.',
      foreground: colors.foreground,
    );
    final editor = projection.editor;
    if (editor != null) {
      final text =
          editor.editable.beforeCaret.value + editor.editable.afterCaret.value;
      spine.write(
        runtime.output,
        'Editing value: $text',
        foreground: colors.foreground,
        closes: true,
        event: StageEvent.state,
      );
    }
    _writeWarningOrMessage(
      projection.validation,
      projection.message,
      projection.messageIsWarning,
    );
    if (projection.help != null) {
      spine.write(
        runtime.output,
        projection.help!.map((line) => line.value).join('\n'),
        foreground: colors.foreground,
        closes: true,
        prose: true,
      );
    }
    if (_outerHelpWasActive && !projection.helpActive) {
      spine.write(
        runtime.output,
        'Help dismissed.',
        foreground: colors.foreground,
        closes: true,
      );
    }
    _outerHelpWasActive = projection.helpActive;
  }

  void _presentRangeRich(RangeSliderProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRangeRich);
    }
    final editor = projection.editor;
    final modalHelp = editor == null
        ? ProjectionModalHelpPresentation.notModal
        : runtime.presentModalHelp(
            helpActive: editor.helpActive,
            writeHelp: () => runtime.write(
              () => _spineWriter(rich: true).write(
                runtime.output,
                editor.help?.map((line) => line.value).join('\n') ?? '',
                foreground: colors.foreground,
                closes: true,
                prose: true,
              ),
            ),
            repaintPrompt: _repaintRangeRich,
          );
    if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
    runtime.repaintPrompt();
  }

  void _repaintRangeRich() {
    final projection = _rangeProjection;
    if (projection == null) return;
    final spine = _spineWriter(rich: true);
    spine.reset(runtime.output);
    spine.opening(
      runtime.output,
      title: _title,
      body:
          'Lower: ${projection.lower.isEmpty ? 'not set' : projection.lower}; Upper: ${projection.upper.isEmpty ? 'not set' : projection.upper}.',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    const focusNames = {
      RangeSliderControlFocus.lower: 'Lower',
      RangeSliderControlFocus.upper: 'Upper',
      RangeSliderControlFocus.editLower: 'Edit Lower',
      RangeSliderControlFocus.editUpper: 'Edit Upper',
      RangeSliderControlFocus.submit: 'Submit',
    };
    spine.hint(
      runtime.output,
      'Focus: ${focusNames[projection.focus]}. Tab moves; arrows adjust endpoints; Enter activates Edit or Submit; F1 opens help; Escape cancels; Ctrl+C interrupts.',
      foreground: colors.foreground,
    );
    final editor = projection.editor;
    if (editor != null) {
      final text =
          editor.editable.beforeCaret.value + editor.editable.afterCaret.value;
      final endpoint = editor.endpoint == SliderEditorEndpoint.lower
          ? 'Lower'
          : 'Upper';
      spine.write(
        runtime.output,
        'Editing $endpoint endpoint: $text',
        foreground: colors.foreground,
        closes: true,
        event: StageEvent.state,
      );
    }
    _writeWarningOrMessage(
      projection.validation,
      projection.message,
      projection.messageIsWarning,
    );
    if (projection.help != null) {
      spine.write(
        runtime.output,
        projection.help!.map((line) => line.value).join('\n'),
        foreground: colors.foreground,
        closes: true,
        prose: true,
      );
    }
    if (_outerHelpWasActive && !projection.helpActive) {
      spine.write(
        runtime.output,
        'Help dismissed.',
        foreground: colors.foreground,
        closes: true,
      );
    }
    _outerHelpWasActive = projection.helpActive;
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Runs projection Slider behavior through the owned session.
Future<PromptResult<String>> promptProjectionSliderWithSession(
  TerminalSession session, {
  required String label,
  required String minimum,
  required String maximum,
  required String step,
  String? initialValue,
  int? precision,
  String? units,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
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
  if (source is SuppliedAnswer) {
    final value = source.value;
    if (value.isEmpty) {
      return Unavailable('Supplied answer does not satisfy text constraints.');
    }
    final component = ProjectionSlider(
      label,
      minimum: minimum,
      maximum: maximum,
      step: step,
      precision: precision,
      units: units,
    );
    final error = component.validateValue(value);
    return error == null ? Accepted(value) : Unavailable(error);
  }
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
  final adapter = ProjectionSliderSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    isRange: false,
    label: label,
    minimum: minimum,
    maximum: maximum,
    step: step,
    precision: precision,
    units: units,
  );
  adapter.open(initialValue: initialValue ?? '');
  adapter.runtime.startRendering();
  try {
    return await ProjectionSlider(
      label,
      minimum: minimum,
      maximum: maximum,
      step: step,
      initialValue: initialValue,
      precision: precision,
      units: units,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
  } finally {
    adapter.finish();
  }
});

/// Runs projection RangeSlider behavior through the owned session.
Future<PromptResult<(String, String)>> promptProjectionRangeSliderWithSession(
  TerminalSession session, {
  required String label,
  required String minimum,
  required String maximum,
  required String step,
  String minimumGap = '0',
  String? initialLower,
  String? initialUpper,
  int? precision,
  String? units,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<(String, String)>((
  source,
  mode, {
  outputProfile,
  keys,
  session,
}) async {
  if (source is SuppliedAnswer) {
    final parts = source.value.split(',');
    if (parts.length != 2) {
      return Unavailable(
        'Supply Lower,Upper as two decimal values separated by a comma.',
      );
    }
    final component = ProjectionRangeSlider(
      label,
      minimum: minimum,
      maximum: maximum,
      step: step,
      minimumGap: minimumGap,
      precision: precision,
      units: units,
    );
    final error = component.validatePair(parts[0], parts[1]);
    return error == null ? Accepted((parts[0], parts[1])) : Unavailable(error);
  }
  final scripted = source as ScriptedInput;
  final effectiveProfile = _effectiveOutputProfile(scripted, outputProfile);
  final resolution = resolveProjectionInteraction(
    profile: effectiveProfile,
    mode: mode,
    screenReader: session?._screenReader == true,
  );
  final interaction = resolution.interaction;
  if (interaction == null) {
    return Unavailable<(String, String)>(resolution.unavailableReason!);
  }
  final adapter = ProjectionSliderSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    isRange: true,
    label: label,
    minimum: minimum,
    maximum: maximum,
    step: step,
    minimumGap: minimumGap,
    precision: precision,
    units: units,
  );
  adapter.open(
    initialValue: '',
    initialLower: initialLower ?? '',
    initialUpper: initialUpper ?? '',
  );
  adapter.runtime.startRendering();
  try {
    return await ProjectionRangeSlider(
      label,
      minimum: minimum,
      maximum: maximum,
      step: step,
      minimumGap: minimumGap,
      initialLower: initialLower,
      initialUpper: initialUpper,
      precision: precision,
      units: units,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
  } finally {
    adapter.finish();
  }
});
