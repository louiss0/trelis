part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for the
/// Select, Radio and MultiSelect families.
///
/// The adapter owns decoded input, geometry, glyph, colour, wrapping,
/// narrow-terminal presentation, repaint, modal-help and resize coordination.
/// Behavior across the seam submits only semantic choice projections.
final class ProjectionChoiceSessionAdapter<T> implements PromptSurface {
  ProjectionChoiceSessionAdapter({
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
    required List<Choice<T>> choices,
    required this.defaultReferences,
    required this.initialSelectedReferences,
    required this.min,
    required this.max,
    this.presentation,
    this.transcript,
  }) : choices = List.unmodifiable(choices),
       runtime = ProjectionSessionRuntime(
         output: output,
         keys: keys,
         session: session,
         profile: profile,
         interaction: interaction,
         resizeObserver: resizeObserver,
       );

  static const _decoding = PromptInputDecoding(
    gestureChords: true,
    editingControlKeys: false,
  );

  /// The shared runtime seam: coordinated writing, modal help, resize repaint
  /// and writer-failure propagation.
  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final String label;
  final ChoiceProjectionKind kind;
  final List<Choice<T>> choices;
  final Set<int> defaultReferences;
  final Set<int> initialSelectedReferences;
  final int? min;
  final int? max;
  final ChoicePresentationConfig? presentation;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  _StructureSpine? _spine;
  ChoiceProjection<T>? _projection;
  bool _hintShown = false;
  bool _helpActive = false;

  List<ChoiceProjectionOption<T>> get _options => [
    for (final choice in choices)
      ChoiceProjectionOption<T>(
        value: choice.value,
        label: DisplayText.from(choice.label),
        disabledReason: choice.disabledReason == null
            ? null
            : DisplayText.from(choice.disabledReason!),
      ),
  ];

  ChoiceProjection<T> _initialProjection() {
    final visible = [
      for (var index = 0; index < choices.length; index++) index + 1,
    ];
    var focus = 0;
    if (kind == ChoiceProjectionKind.multiSelect) {
      focus = visible.isEmpty ? 0 : visible.first;
    } else {
      final defaultIndex = choices.indexWhere(
        (choice) => defaultReferences.contains(choices.indexOf(choice) + 1),
      );
      var index = defaultIndex;
      if (index < 0) {
        index = choices.indexWhere((choice) => choice.disabledReason == null);
      }
      if (index < 0 && choices.isNotEmpty) index = 0;
      focus = index < 0 ? 0 : index + 1;
    }
    return ChoiceProjection<T>(
      label: DisplayText.from(label),
      kind: kind,
      options: _options,
      visibleReferences: visible,
      focusReference: focus,
      defaultReferences: defaultReferences,
      selectedReferences: initialSelectedReferences,
      page: 0,
      pageSize: 10,
      filter: '',
      stage: ChoiceProjectionStage.choices,
    );
  }

  String get _hint {
    if (kind == ChoiceProjectionKind.multiSelect) {
      return interaction == PromptSurfaceInteraction.rich
          ? 'Up/Down navigate; Space toggles; Enter submits; / filters; Ctrl+A select visible; Ctrl+X clear visible; Ctrl+R review; F1 help; Escape cancels; Ctrl+C interrupts.'
          : 'Enter a choice number to toggle. /done, /selected, /filter, /select-visible, /clear-visible, /next, /previous, /help and /cancel are exact commands. /help opens help. /cancel cancels. Quote commands with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing.';
    }
    return interaction == PromptSurfaceInteraction.rich
        ? 'Up/Down navigate; Enter accepts the focused enabled choice. F1 help; Escape cancels; Ctrl+C interrupts.'
        : r'Enter a stable choice number to accept it. /next, /previous, /help and /cancel are exact commands. /help opens help. /cancel cancels. Quote commands with a backslash; double a leading backslash. Identified paste is literal.';
  }

