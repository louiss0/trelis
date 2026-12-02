part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for keypress
/// capture.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. Every
/// byte it writes reuses the same structural primitives the compatibility
/// implementation uses, so the projection path can be compared byte-for-byte
/// against the legacy path it replaces.
final class _ProjectionKeypressSessionAdapter implements PromptSurface {
  _ProjectionKeypressSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.requireObservation,
    required this.capture,
    this.transcript,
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
  final String label;
  final bool requireObservation;
  final NativeConsoleCaptureControl? capture;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  /// The stage spine shared by the introduction, occurrence lines and review
  /// repaints, exactly as the compatibility implementation shares it.
  _StructureSpine? _spine;
  KeyCaptureProjection? _projection;
  bool _helpOpen = false;

  /// The input decoding profile for this capture prompt. Capture decoding
  /// applies while the workflow reads action-stage or armed-candidate input;
  /// an active editing round always decodes as ordinary single-line editing
  /// because its command and declaration entries are line editing, exactly
  /// as the compatibility implementation interprets the same bytes in
  /// context.
  PromptInputDecoding get decoding =>
      interaction == PromptSurfaceInteraction.rich &&
          _projection?.editor == null
      ? PromptInputDecoding.capture
      : PromptInputDecoding.singleLine;

  _StructureSpine _spineInstance() => _spine ??= _structureSpine(
    profile,
    structure: structure,
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    rich: interaction == PromptSurfaceInteraction.rich,
    session: runtime.session,
  );

  void write(
    String text,
    TerminalColor foreground, {
    bool closes = false,
    StageEvent event = StageEvent.body,
  }) => _spineInstance().write(
    runtime.output,
    text,
    foreground: foreground,
    closes: closes,
    event: event,
  );

  ({String title, String guidance}) get focusedAction => (
    title: '$label:',
    guidance: interaction == PromptSurfaceInteraction.rich
        ? 'c capture; d declare; r remove last; x clear; Enter submit; F1 help; Escape cancel.'
        : '/capture, /declare, /remove, /clear, /done, /help, /cancel.',
  );

  void open() {
    runtime.write(() {
      _writeStructureIntro(
        _spineInstance(),
        runtime.output,
        parts: focusedAction,
        foreground: colors.foreground,
      );
    });
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      // An armed capture is an input-observation fact: while the workflow
      // waits for its candidate the native console reader produces observed
      // capture records. The projection carries the armed state; this seam
      // propagates it to acquisition machinery.
      capture?.armed = _projection?.armed == true;
      final key = await runtime.keys.next();
      capture?.armed = false;
      if (key == null) {
        return const PromptInputEndedEvent();
      }
      final event = decodePromptInputKey(key, decoding);
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          _projection?.editor != null) {
        // A completed editing round ends its own line before the workflow
        // interprets the entry, exactly as the shared editor does.
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  String get reviewText =>
      'Review: ${_projection!.gestures.isEmpty ? "empty" : _projection!.gestures.map((g) => "${g.modifiers.map((m) => m.name).join('+')} ${g.key} (${g.provenance.name})").join(', ')}';

  void review() {
    _spineInstance().reset(runtime.output);
    write(reviewText, colors.foreground, closes: true);
  }

  /// Writes one editing-round event through a fresh spine, matching the
  /// shared editor's event writer.
  void writeEvent(
    String text, {
    bool closes = false,
    bool compact = false,
    StageEvent event = StageEvent.body,
  }) {
    final activeProfile = profile;
    _StructureSpine(
      structure: structure,
      ascii: _structureAscii(activeProfile),
      width: activeProfile == null ? null : _textInputWidth(activeProfile),
      background: colors.background,
      border: colors.border,
      outputProfile: activeProfile,
    ).write(
      runtime.output,
      text,
      foreground: colors.muted,
      closes: closes,
      compact: compact,
      event: event,
      prose: true,
    );
  }

  /// Renders the sequential editing-round state lines.
  void writeEditorState(KeyCaptureEditorState editor) {
    final activeProfile = profile;
    final freshSpine = _StructureSpine(
      structure: structure,
      ascii: _structureAscii(activeProfile),
      width: activeProfile == null ? null : _textInputWidth(activeProfile),
      background: colors.background,
      border: colors.border,
      outputProfile: activeProfile,
    );
    final text = editor.beforeCaret.value + editor.afterCaret.value;
    freshSpine.write(
      runtime.output,
      'Current text: ${DisplayText.from(text).value}',
      foreground: colors.muted,
      compact: true,
      event: StageEvent.state,
    );
    freshSpine.write(
      runtime.output,
      'Cursor position: ${editor.caret} of ${editor.length} graphemes.',
      foreground: colors.muted,
      compact: true,
      event: StageEvent.state,
      closes: true,
    );
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! KeyCaptureProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Keypress behavior submitted an unknown projection.',
      );
    }
    final previous = _projection;
    final helpOpened =
        projection.helpActive && !(previous?.helpActive ?? false);
    final helpDismissed =
        !projection.helpActive && (previous?.helpActive ?? false);
    _projection = projection;

