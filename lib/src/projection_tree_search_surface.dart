part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for the
/// TreeSelect and SortableSelect families.
///
/// The adapter owns decoded input, geometry, glyph, colour, wrapping,
/// narrow-terminal presentation, repaint, modal-help and resize coordination.
/// Behavior across the seam submits only semantic tree/order projections.
final class ProjectionTreeOrderSessionAdapter implements PromptSurface {
  ProjectionTreeOrderSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.family,
    this.presentation,
    this.transcript,
  }) : runtime = ProjectionSessionRuntime(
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

  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final String label;

  /// Either `tree` or `order`.
  final String family;
  final ChoicePresentationConfig? presentation;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  _StructureSpine? _spine;
  PresentationProjection? _projection;
  bool _orderHintWritten = false;
  bool _helpActive = false;

  bool get _linear => interaction != PromptSurfaceInteraction.rich;

  String get _hint {
    if (family == 'tree') {
      return _linear
          ? r'/open, /up and /choose are exact commands. /open and /choose ask for a stable node reference. /help and /cancel are exact commands; quote commands with a backslash; double a leading backslash. Identified paste is literal.'
          : 'Up/Down navigate; Right expands or enters; Left collapses or goes to parent; Enter chooses. F1 help; Escape cancels; Ctrl+C interrupts.';
    }
    return _linear
        ? r'/move requests a stable choice reference and destination position; /done submits; /help and /cancel are exact commands. Quote commands with a backslash; double a leading backslash. Identified paste is literal.'
        : 'Up/Down navigate or move; Space picks up or drops; Enter drops while moving or submits while idle; Escape reverts a move or cancels; F1 help; Ctrl+C interrupts.';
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
    runtime.write(() {
      // Tree writes its non-enclosing compact hint before the first frame;
      // order writes it after. Enclosing and heading structures keep the hint
      // inside every repaint instead.
      final enclosing = _spine!.encloses || _spine!.heads;
      if (!enclosing && family == 'tree') {
        _writeStyled(_hint, colors.muted);
      }
    });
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
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          _linear &&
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
    DisplayText.from(text).value,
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

  TerminalColor _toneColor(ProjectionLineTone tone) => switch (tone) {
    ProjectionLineTone.body => colors.foreground,
    ProjectionLineTone.muted => colors.muted,
    ProjectionLineTone.warning => colors.warning,
    ProjectionLineTone.success => colors.success,
  };

  StageEvent _stageEvent(ProjectionLineEvent event) => switch (event) {
    ProjectionLineEvent.body => StageEvent.body,
    ProjectionLineEvent.warning => StageEvent.warning,
    ProjectionLineEvent.result => StageEvent.result,
    ProjectionLineEvent.state => StageEvent.state,
  };

  void _writeOccurrence(ProjectionLineOccurrence occurrence) {
    if (occurrence.compact) {
      _writeEvent(
        DisplayText.from(occurrence.text).value,
        closes: occurrence.closes,
        compact: true,
        event: _stageEvent(occurrence.event),
      );
      return;
    }
    _writeStyled(
      DisplayText.from(occurrence.text).value,
      _toneColor(occurrence.tone),
      closes: occurrence.closes,
      event: _stageEvent(occurrence.event),
    );
  }

  /// Paints the complete semantic tree/order frame using theme-owned
  /// structure, geometry, glyph, colour and measurement policy.
  void _drawFrame(PresentationProjection projection) {
    final spine = _spine!;
    spine.width = profile == null ? null : _textInputWidth(profile!);
    spine.reset(runtime.output);
    if (projection is TreeProjection) {
      spine.heading(
        runtime.output,
        DisplayText.from('$label TreeSelect:').value,
        foreground: colors.foreground,
      );
      if (projection.nodeCount == 0) {
        _writeStyled(
          'No nodes available.',
          colors.warning,
          event: StageEvent.warning,
        );
      }
      if (_linear) {
        _writeStyled(
          'Path: ${projection.currentPathLabels.isEmpty ? 'root' : projection.currentPathLabels.map((l) => l.value).join(' / ')}',
          colors.muted,
          event: StageEvent.state,
        );
        if (projection.defaultReference != 0) {
          final path = projection.defaultPathLabels
              .map((l) => l.value)
              .join(' / ');
          _writeStyled(
            'Default: $path (reference ${projection.defaultReference})'
            '${projection.defaultSelectable ? '' : ' [not selectable]'}'
            '${projection.defaultAvailable ? '' : ' [unavailable]'}'
            '${projection.defaultCurrent ? '' : ' [unavailable: no longer available]'}',
            colors.muted,
            event: StageEvent.state,
          );
        }
      }
      if (projection.rows.isNotEmpty) spine.breathingRow(runtime.output);
      for (final row in projection.rows) {
        _writeChoiceRow(
          runtime.output,
          _ChoiceRow(
            reference: row.reference,
            label: row.pathText,
            focused: row.focused,
            isDefault: row.isDefault,
            treeState: switch (row.disclosure) {
              TreeRowDisclosure.childrenUnavailable =>
                _TreeRowState.childrenUnavailable,
              TreeRowDisclosure.leaf => _TreeRowState.leaf,
              TreeRowDisclosure.expanded => _TreeRowState.expanded,
              TreeRowDisclosure.collapsed => _TreeRowState.collapsed,
            },
            childrenUnavailableReason: row.childrenUnavailableReason?.value,
            selectable: row.selectable,
            disabledReason: row.disabledReason?.value,
            current: row.current,
            presentation: presentation,
          ),
          width: spine.width,
          foreground: row.focused ? colors.accent : colors.foreground,
          colors: colors,
          profile: profile,
          spine: spine,
        );
      }
    } else if (projection is OrderProjection) {
      spine.heading(
        runtime.output,
        DisplayText.from(
          '$label SortableSelect: ${projection.positionCount} choices.',
        ).value,
        foreground: colors.foreground,
      );
      if (projection.rows.isNotEmpty) spine.breathingRow(runtime.output);
      for (final row in projection.rows) {
        _writeChoiceRow(
          runtime.output,
          _ChoiceRow(
            reference: row.reference,
            label: row.label.value,
            position: row.position,
            positionCount: projection.positionCount,
            focused: row.focused,
            lockedReason: row.lockedReason?.value,
            moving: row.moving,
            presentation: presentation,
          ),
          width: spine.width,
          foreground: row.focused ? colors.accent : colors.foreground,
          colors: colors,
          profile: profile,
          spine: spine,
        );
      }
    }
    if (spine.encloses || spine.heads) {
      spine.hint(runtime.output, _hint, foreground: colors.muted);
    }
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null) return;
    if (projection is TreeProjection && projection.helpActive) return;
    if (projection is OrderProjection && projection.helpActive) return;
    _drawFrame(projection);
  }

  void _writeSequentialEntry(
    TextInputEditableRegion entry,
    int caret,
    int length,
  ) {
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
      'Cursor position: $caret of $length graphemes.',
      foreground: colors.muted,
      compact: true,
      event: StageEvent.state,
      closes: true,
    );
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! TreeProjection && projection is! OrderProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Tree/order behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    final helpActive = projection is TreeProjection
        ? projection.helpActive
        : (projection as OrderProjection).helpActive;
    _helpActive = helpActive;
    final entry = projection is TreeProjection
        ? projection.entry
        : (projection as OrderProjection).entry;
    final caret = projection is TreeProjection
        ? projection.caret
        : (projection as OrderProjection).caret;
    final entryLength = projection is TreeProjection
        ? projection.entryLength
        : (projection as OrderProjection).entryLength;
    final entryVisible = projection is TreeProjection
        ? projection.entryVisible
        : (projection as OrderProjection).entryVisible;
    final redrawFrame = projection is TreeProjection
        ? projection.redrawFrame
        : (projection as OrderProjection).redrawFrame;
    final occurrences = projection is TreeProjection
        ? projection.occurrences
        : (projection as OrderProjection).occurrences;
    final help = projection is TreeProjection
        ? projection.help
        : (projection as OrderProjection).help;
    final transcriptHelp = projection is TreeProjection
        ? projection.transcriptHelp
        : (projection as OrderProjection).transcriptHelp;
    final containsPaste = projection is TreeProjection
        ? projection.containsPaste
        : (projection as OrderProjection).containsPaste;

    if (entry != null) {
      transcript?._view(
        TextInputCurrentView(
          text: entry.beforeCaret.value + entry.afterCaret.value,
          caret: caret,
          containsPaste: containsPaste,
        ),
      );
    }
    final submission = projection is TreeProjection
        ? projection.submission
        : (projection as OrderProjection).submission;
    if (submission != null) {
      transcript?._event(
        TextInputPresentationEventKind.submitted,
        reference: submission is TreeSubmission ? submission.reference : null,
      );
    }
    if (helpActive || transcriptHelp != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }

    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: helpActive,
        writeHelp: () {
          _writeEvent(
            help?.map((line) => line.value).join('\n') ?? '',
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

      if (transcriptHelp != null) {
        _writeEvent(
          transcriptHelp.map((line) => line.value).join('\n'),
          closes: true,
        );
      }
      for (final occurrence in occurrences) {
        _writeOccurrence(occurrence);
      }
      if (redrawFrame) {
        _drawFrame(projection);
        if (family == 'order' &&
            !_orderHintWritten &&
            !(_spine!.encloses || _spine!.heads)) {
          _writeStyled(_hint, colors.muted);
          _orderHintWritten = true;
        }
      }
      if (entry != null && entryVisible && _linear) {
        _writeSequentialEntry(entry, caret, entryLength);
      }
    });
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Session-backed adapter implementing the prompt-surface seam for the
/// SearchSelect and Autocomplete families.
final class ProjectionQuerySessionAdapter implements PromptSurface {
  ProjectionQuerySessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.component,
    required this.introGuidance,
    required this.introParts,
    this.presentation,
    this.transcript,
  }) : runtime = ProjectionSessionRuntime(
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

  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final String label;
  final String component;
  final String introGuidance;
  final ({String title, String guidance}) introParts;
  final ChoicePresentationConfig? presentation;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  /// The open-time output profile. Exactly like the legacy query-family
  /// components, frame and event rows keep the geometry measured when the
  /// prompt opened; only the live editable row follows resize geometry.
  OutputProfile? _frameProfile;

  _StructureSpine? _spine;
  QueryProjection? _projection;
  bool _helpActive = false;
  String _lastResultsSignature = '';

  /// Whether the editable row is currently live below the frame in rich
  /// interaction, so the first frame repaint rewinds one extra row.
  bool repaintBelowEditor = false;

  /// Whether live guidance rows are drawn below the rich editable row, so
  /// leaving the editor releases them exactly as the reference editor did.
  bool _liveRowsActive = false;

  bool get _linear => interaction != PromptSurfaceInteraction.rich;

  void open() {
    _frameProfile = profile;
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
    runtime.write(() {
      _writeStructureIntro(
        _spine!,
        runtime.output,
        parts: introParts,
        foreground: colors.foreground,
        rawWhenUnframed: true,
        includeGuidance: interaction == PromptSurfaceInteraction.rich
            ? component == 'SearchSelect' || component == 'TimezoneSelect'
            : true,
      );
    });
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
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          _linear &&
          !_helpActive) {
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  /// Writes one component line exactly as the legacy query-family write
  /// helpers did: an unframed structure keeps raw unwrapped rows and counts
  /// them for rich repaints, while a declared structure frames and wraps.
  void _writeLine(
    String text, {
    TerminalColor? foreground,
    bool closes = false,
    StageEvent event = StageEvent.body,
  }) {
    if (!usesStructureFraming(structure)) {
      runtime.output.writeln(text);
      _spine?.countWrappedRow(text);
      return;
    }
    _spine!.write(
      runtime.output,
      text,
      foreground: foreground ?? colors.foreground,
      closes: closes,
      event: event,
    );
  }

  void _writeOccurrence(ProjectionLineOccurrence occurrence) {
    if (occurrence.compact) {
      _eventSpine().write(
        runtime.output,
        DisplayText.from(occurrence.text).value,
        foreground: colors.muted,
        closes: occurrence.closes,
        compact: true,
        event: _stageEvent(occurrence.event),
        prose: true,
      );
      return;
    }
    _writeLine(
      DisplayText.from(occurrence.text).value,
      foreground: occurrence.tone == ProjectionLineTone.warning
          ? colors.warning
          : occurrence.tone == ProjectionLineTone.success
          ? colors.success
          : occurrence.tone == ProjectionLineTone.muted
          ? colors.muted
          : colors.foreground,
      closes: occurrence.closes,
      event: _stageEvent(occurrence.event),
    );
  }

  StageEvent _stageEvent(ProjectionLineEvent event) => switch (event) {
    ProjectionLineEvent.body => StageEvent.body,
    ProjectionLineEvent.warning => StageEvent.warning,
    ProjectionLineEvent.result => StageEvent.result,
    ProjectionLineEvent.state => StageEvent.state,
  };

  _StructureSpine _eventSpine() => _StructureSpine(
    structure: structure,
    ascii: _structureAscii(_frameProfile),
    width: _frameProfile == null ? null : _textInputWidth(_frameProfile!),
    background: colors.background,
    border: colors.border,
    outputProfile: _frameProfile,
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

  /// Paints the complete results frame exactly as the legacy show() did.
  void _drawFrame(QueryProjection projection) {
    final spine = _spine!;
    if (repaintBelowEditor) {
      repaintBelowEditor = false;
      spine.countRows(1);
    }
    spine.reset(runtime.output);
    spine.width = _frameProfile == null
        ? null
        : _textInputWidth(_frameProfile!);
    spine.opening(
      runtime.output,
      title: '${projection.label.value} ${projection.component}:',
      body:
          '${projection.totalResults} results for "${projection.query.value}".',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    switch (projection.phase) {
      case QueryProjectionPhase.loading:
        _writeLine('Searching; results cannot be accepted yet.');
      case QueryProjectionPhase.failure:
        if (projection.invalidIdentities) {
          _writeLine('Search returned unknown or duplicate identities.');
        }
        _writeLine('Search unavailable; edit the query to retry.');
      case QueryProjectionPhase.empty:
        _writeLine('No matching choices; edit the query.');
      case QueryProjectionPhase.idle || QueryProjectionPhase.ready:
        break;
    }
    if (projection.invalidFocus) {
      _writeLine(
        'Previously focused choice is removed or unavailable; navigate to choose another.',
      );
    }
    if (projection.pageCount != null && projection.totalResults > 0) {
      _writeLine('Page ${projection.page + 1} of ${projection.pageCount}.');
    }
    if (projection.rows.isNotEmpty) spine.breathingRow(runtime.output);
    for (final row in projection.rows) {
      _writeChoiceRow(
        runtime.output,
        _ChoiceRow(
          reference: row.reference ?? 0,
          label: row.label.value,
          focused: row.focused,
          isDefault: row.isDefault,
          disabledReason: row.unavailableReason?.value,
          presentation: presentation,
        ),
        width: spine.width,
        foreground: row.focused ? colors.accent : colors.foreground,
        colors: colors,
        profile: _frameProfile,
        spine: spine,
      );
    }
    if (spine.encloses || spine.heads) {
      spine.hint(runtime.output, introGuidance, foreground: colors.foreground);
    }
  }

  /// Paints response-local candidate rows below an autocomplete notice.
  void _paintRows(QueryProjection projection) {
    final config = presentation;
    if (config == null) {
      if (component == 'Autocomplete' && _linear) {
        for (final row in projection.rows) {
          _writeLine('${row.position}. ${row.label.value}');
        }
      }
      return;
    }
    for (final row in projection.rows) {
      _writeChoiceRow(
        runtime.output,
        _ChoiceRow(
          reference: row.position,
          label: row.label.value,
          position: row.position,
          positionCount: projection.rows.length,
          focused: row.focused,
          presentation: config,
        ),
        width: _frameProfile == null ? null : _textInputWidth(_frameProfile!),
        foreground: row.focused ? colors.accent : colors.foreground,
        colors: colors,
        profile: _frameProfile,
        spine: _spine,
      );
    }
  }

  /// Repaints the whole visible state: the results frame and, when live,
  /// the editable row beneath it. Modal-help dismissal consumes a projection
  /// through this closure because the help output overwrote the frame region.
  void _repaintFrameAndEditor() {
    final projection = _projection;
    if (projection == null || projection.helpActive) return;
    if (projection.submission != null && projection.submission!.accepted) {
      return;
    }
    _drawFrame(projection);
    if (projection.entry != null && projection.entryVisible) {
      repaintBelowEditor = true;
      _writeRichEntry(projection);
    }
  }

  /// The stage-dependent repaint the reference components registered with
  /// the owning session: while the shared editor is live the repaint is the
  /// editor row alone (exactly what the reference editor painted for both
  /// feedback coexistence and resize), and in the results stage it is the
  /// results frame (exactly what the reference `show` painted). Because the
  /// frame keeps its open-time geometry, a resize repaint in the results
  /// stage re-renders identical bytes where the legacy component observed
  /// nothing at all; that centralized repaint is a migration improvement.
  void _repaintRich() {
    final projection = _projection;
    if (projection == null || projection.helpActive) return;
    if (projection.submission != null && projection.submission!.accepted) {
      return;
    }
    if (projection.entry != null && projection.entryVisible) {
      _writeRichEntry(projection);
      return;
    }
    _drawFrame(projection);
  }

  void _writeSequentialEntry(QueryProjection projection) {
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

  /// Paints the rich editable row with its live guidance rows beneath.
  /// Width measurement, display-safe mapping, caret placement and
  /// narrow-terminal scrolling are renderer facts.
  void _writeRichEntry(QueryProjection projection) {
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
    final output = runtime.output;
    // The reference query-family editor never threaded the component palette
    // into its editable row. Preserve that public color behavior while the
    // compatibility seam exists; the adapter, not behavior, owns the choice.
    const editorColors = ColorThemes.terminalDefault;
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}'
      '${_colorText(displayMap.displayBetween(start, caret), editorColors.foreground, editorColors.background, profile)}'
      '\x1b[s'
      '${_colorText(displayMap.displayBetween(caret, end), editorColors.foreground, editorColors.background, profile)}'
      '${end < chars.length ? '>' : ''}\x1b[u',
    );
    // The compact guidance lives below the editable row as live rows: drawn
    // under the caret row, erased on every repaint and released when the
    // editor stage ends. Heading structures measure and prefix the guidance
    // exactly as the reference editor did.
    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final hideHint = runtime.session?._screenReader == true;
    // Only Autocomplete keeps live guidance rows below its editable row;
    // SearchSelect guidance lives in the introduction alone.
    final hintRows = hideHint || component != 'Autocomplete'
        ? const <String>[]
        : [
            for (final row in _wrapText(introGuidance, hintWidth, prose: true))
              if (row.isNotEmpty) row,
          ];
    if (hintRows.isEmpty && !_liveRowsActive) {
      // No live rows are drawn and none are outstanding: the reference
      // renderer leaves the caret parked on the editable row.
      return;
    }
    output.write('\x1b[s');
    for (var index = 0; index < hintRows.length; index++) {
      final row = hintRows[index];
      final hintPrefix = usesStructurePrefix(structure)
          ? (index == hintRows.length - 1
                ? glyphsFor(structure, ascii: _structureAscii(profile)).end
                : livePrefix)
          : usesStructureEnclosure(structure)
          ? '  '
          : headingHint != null
          ? (index == 0 ? headingHint.first : headingHint.continuation)
          : livePrefix;
      output.write('\n\r\x1b[2K');
      output.write(
        _colorText(
          '$hintPrefix$row',
          editorColors.muted,
          editorColors.background,
          profile,
        ),
      );
    }
    if (hintRows.isEmpty) {
      output.write('\n\r\x1b[J\x1b[u');
    } else {
      output.write('\x1b[J\x1b[u');
    }
    _liveRowsActive = hintRows.isNotEmpty;
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! QueryProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Query behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    _helpActive = projection.helpActive;

    final entry = projection.entry;
    if (entry != null) {
      transcript?._view(
        TextInputCurrentView(
          text: entry.beforeCaret.value + entry.afterCaret.value,
          caret: projection.caret,
          containsPaste: projection.containsPaste,
        ),
      );
    }
    if (projection.resultsRecordable) {
      final results = QueryResultsPresentation(
        component: projection.component,
        label: projection.label,
        query: projection.query,
        phase: switch (projection.phase) {
          QueryProjectionPhase.idle => QueryResultsPhase.idle,
          QueryProjectionPhase.loading => QueryResultsPhase.loading,
          QueryProjectionPhase.failure => QueryResultsPhase.failure,
          QueryProjectionPhase.empty => QueryResultsPhase.empty,
          QueryProjectionPhase.ready => QueryResultsPhase.ready,
        },
        identityModel: projection.component == 'Autocomplete'
            ? QueryResultsIdentityModel.responseLocalCandidate
            : QueryResultsIdentityModel.sourceStableChoice,
        totalResults: projection.totalResults,
        rows: [
          for (final row in projection.rows)
            QueryResultRow(
              label: row.label,
              position: row.position,
              reference: row.reference,
              focused: row.focused,
              isDefault: row.isDefault,
              unavailableReason: row.unavailableReason,
            ),
        ],
        notices: [
          if (projection.phase == QueryProjectionPhase.failure) ...[
            if (projection.invalidIdentities)
              QueryResultsNotice.invalidIdentities,
            QueryResultsNotice.retryByEditing,
          ],
          if (projection.invalidFocus) QueryResultsNotice.focusedResultRemoved,
        ],
        page: projection.pageCount == null ? null : projection.page + 1,
        pageCount: projection.pageCount,
      );
      final signature = _presentationSignature(results);
      if (signature != _lastResultsSignature) {
        _lastResultsSignature = signature;
        transcript?._event(
          TextInputPresentationEventKind.results,
          results: results,
        );
      }
    }
    if (projection.resultsFocused) {
      transcript?._event(TextInputPresentationEventKind.resultsFocused);
    }
    final submission = projection.submission;
    if (submission != null) {
      transcript?._event(
        TextInputPresentationEventKind.submitted,
        text: submission.entry,
        isLiteral: submission.isLiteral,
        containsPaste: submission.containsPaste,
      );
    }
    final acceptance = projection.candidateAcceptance;
    if (acceptance != null) {
      transcript?._event(
        TextInputPresentationEventKind.candidateAccepted,
        reference: acceptance.reference,
        text: acceptance.text,
      );
    }
    if (projection.rejectionRecorded) {
      transcript?._event(
        TextInputPresentationEventKind.rejected,
        reference: projection.rejectionReference,
        text: projection.rejectionText,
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
            ? _repaintFrameAndEditor
            : () {},
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
      if (modalHelp ==
          ProjectionModalHelpPresentation.dismissalConsumedProjection) {
        return;
      }

      final transcriptHelp = projection.transcriptHelp;
      if (transcriptHelp != null) {
        _writeEvent(
          transcriptHelp.map((line) => line.value).join('\n'),
          closes: true,
        );
      }
      final editingStage = projection.stage == QueryProjectionStage.query;
      final hasLineOutput =
          projection.validation != null ||
          projection.occurrences.isNotEmpty ||
          projection.paintRows;
      if (interaction == PromptSurfaceInteraction.rich &&
          (editingStage || projection.commitsInput) &&
          (projection.commitsInput ||
              hasLineOutput ||
              projection.submission != null)) {
        // A candidate-acceptance or submission gesture leaves the
        // reference editor, which releases the live rows instead of
        // ending the row with a plain newline. A submission gesture
        // then ends the row; acceptance writes its notice directly.
        if (projection.candidateAcceptance != null ||
            projection.submission != null) {
          runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
          _liveRowsActive = false;
          if (projection.candidateAcceptance == null) {
            runtime.output.write('\n');
          }
        } else {
          runtime.output.write('\n');
        }
      }
      if (projection.validation != null) {
        _writeLine(
          DisplayText.from(projection.validation!.value).value,
          closes: true,
        );
      }
      for (final occurrence in projection.occurrences) {
        _writeOccurrence(occurrence);
      }
      if (projection.paintRows) _paintRows(projection);
      if (projection.redrawFrame) _drawFrame(projection);
      if (projection.entry != null && projection.entryVisible) {
        if (interaction == PromptSurfaceInteraction.rich) {
          repaintBelowEditor = true;
          _writeRichEntry(projection);
        } else {
          _writeSequentialEntry(projection);
        }
      }
    });
  }

  void finish() {
    if (_liveRowsActive) {
      _liveRowsActive = false;
      runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
    }
    runtime.finishRendering();
  }
}

/// Runs projection-based TreeSelect behavior through the owned session.
Future<PromptResult<T>> promptProjectionTreeSelectWithSession<T>(
  TerminalSession session, {
  required String label,
  required List<TreeNode<T>> nodes,
  bool Function(T value)? isCurrent,
  T? defaultValue,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  List<ProjectionTreeNode<T>> convert(List<TreeNode<T>> level) => [
    for (final node in level)
      ProjectionTreeNode<T>(
        node.value,
        node.label,
        children: convert(node.children),
        selectable: node.selectable,
        disabledReason: node.disabledReason,
        childrenUnavailableReason: node.childrenUnavailableReason,
      ),
  ];
  final behavior = ProjectionTreeSelect<T>(
    label,
    convert(nodes),
    isCurrent: isCurrent,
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
    final adapter = ProjectionTreeOrderSessionAdapter(
      output: scripted.output,
      keys: keys!,
      session: session,
      profile: effectiveProfile,
      resizeObserver: scripted.resizeObserver,
      colors: colors,
      structure: structure,
      interaction: interaction,
      label: label,
      family: 'tree',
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

/// Runs projection-based SortableSelect behavior through the owned session.
Future<PromptResult<List<T>>> promptProjectionOrderWithSession<T>(
  TerminalSession session, {
  required String label,
  required List<Choice<T>> choices,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final behavior = ProjectionSortableSelect<T>(label, [
    for (final choice in choices)
      (
        value: choice.value,
        label: choice.label,
        disabledReason: choice.disabledReason,
      ),
  ], supplementaryHelp: supplementaryHelp);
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
    final adapter = ProjectionTreeOrderSessionAdapter(
      output: scripted.output,
      keys: keys!,
      session: session,
      profile: effectiveProfile,
      resizeObserver: scripted.resizeObserver,
      colors: colors,
      structure: structure,
      interaction: interaction,
      label: label,
      family: 'order',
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

/// Display-safe text mapping for intro titles.
String _safeIntroText(String value) => DisplayText.from(value).value;

/// Resolves the shared query-family introduction for one interaction.
({String title, String guidance}) _queryIntroParts(
  InstructionDisplay instructions, {
  required String label,
  required String component,
  required bool linear,
}) {
  if (component == 'Autocomplete') {
    return _instructionIntroParts(
      instructions,
      hidden: (
        title: '${_safeIntroText(label)}.',
        guidance: linear
            ? 'Enter a query; then a candidate number or /submit. /help for help.'
            : 'Type text; Tab accepts a suggestion; Enter submits. F1 help.',
      ),
      compact: (
        title: '${_safeIntroText(label)}.',
        guidance: linear
            ? 'Enter a query; then a candidate number or /submit. /help for help.'
            : 'Type text; Tab accepts a suggestion; Enter submits the text. F1 help.',
      ),
      expanded: (
        title: '${_safeIntroText(label)}.',
        guidance: linear
            ? 'Enter a query; select a number, /submit, /edit, /help or /cancel.'
            : 'Type text; Up/Down inspect suggestions; Tab accepts the first or active candidate; Enter accepts an active candidate or submits text; Escape dismisses suggestions, then cancels.',
      ),
    );
  }
  return _instructionIntroParts(
    instructions,
    hidden: (
      title: '${_safeIntroText(label)}.',
      guidance: linear
          ? 'Enter a query, then a result reference. /help for help.'
          : 'Type a query; Enter opens results. F1 help.',
    ),
    compact: (
      title: '${_safeIntroText(label)}.',
      guidance: linear
          ? 'Enter a query, then a result reference. /help for help.'
          : 'Type a query; Enter enters results; Enter accepts a focused result. F1 help.',
    ),
    expanded: (
      title: '${_safeIntroText(label)}.',
      guidance: linear
          ? 'Enter a query, then a result reference. /search edits query; /next, /previous, /list, /help and /cancel are exact commands. Quote commands with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing.'
          : 'Edit query; Enter or Up/Down enters results without accepting. Tab moves through query, results and Cancel action. Enter accepts a focused enabled result; typing edits query. F1 help; Escape cancels; Ctrl+C interrupts.',
    ),
  );
}

/// Shared session runner for the query-family projection behaviors.
Future<PromptResult<R>> _promptProjectionQueryWithSession<R>(
  TerminalSession session, {
  required String label,
  required String component,
  required InstructionDisplay instructions,
  required ColorTheme colors,
  required PromptStructure structure,
  required Future<PromptResult<R>> Function(PromptSurface surface) run,
  ChoicePresentationConfig? presentation,
}) {
  return session._promptRunner<R>((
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
      return Unavailable<R>(resolution.unavailableReason!);
    }
    final introParts = _queryIntroParts(
      instructions,
      label: label,
      component: component,
      linear: interaction != PromptSurfaceInteraction.rich,
    );
    final adapter = ProjectionQuerySessionAdapter(
      output: scripted.output,
      keys: keys!,
      session: session,
      profile: effectiveProfile,
      resizeObserver: scripted.resizeObserver,
      colors: colors,
      structure: structure,
      interaction: interaction,
      label: label,
      component: component,
      introGuidance: introParts.guidance,
      introParts: introParts,
      presentation: presentation,
      transcript: scripted.transcript,
    );
    adapter.open();
    adapter.runtime.startRendering();
    try {
      final result = await run(adapter);
      final transcript = scripted.transcript;
      if (transcript != null) {
        if (result is Cancelled<R>) {
          transcript._event(TextInputPresentationEventKind.cancelled);
        } else if (result is Interrupted<R>) {
          transcript._event(TextInputPresentationEventKind.interrupted);
        } else if (result is InputEnded<R>) {
          transcript._event(TextInputPresentationEventKind.inputEnded);
        }
      }
      return result;
    } finally {
      adapter.finish();
    }
  });
}

/// Runs projection-based SearchSelect behavior through the owned session.
Future<PromptResult<T>> promptProjectionSearchWithSession<T>(
  TerminalSession session, {
  required String label,
  required List<Choice<T>> choices,
  T? defaultValue,
  FutureOr<List<Choice<T>>> Function(String query)? search,
  bool Function(Choice<T> choice, String query)? matches,
  String component = 'SearchSelect',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final projected = [
    for (final choice in choices)
      ProjectionSearchChoice<T>(
        value: choice.value,
        label: choice.label,
        disabledReason: choice.disabledReason,
      ),
  ];
  final behavior = ProjectionSearchSelect<T>(
    label,
    projected,
    defaultValue: defaultValue,
    search: search == null
        ? null
        : (query) {
            // The adapter preserves the caller's FutureOr timing exactly:
            // a synchronous response converts synchronously, so behavior
            // never projects a pending phase the reference component did not.
            List<ProjectionSearchChoice<T>> convert(List<Choice<T>> results) =>
                [
                  for (final choice in results)
                    ProjectionSearchChoice<T>(
                      value: choice.value,
                      label: choice.label,
                      disabledReason: choice.disabledReason,
                    ),
                ];
            final response = search(query);
            if (response is List<Choice<T>>) return convert(response);
            return Future<List<Choice<T>>>.value(response).then(convert);
          },
    matches: matches == null
        ? null
        : (choice, query) {
            final index = projected.indexWhere(
              (candidate) => candidate.value == choice.value,
            );
            return matches(choices[index], query);
          },
    component: component,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionQueryWithSession<T>(
    session,
    label: label,
    component: component,
    instructions: instructions,
    colors: colors,
    structure: structure,
    presentation: presentation,
    run: (surface) => behavior.prompt(surface),
  );
}

/// Runs projection-based Autocomplete behavior through the owned session.
Future<PromptResult<String>> promptProjectionAutocompleteWithSession(
  TerminalSession session, {
  required String label,
  required FutureOr<List<String>> Function(String query) suggestions,
  String initialValue = '',
  bool required = false,
  String? Function(String)? validate,
  int? maxLength,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final behavior = ProjectionAutocomplete(
    label,
    suggestions: suggestions,
    initialValue: initialValue,
    required: required,
    validate: validate,
    maxLength: maxLength,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionQueryWithSession<String>(
    session,
    label: label,
    component: 'Autocomplete',
    instructions: instructions,
    colors: colors,
    structure: structure,
    presentation: presentation,
    run: (surface) => behavior.prompt(surface),
  );
}