  void open() {
    final width = profile == null ? null : _textInputWidth(profile!);
    _spine = _structureSpine(
      profile,
      structure: structure,
      width: width,
      background: colors.background,
      border: colors.border,
      rich: interaction == PromptSurfaceInteraction.rich,
      session: runtime.session,
    );
    _projection = _initialProjection();
    runtime.write(() => _drawFrame(_projection!));
    if (interaction == PromptSurfaceInteraction.rich) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    transcript?._event(TextInputPresentationEventKind.opened, text: label);
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) return const PromptInputEndedEvent();
      final event = decodePromptInputKey(key, _decoding);
      final editing =
          interaction != PromptSurfaceInteraction.rich ||
          _projection?.stage == ChoiceProjectionStage.filter;
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          editing &&
          !_helpActive) {
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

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

  /// Paints the complete semantic choice frame using theme-owned structure,
  /// geometry, glyph, colour and measurement policy.
  void _drawFrame(ChoiceProjection<T> projection) {
    final spine = _spine!;
    spine.width = profile == null ? null : _textInputWidth(profile!);
    spine.reset(runtime.output);
    final visible = [
      for (final reference in projection.visibleReferences) reference - 1,
    ];
    if (kind == ChoiceProjectionKind.multiSelect) {
      final hidden = projection.selectedReferences
          .where(
            (reference) => !projection.visibleReferences.contains(reference),
          )
          .length;
      spine.heading(
        runtime.output,
        DisplayText.from(
          '$label MultiSelect: ${projection.selectedReferences.length} selected, $hidden hidden selected; ${visible.length} results. Minimum $min${max == null ? '' : ', maximum $max'}.',
        ).value,
        foreground: colors.foreground,
      );
    } else {
      spine.heading(
        runtime.output,
        DisplayText.from(
          '$label ${kind == ChoiceProjectionKind.radio ? 'Radio' : 'Select'}: ${choices.length} choices.',
        ).value,
        foreground: colors.foreground,
      );
    }
    if (kind == ChoiceProjectionKind.multiSelect
        ? visible.isEmpty
        : choices.isEmpty) {
      _writeStyled(
        kind == ChoiceProjectionKind.multiSelect
            ? 'No matching choices.'
            : 'No choices available.',
        colors.warning,
        event: StageEvent.warning,
      );
    }
    final linear = interaction != PromptSurfaceInteraction.rich;
    final pageSize = projection.pageSize;
    final shown = linear
        ? visible.skip(projection.page * pageSize).take(pageSize).toList()
        : visible;
    if (linear && visible.isNotEmpty) {
      _writeStyled(
        'Page ${projection.page + 1} of ${(visible.length + pageSize - 1) ~/ pageSize}.',
        colors.muted,
        event: StageEvent.state,
      );
    }
    if (shown.isNotEmpty) spine.breathingRow(runtime.output);
    for (final index in shown) {
      final choice = choices[index];
      final focused = kind == ChoiceProjectionKind.multiSelect
          ? interaction == PromptSurfaceInteraction.rich &&
                projection.focusReference == index + 1
          : projection.focusReference == index + 1;
      _writeChoiceRow(
        runtime.output,
        _ChoiceRow(
          reference: index + 1,
          label: choice.label,
          radio: kind == ChoiceProjectionKind.radio,
          checked: kind == ChoiceProjectionKind.multiSelect
              ? projection.selectedReferences.contains(index + 1)
              : null,
          focused: focused,
          isDefault: projection.defaultReferences.contains(index + 1),
          disabledReason: choice.disabledReason,
          presentation: presentation,
        ),
        width: spine.width,
        foreground: focused ? colors.accent : colors.foreground,
        colors: colors,
        profile: profile,
        structure: structure,
        spine: spine,
      );
    }
    if (spine.encloses || !_hintShown) {
      spine.hint(runtime.output, _hint, foreground: colors.muted);
      _hintShown = true;
    }
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null || projection.helpActive) return;
    if (projection.submission != null && projection.submission!.accepted) {
      return;
    }
    _drawFrame(projection);
  }

  void _writeReview(ChoiceProjection<T> projection) {
    _writeStyled(
      'Selected: ${projection.selectedReferences.length}.',
      colors.foreground,
    );
    for (var index = 0; index < choices.length; index++) {
      if (!projection.selectedReferences.contains(index + 1)) continue;
      _writeStyled(
        '${index + 1}. ${choices[index].label}${projection.visibleReferences.contains(index + 1) ? '' : ' [hidden]'}',
        colors.foreground,
      );
    }
  }

  void _writeSequentialEntry(ChoiceProjection<T> projection) {
    final entry = projection.entry;
    if (entry == null) return;
    final text = entry.beforeCaret.value + entry.afterCaret.value;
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
  }

  /// Paints the rich filter editor row. Width measurement, display-safe
  /// mapping, caret placement and narrow-terminal scrolling are renderer facts.
  void _writeRichFilterEntry(ChoiceProjection<T> projection) {
    final entry = projection.entry;
    if (entry == null) return;
    final text = entry.beforeCaret.value + entry.afterCaret.value;
    final chars = text.characters.toList();
    final caret = projection.caret.clamp(0, chars.length);
    final displayMap = TextDisplayMap(text);
    final ascii = _structureAscii(profile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final width = profile == null ? null : _textInputWidth(profile!);
    var start = 0;
    var end = chars.length;
    if (width != null) {
      final budget = (width - liveCells - 2).clamp(0, _textInputTotalWidthCap);
      int cells(int index) => displayMap.entries[index].cellWidth;
      var used = displayMap.caretCells(caret);
      while (start < caret && used > budget) {
        used -= cells(start++);
      }
      end = caret;
      while (end < chars.length && used + cells(end) <= budget) {
        used += cells(end++);
      }
    }
    runtime.output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}'
      '${_colorText(displayMap.displayBetween(start, caret), colors.foreground, colors.background, profile)}'
      '\x1b[s'
      '${_colorText(displayMap.displayBetween(caret, end), colors.foreground, colors.background, profile)}'
      '${end < chars.length ? '>' : ''}\x1b[u',
    );
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! ChoiceProjection<T>) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Choice behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    _helpActive = projection.helpActive;
    final entry = projection.entry;
    transcript?._view(
      TextInputCurrentView(
        text: entry == null
            ? (projection.focusReference == 0
                  ? ''
                  : choices[projection.focusReference - 1].label)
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

    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          _writeEvent(
            projection.help?.map((line) => line.value).join('\n') ?? '',
            closes: true,
          );
        },
        repaintPrompt: interaction == PromptSurfaceInteraction.rich
            ? _repaintRich
            : () {},
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
      if (modalHelp ==
          ProjectionModalHelpPresentation.dismissalConsumedProjection) {
        return;
      }

      if (submission != null && submission.accepted) {
        if (kind != ChoiceProjectionKind.multiSelect) {
          final reference = submission.references.first;
          _writeStyled(
            'Accepted: ${choices[reference - 1].label}.',
            colors.success,
            closes: interaction != PromptSurfaceInteraction.rich,
            event: StageEvent.result,
          );
        }
        return;
      }

      final transcriptHelp = projection.transcriptHelp;
      if (transcriptHelp != null) {
        _writeEvent(
          transcriptHelp.map((line) => line.value).join('\n'),
          closes: true,
        );
      }
      if (projection.filterPrompt) {
        _writeStyled('Enter filter text (empty clears):', colors.muted);
      }
      final validation = projection.validation?.value;
      if (validation != null) {
        if (projection.validationIsPlain) {
          runtime.output.writeln(validation);
        } else if (projection.validationIsNotice) {
          _writeEvent(
            validation,
            closes: true,
            compact: true,
            event: StageEvent.warning,
          );
        } else {
          _writeStyled(
            validation,
            colors.warning,
            closes:
                kind != ChoiceProjectionKind.multiSelect &&
                interaction != PromptSurfaceInteraction.rich,
            event: StageEvent.warning,
          );
        }
      }
      final stateChange = projection.stateChange;
      if (stateChange != null) {
        _writeStyled(
          '${stateChange.label.value}: ${stateChange.checked ? 'checked' : 'unchecked'}.',
          stateChange.checked ? colors.success : colors.muted,
          event: StageEvent.state,
        );
      }
      if (projection.reviewRequested) _writeReview(projection);
      if (projection.redrawFrame) _drawFrame(projection);
      if (projection.entry != null && projection.entryVisible) {
        if (interaction == PromptSurfaceInteraction.rich) {
          _writeRichFilterEntry(projection);
        } else {
          _writeSequentialEntry(projection);
        }
      }
    });
  }

  void finish() {
    runtime.finishRendering();
  }
}