    runtime.write(() {
      // Modal help transitions are session-coordinated. Capture help never
      // owns the alternate screen: it is transcript help in every
      // interaction form, matching the component contract.
      if (helpOpened) {
        runtime.session?._openModalHelp(useAlternateScreen: false);
        _helpOpen = true;
        write(
          projection.help?.map((line) => line.value).join('\n') ?? '',
          colors.muted,
        );
      }

      final occurrence = projection.occurrence;
      if (occurrence is KeyCaptureHelpDismissedOccurrence) {
        void repaintFocusedAction() => write(
          '${focusedAction.title} ${focusedAction.guidance}',
          colors.foreground,
        );
        final activeSession = runtime.session;
        if (activeSession != null) {
          activeSession._dismissModalHelp(
            showTranscriptDismissal: true,
            repaintPrompt: repaintFocusedAction,
          );
        } else {
          write('Help dismissed.', colors.muted);
          repaintFocusedAction();
        }
        _helpOpen = false;
        return;
      }
      if (_helpOpen && !helpDismissed) {
        // Help owns output while it is open.
        return;
      }

      // Editor rounds render their sequential state lines after any step
      // output the round produced.
      if (occurrence is KeyCaptureEditorNoticeOccurrence) {
        writeEvent(
          occurrence.message,
          closes: true,
          compact: true,
          event: StageEvent.warning,
        );
      } else if (occurrence is KeyCaptureEditorHelpOccurrence) {
        writeEvent(occurrence.text, closes: true);
      }
      final editor = projection.editor;
      if (editor != null) {
        writeEditorState(editor);
        return;
      }

      // Workflow occurrences write their lines before the review repaint.
      if (occurrence is KeyCaptureArmedOccurrence) {
        write(
          interaction == PromptSurfaceInteraction.rich
              ? 'Capture next gesture; Escape cancels capture and returns to review. F1 is a candidate while capture is armed.'
              : 'Capture next gesture; Escape cancels capture and returns to review. /help is captured as a gesture rather than opening help.',
          colors.muted,
        );
        return;
      }
      if (occurrence is KeyCaptureDeclarationPromptOccurrence) {
        write(
          'Enter a declaration (for example Ctrl+A). Declarations are unverified; Ctrl+C and Escape are reserved.',
          colors.muted,
        );
        return;
      }
      if (occurrence is KeyCaptureNotACommandOccurrence) {
        write(
          'Use an action command.',
          colors.error,
          event: StageEvent.warning,
        );
        return;
      }
      if (occurrence is KeyCaptureCancelledOccurrence) {
        write('Capture cancelled.', colors.muted);
      } else if (occurrence is KeyCaptureCapturedOccurrence) {
        if (occurrence.ambiguous) {
          write(
            'Modifiers are ambiguous in this input stream.',
            colors.warning,
            event: StageEvent.warning,
          );
        }
      } else if (occurrence is KeyCaptureUnavailableOccurrence) {
        write('Gesture unavailable.', colors.error, event: StageEvent.warning);
      } else if (occurrence is KeyCaptureDeclarationResolvedOccurrence) {
        final error = occurrence.error;
        if (error != null) {
          write(error, colors.error, closes: true, event: StageEvent.warning);
        }
      } else if (occurrence is KeyCaptureSubmitEmptyOccurrence) {
        write(
          'Capture or declare a gesture first.',
          colors.error,
          closes: true,
          event: StageEvent.warning,
        );
        return;
      } else if (occurrence is KeyCaptureSubmitObservationOccurrence) {
        write(
          'Observation required; ambiguous or declared input cannot be accepted.',
          colors.error,
          closes: true,
          event: StageEvent.warning,
        );
        return;
      }
      review();
    });
  }

  void finish() {
    if (_helpOpen) {
      runtime.session?._abortModalHelp();
      _helpOpen = false;
    }
  }
}

/// Runs the projection-based keypress behavior through the owned session.
Future<PromptResult<KeyGesture>> promptProjectionKeypressWithSession(
  TerminalSession session, {
  required String label,
  bool requireObservation = false,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  final capture = NativeConsoleCaptureControl();
  return session._promptRunner<KeyGesture>((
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
      return Unavailable<KeyGesture>(resolution.unavailableReason!);
    }
    final adapter = _ProjectionKeypressSessionAdapter(
      output: scripted.output,
      keys: keys!,
      session: session,
      profile: effectiveProfile,
      resizeObserver: scripted.resizeObserver,
      colors: colors,
      structure: structure,
      interaction: interaction,
      label: label,
      requireObservation: requireObservation,
      capture: capture,
      transcript: scripted.transcript,
    );
    adapter.open();
    try {
      return await ProjectionKeypress(
        label,
        requireObservation: requireObservation,
        supplementaryHelp: supplementaryHelp,
      ).prompt(adapter);
    } finally {
      adapter.finish();
    }
  }, capture: capture);
}

/// Session-backed adapter implementing the prompt-surface seam for keybind
/// capture. Rich interaction renders the symbol-cell stage in place; linear
/// interaction delegates to the text-input rendering the declaration entry
/// shares with ordinary text prompts.
final class _ProjectionKeybindSessionAdapter implements PromptSurface {
  _ProjectionKeybindSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.modifiers,
    required this.symbols,
    required this.modifierKeyLimit,
    required this.keyLimit,
    required this.cellFrame,
    required this.instructions,
    this.transcript,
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
  final String label;
  final List<String> modifiers;
  final List<String> symbols;
  final int modifierKeyLimit;
  final int keyLimit;
  final CronCellFrame cellFrame;
  final InstructionDisplay instructions;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  /// The linear declaration entry delegates its rendering to the text-input
  /// adapter the migration already proves byte-equivalent.
  ProjectionTextInputSessionAdapter? _linearAdapter;

  KeybindProjection? _projection;
  var _opened = false;
  var _helpOpen = false;
  var _helpUsedAltScreen = false;

  PromptInputDecoding get decoding =>
      interaction == PromptSurfaceInteraction.rich
      ? const PromptInputDecoding(
          gestureChords: true,
          editingControlKeys: false,
        )
      : PromptInputDecoding.singleLine;

  ProjectionTextInputSessionAdapter linearAdapter() =>
      _linearAdapter ??= ProjectionTextInputSessionAdapter(
        output: runtime.output,
        keys: runtime.keys,
        session: runtime.session,
        profile: profile,
        resizeObserver: runtime.resizeObserver,
        colors: colors,
        structure: structure,
        interaction: interaction,
        label: '$label (gesture declaration like Ctrl+B)',
        required: true,
        maxLength: null,
        instructions: instructions,
        transcript: transcript,
      );