List<({T value, String label, String? disabledReason})> _projectionChoices<T>(
  List<Choice<T>> choices,
) => [
  for (final choice in choices)
    (
      value: choice.value,
      label: choice.label,
      disabledReason: choice.disabledReason,
    ),
];

/// Runs projection-based Select or Radio behavior through the owned session.
Future<PromptResult<T>> promptProjectionSingleChoiceWithSession<T>(
  TerminalSession session, {
  required String label,
  required ChoiceProjectionKind kind,
  required List<Choice<T>> choices,
  T? defaultValue,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final behavior = ProjectionSingleChoice<T>(
    label,
    _projectionChoices(choices),
    kind: kind,
    defaultValue: defaultValue,
    supplementaryHelp: supplementaryHelp,
  );
  return session._promptRunner<T>((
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
    final defaultReferences = <int>{
      if (defaultValue != null)
        choices.indexWhere((choice) => choice.value == defaultValue) + 1,
    }..remove(0);
    final adapter = ProjectionChoiceSessionAdapter<T>(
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
      choices: choices,
      defaultReferences: defaultReferences,
      initialSelectedReferences: const {},
      min: null,
      max: null,
      presentation: presentation,
      transcript: scripted.transcript,
    );
    adapter.open();
    adapter.runtime.startRendering();
    try {
      final result = await behavior.prompt(adapter);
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
      return result;
    } finally {
      adapter.finish();
    }
  });
}

/// Runs projection-based MultiSelect behavior through the owned session.
Future<PromptResult<List<T>>> promptProjectionMultiSelectWithSession<T>(
  TerminalSession session, {
  required String label,
  required List<Choice<T>> choices,
  List<T> defaultValues = const [],
  List<T>? initialSelection,
  int min = 0,
  int? max,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final effectiveInitialSelection = initialSelection ?? defaultValues;
  final behavior = ProjectionMultiSelect<T>(
    label,
    _projectionChoices(choices),
    defaultValues: defaultValues,
    initialSelection: effectiveInitialSelection,
    min: min,
    max: max,
    allowDisabledDefaults: presentation != null,
    supplementaryHelp: supplementaryHelp,
  );
  return session._promptRunner<List<T>>((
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
      return Unavailable<List<T>>(resolution.unavailableReason!);
    }
    final adapter = ProjectionChoiceSessionAdapter<T>(
      output: scripted.output,
      keys: keys!,
      session: session,
      profile: effectiveProfile,
      resizeObserver: scripted.resizeObserver,
      colors: colors,
      structure: structure,
      interaction: interaction,
      label: label,
      kind: ChoiceProjectionKind.multiSelect,
      choices: choices,
      defaultReferences: {
        for (var index = 0; index < choices.length; index++)
          if (defaultValues.contains(choices[index].value)) index + 1,
      },
      initialSelectedReferences: {
        for (var index = 0; index < choices.length; index++)
          if (effectiveInitialSelection.contains(choices[index].value))
            index + 1,
      },
      min: min,
      max: max,
      presentation: presentation,
      transcript: scripted.transcript,
    );
    adapter.open();
    adapter.runtime.startRendering();
    try {
      final result = await behavior.prompt(adapter);
      final transcript = scripted.transcript;
      if (transcript != null) {
        if (result is Cancelled<List<T>>) {
          transcript._event(TextInputPresentationEventKind.cancelled);
        } else if (result is Interrupted<List<T>>) {
          transcript._event(TextInputPresentationEventKind.interrupted);
        } else if (result is InputEnded<List<T>>) {
          transcript._event(TextInputPresentationEventKind.inputEnded);
        }
      }
      return result;
    } finally {
      adapter.finish();
    }
  });
}