  void open() {
    if (interaction == PromptSurfaceInteraction.rich) return;
    linearAdapter().open();
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (interaction != PromptSurfaceInteraction.rich) {
      return linearAdapter().nextEvent();
    }
    try {
      final key = await runtime.keys.next();
      if (key == null) {
        return const PromptInputEndedEvent();
      }
      return decodePromptInputKey(key, decoding);
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  // -- Rich symbol-cell rendering ----------------------------------------
  //
  // The rendering below interprets immutable cell projections through the
  // same structural primitives the compatibility implementation uses. All
  // cursor choreography, measurement and structural interpretation is
  // rendering ownership; the projection carries only cells, focus, region
  // size, help and notices.

  var cursorBelowTop = 0;
  var regionTop = 0;
  var regionRows = 0;
  var caretRegionRow = 0;
  var caretColumn = 0;
  var lastPendingRows = 0;

  _StructureSpine? _spine;

  _StructureSpine _spineInstance() => _spine ??= _structureSpine(
    profile,
    structure: structure,
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    rich: true,
    session: runtime.session,
  );

  int bottomRow() =>
      _spineInstance()._lines +
      (runtime.session?._promptTranscriptRowCount ?? 0);

  void moveCursorTo(int row) {
    final delta = row - cursorBelowTop;
    if (delta > 0) {
      runtime.output.write('\x1b[${delta}B');
    } else if (delta < 0) {
      runtime.output.write('\x1b[${-delta}A');
    }
    runtime.output.write('\r');
    cursorBelowTop = row;
  }

  void parkBelowRegion() => moveCursorTo(bottomRow());

  void positionCaret() {
    moveCursorTo(regionTop + caretRegionRow);
    if (caretColumn > 0) runtime.output.write('\x1b[${caretColumn}C');
  }

  String cue() {
    final projection = _projection!;
    return 'cell ${projection.focus + 1}/${projection.cells.length} · '
        '${projection.cells[projection.focus] ?? 'unset'} · '
        '${projection.focus < projection.modifierCells ? 'modifier' : 'key'}';
  }

  ({String open, String close}) rowFrame({required bool focused}) {
    final square = cellFrame == CronCellFrame.square;
    if (!focused) {
      return (open: square ? '[ ' : '( ', close: square ? ' ]' : ' )');
    }
    final markers = _spineInstance().ascii ? ('>', '<') : ('→', '←');
    return (
      open: '${square ? '[' : '('}${markers.$1}',
      close: '${markers.$2}${square ? ']' : ')'}',
    );
  }

  ({String text, int start}) tailWindow(TextDisplayMap map, int budget) {
    var used = 0;
    final tail = <String>[];
    var start = map.entries.length;
    for (var i = map.entries.length - 1; i >= 0; i--) {
      final entry = map.entries[i];
      if (used + entry.cellWidth > budget) break;
      used += entry.cellWidth;
      tail.insert(0, entry.original);
      start = i;
    }
    return (text: tail.join(), start: start);
  }

  ({String text}) fitInner(String inner, int innerBudget) {
    final map = TextDisplayMap(inner);
    if (map.cellWidth <= innerBudget) return (text: inner);
    if (innerBudget <= 0) return (text: '');
    final ellipsis = _spineInstance().ascii ? '...' : '…';
    final ellipsisCells = TextDisplayMap(ellipsis).cellWidth;
    if (ellipsisCells >= innerBudget) {
      return (text: tailWindow(map, innerBudget).text);
    }
    return (
      text: '$ellipsis${tailWindow(map, innerBudget - ellipsisCells).text}',
    );
  }

  ({String text, int caretCells}) rowToken(
    String inner, {
    required bool focused,
  }) {
    final frame = rowFrame(focused: focused);
    final openCells = TextDisplayMap(frame.open).cellWidth;
    final budget = _spineInstance().bodyWriteWidth;
    String shown;
    int innerCaret;
    if (budget == null) {
      shown = inner;
      innerCaret = TextDisplayMap(inner).cellWidth;
    } else {
      final fixed = openCells + TextDisplayMap(frame.close).cellWidth;
      final map = TextDisplayMap(inner);
      if (fixed + map.cellWidth <= budget) {
        shown = inner;
        innerCaret = map.cellWidth;
      } else {
        shown = fitInner(inner, budget - fixed).text;
        innerCaret = TextDisplayMap(shown).cellWidth;
      }
    }
    return (
      text: '${frame.open}$shown${frame.close}',
      caretCells: openCells + innerCaret,
    );
  }

  int rowPrefixCells() =>
      structurePrefixCells(structure, ascii: _spineInstance().ascii);

  String roleLabelRow(
    List<({int start, int width, String label})> placements,
    int? limit,
  ) {
    final line = StringBuffer();
    var textEnd = 0;
    var minStart = 0;
    for (final p in placements) {
      var start =
          p.start +
          (p.width > p.label.length ? (p.width - p.label.length) ~/ 2 : 0);
      if (start < minStart) start = minStart;
      var label = p.label;
      if (limit != null && start + label.length > limit) {
        final room = limit - start;
        if (room <= 0) break;
        label = label.substring(0, room);
      }
      line
        ..write(' ' * (start - textEnd))
        ..write(label);
      textEnd = start + label.length;
      minStart = textEnd + 1;
    }
    return line.toString().trimRight();
  }

  ({List<String> lines, List<String> tokens, int caretLine, int caretColumn})
  layoutCellRows() {
    final projection = _projection!;
    final cells = projection.cells;
    final focus = projection.focus;
    final modifierCells = projection.modifierCells;
    final tokens = <({String text, int caretCells})>[
      for (var i = 0; i < cells.length; i++)
        rowToken(cells[i] ?? ' ', focused: i == focus),
    ];
    final tokenTexts = [for (final token in tokens) token.text];
    final budget = _spineInstance().bodyWriteWidth;
    if (budget == null) {
      var column = 0;
      var caretColumn = 0;
      final placements = <({int start, int width, String label})>[];
      for (var t = 0; t < tokens.length; t++) {
        if (t > 0) column += 1;
        if (t == focus) caretColumn = column + tokens[t].caretCells;
        final width = TextDisplayMap(tokens[t].text).cellWidth;
        placements.add((
          start: column,
          width: width,
          label: t < modifierCells ? 'modifier' : 'key',
        ));
        column += width;
      }
      return (
        lines: [tokenTexts.join(' '), roleLabelRow(placements, null)],
        tokens: tokenTexts,
        caretLine: 0,
        caretColumn: rowPrefixCells() + caretColumn,
      );
    }
    final lines = <String>[];
    final line = StringBuffer();
    final placements = <({int start, int width, String label})>[];
    var used = 0;
    var started = false;
    var caretLine = 0;
    var caretColumn = 0;
    void flushRow() {
      lines
        ..add(line.toString())
        ..add(roleLabelRow(placements, budget));
      line.clear();
      placements.clear();
      used = 0;
      started = false;
    }

    for (var t = 0; t < tokens.length; t++) {
      final token = tokens[t];
      final tokenCells = TextDisplayMap(token.text).cellWidth;
      if (started && used + 1 + tokenCells > budget) flushRow();
      final startColumn = started ? used + 1 : 0;
      if (t == focus) {
        caretLine = lines.length;
        caretColumn = startColumn + token.caretCells;
      }
      if (started) {
        line.write(' ');
        used += 1;
      }
      line.write(token.text);
      placements.add((
        start: startColumn,
        width: tokenCells,
        label: t < modifierCells ? 'modifier' : 'key',
      ));
      used += tokenCells;
      started = true;
    }
    if (started) flushRow();
    return (
      lines: lines,
      tokens: tokenTexts,
      caretLine: caretLine,
      caretColumn: rowPrefixCells() + caretColumn,
    );
  }

  ({List<String> lines, int caretLine, int caretColumn}) renderRegion() {
    final layout = layoutCellRows();
    final buffer = StringBuffer();
    final savedLines = _spineInstance()._lines;
    final savedOpen = _spineInstance()._open;
    final savedClosed = _spineInstance()._closed;
    final savedPendingClose = _spineInstance()._pendingClose;
    _spineInstance()._open = true;
    _spineInstance()._closed = false;
    _spineInstance()._pendingClose = false;
    try {
      for (var i = 0; i < layout.lines.length; i++) {
        _spineInstance().write(
          buffer,
          layout.lines[i],
          foreground: i.isOdd ? colors.muted : colors.foreground,
          atomicText: i.isOdd ? const <String>[] : layout.tokens,
        );
      }
      _spineInstance().write(buffer, cue(), foreground: colors.foreground);
      _spineInstance().hint(
        buffer,
        _resolvedInstructions(instructions) == InstructionDisplay.hidden
            ? 'Enter submits; F1 opens help.'
            : 'Tab/Shift-Tab move; Up/Down change; + adds, - removes; '
                  'Enter submits; F1 help; Esc cancels.',
        foreground: colors.foreground,
      );
    } finally {
      _spineInstance()._lines = savedLines;
      _spineInstance()._open = savedOpen;
      _spineInstance()._closed = savedClosed;
      _spineInstance()._pendingClose = savedPendingClose;
    }
    final rendered = buffer.toString().split('\n');
    if (rendered.isNotEmpty && rendered.last.isEmpty) rendered.removeLast();
    return (
      lines: rendered,
      caretLine: layout.caretLine,
      caretColumn: layout.caretColumn,
    );
  }

  void showNow() {
    final out = runtime.output;
    final geometry = profile?.geometry;
    if (geometry != null) runtime.session?._setPromptGeometry(geometry);
    if (cursorBelowTop > 0 || bottomRow() > 0) moveCursorTo(bottomRow());
    _spineInstance().reset(out);
    _spineInstance().opening(
      out,
      title: '$label.',
      body: '',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    regionTop = _spineInstance()._lines;
    final region = renderRegion();
    out.write('${region.lines.join('\n')}\n');
    _spineInstance().countRows(region.lines.length);
    regionRows = region.lines.length;
    caretRegionRow = region.caretLine;
    caretColumn = region.caretColumn;
    cursorBelowTop = regionTop + region.lines.length;
    out.write('\r');
    positionCaret();
  }

  void Function()? _stopWatchingResize;

  void show() {
    final sessionRef = runtime.session;
    if (sessionRef == null) {
      showNow();
    } else {
      sessionRef._writeShared(showNow);
    }
  }

  /// Starts resize observation for the live cell stage. Resize is a terminal
  /// fact: the observer updates the interpreted geometry and the stage
  /// repaints in full, while the projection the behavior submitted is
  /// unchanged.
  void startResizeObservation() {
    if (_stopWatchingResize != null) return;
    var observer = runtime.resizeObserver;
    if (observer == null) return;
    // A resize observer may expose a single-subscription notification
    // stream; forward the hints onto a broadcast stream so this stage and
    // any session machinery can share the observation.
    final resizeEvents = StreamController<void>.broadcast();
    final resizeForward = observer.notifications.listen(
      (_) => resizeEvents.add(null),
      onError: (_, _) {},
      onDone: resizeEvents.close,
    );
    observer = _ForwardedResizeObserver(resizeEvents.stream, observer);
    final stop = _watchIdleResize(
      observer: observer,
      profile: () => runtime.profile,
      onGeometry: (resized) {
        runtime.profile = resized;
        _spine?.width = _textInputWidth(resized);
      },
      repaint: show,
      keys: runtime.keys,
      helpOpen: () => _helpOpen,
    );
    _stopWatchingResize = () {
      stop();
      resizeForward.cancel();
      resizeEvents.close();
    };
  }

  void repaintRegionNow() {
    final region = renderRegion();
    final count = region.lines.length;
    final out = runtime.output;
    moveCursorTo(regionTop);
    final buffer = StringBuffer();
    for (var i = 0; i < count; i++) {
      buffer.write('\x1b[2K${region.lines[i]}');
      if (i < count - 1) buffer.write('\n\r');
    }
    for (var row = count; row < regionRows; row++) {
      buffer.write('\n\r\x1b[2K');
    }
    out.write(buffer.toString());
    cursorBelowTop = regionTop + (count > regionRows ? count : regionRows) - 1;
    out.write('\r');
    regionRows = count;
    caretRegionRow = region.caretLine;
    caretColumn = region.caretColumn;
    positionCaret();
  }

  void repaintRegion() {
    final sessionRef = runtime.session;
    if (sessionRef == null) {
      repaintRegionNow();
    } else {
      sessionRef._writeShared(repaintRegionNow);
    }
  }

  /// The session's repaint hook: feedback writes transcript rows below the
  /// region and then asks for a repaint.
  void sessionRepaint() {
    final pending = runtime.session?._promptTranscriptRowCount ?? 0;
    cursorBelowTop += pending - lastPendingRows;
    if (cursorBelowTop < 0) cursorBelowTop = 0;
    lastPendingRows = pending;
    repaintRegionNow();
  }

  void notice(String text) {
    moveCursorTo(bottomRow());
    runtime.output.write('\x1b[2K');
    _spineInstance().write(
      runtime.output,
      text,
      foreground: colors.foreground,
      closes: true,
      event: StageEvent.warning,
    );
    cursorBelowTop = bottomRow();
  }

  /// Writes stage help through a fresh spine, matching the shared event
  /// writer.
  void writeHelpEvent(String text) {
    final activeProfile = profile;
    _StructureSpine(
      structure: structure,
      ascii: _structureAscii(activeProfile),
      width: activeProfile == null ? null : _textInputWidth(activeProfile),
      background: colors.background,
      border: colors.border,
      outputProfile: activeProfile,
    ).write(
      runtime.output,
      text,
      foreground: colors.muted,
      closes: true,
      prose: true,
    );
  }

  void openHelp(KeybindProjection projection) {
    _helpOpen = true;
    _helpUsedAltScreen =
        profile?.alternateScreen == CapabilitySupport.supported;
    final text = projection.help?.map((line) => line.value).join('\n') ?? '';
    final sessionRef = runtime.session;
    if (sessionRef != null) {
      sessionRef._openModalHelp(useAlternateScreen: _helpUsedAltScreen);
      if (_helpUsedAltScreen) {
        writeHelpEvent(text);
      } else {
        moveCursorTo(bottomRow());
        runtime.output.write('\x1b[2K');
        _spineInstance().write(
          runtime.output,
          text,
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
        cursorBelowTop = bottomRow();
      }
    } else if (_helpUsedAltScreen) {
      runtime.output.write('\x1b[?1049h\x1b[H');
      writeHelpEvent(text);
    } else {
      moveCursorTo(bottomRow());
      runtime.output.write('\x1b[2K');
      _spineInstance().write(
        runtime.output,
        text,
        foreground: colors.muted,
        closes: true,
        prose: true,
      );
      cursorBelowTop = bottomRow();
    }
  }

  void dismissHelp() {
    _helpOpen = false;
    final sessionRef = runtime.session;
    if (sessionRef != null) {
      final alt = _helpUsedAltScreen;
      sessionRef._dismissModalHelp(
        showTranscriptDismissal: !alt,
        repaintPrompt: () {
          if (!alt) {
            cursorBelowTop = bottomRow();
          }
          repaintRegionNow();
        },
      );
    } else if (_helpUsedAltScreen) {
      runtime.output.write('\x1b[?1049l');
    } else {
      runtime.output.writeln('Help dismissed.');
      _spineInstance().countWrappedRow('Help dismissed.');
      cursorBelowTop = bottomRow();
      repaintRegion();
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is TextInputProjection) {
      linearAdapter().present(projection);
      return;
    }
    if (projection is! KeybindProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Keybind behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    if (!_opened) {
      _opened = true;
      if (!runtime.promptRepaintRegistered) {
        runtime.registerPromptRepaint(sessionRepaint);
      }
      show();
      startResizeObservation();
      return;
    }
    final helpOpening = projection.helpActive && !_helpOpen;
    final helpDismissing = !projection.helpActive && _helpOpen;
    if (helpOpening) {
      openHelp(projection);
      return;
    }
    if (helpDismissing) {
      dismissHelp();
      return;
    }
    if (_helpOpen) return;
    final noticeFact = projection.notice;
    if (noticeFact != null) {
      notice(noticeFact.message);
    }
    repaintRegion();
  }

  void finish() {
    if (interaction != PromptSurfaceInteraction.rich) {
      linearAdapter().finish();
      return;
    }
    _stopWatchingResize?.call();
    _stopWatchingResize = null;
    try {
      if (_opened) {
        // Every terminal outcome of the cell stage parks the cursor below
        // the editable region before transcript output continues, exactly
        // as the compatibility implementation does on each return path.
        parkBelowRegion();
      }
      if (_helpOpen) {
        final sessionRef = runtime.session;
        if (sessionRef != null) {
          sessionRef._abortModalHelp();
        } else if (_helpUsedAltScreen) {
          runtime.output.write('[?1049l');
        }
        _helpOpen = false;
      }
    } finally {
      runtime.finishRendering();
    }
  }
}

/// Runs the projection-based keybind behavior through the owned session.
Future<PromptResult<Object>> promptProjectionKeybindWithSession(
  TerminalSession session, {
  required String label,
  required List<String> modifiers,
  required List<String> symbols,
  required int modifierKeyLimit,
  required int keyLimit,
  required List<String> initialValue,
  required bool joined,
  required CronCellFrame cellFrame,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<Object>((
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
    return Unavailable<Object>(resolution.unavailableReason!);
  }
  final adapter = _ProjectionKeybindSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    modifiers: modifiers,
    symbols: symbols,
    modifierKeyLimit: modifierKeyLimit,
    keyLimit: keyLimit,
    cellFrame: cellFrame,
    instructions: instructions,
    transcript: scripted.transcript,
  );
  adapter.open();
  try {
    return await ProjectionKeybind(
      label,
      modifiers: modifiers,
      symbols: symbols,
      modifierKeyLimit: modifierKeyLimit,
      keyLimit: keyLimit,
      initialValue: initialValue,
      joined: joined,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
  } finally {
    adapter.finish();
  }
});
