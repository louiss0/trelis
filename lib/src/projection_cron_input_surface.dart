part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for CronInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. All
/// measurement, placement, colour, geometry, cursor movement, narrow-terminal
/// windowing and modal-help presentation live here or in the shared runtime;
/// the behavior only submits workflow state.
final class _CronAdapterInput {
  const _CronAdapterInput(this.key, {required this.liveDuringPreview})
    : ended = false;

  const _CronAdapterInput.end()
    : key = null,
      liveDuringPreview = false,
      ended = true;

  final String? key;
  final bool liveDuringPreview;
  final bool ended;
}

final class ProjectionCronInputSessionAdapter implements PromptSurface {
  ProjectionCronInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.cronProfile,
    required this.instructions,
    required this.cellFrame,
    required this.previewConfigured,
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
  final CronProfile cronProfile;
  final InstructionDisplay instructions;
  final CronCellFrame cellFrame;

  /// Whether the component carries a configured matching preview, and so
  /// runs the cron workflow rather than the shared text contract.
  final bool previewConfigured;

  OutputProfile? get profile => runtime.profile;

  static const _decoding = PromptInputDecoding(gestureChords: true);

  CronProjection? _projection;

  // -- Rich field-cell stage rendering state. ---------------------------
  bool _cellStageOpen = false;
  _StructureSpine? _cellSpine;
  var _cursorBelowTop = 0;
  var _regionTop = 0;
  var _regionRows = 0;
  var _caretRegionRow = 0;
  var _caretColumn = 0;
  var _lastPendingRows = 0;

  // -- Line-editing rendering state. ------------------------------------
  String _lastLineText = '';
  bool _previewRunning = false;
  bool _richLiveRowsDrawn = false;

  // -- Input-ownership arbitration. --------------------------------------
  //
  // SharedTerminalReader emits keys into its controller as transport data
  // arrives, before any editing loop consumes them. The passive onKey hook
  // records whether each emission happened after preview input ownership
  // began. That timing is transport ownership information, so it stays in
  // this adapter; behavior receives only decoded logical events in the
  // correct ownership order.
  final List<bool> _emissionLiveDuringPreview = [];
  final List<_CronAdapterInput> _inputQueue = [];
  final List<_CronAdapterInput> _previewTypeahead = [];
  Completer<void>? _inputAvailable;
  bool _inputPumpStarted = false;

  bool get _linear => interaction != PromptSurfaceInteraction.rich;

  void _startInputPump() {
    if (_inputPumpStarted) return;
    _inputPumpStarted = true;
    final keys = runtime.keys;
    keys.onKey = (key) {
      _emissionLiveDuringPreview.add(_previewRunning);
      // Remain passive: the key must still enter the reader's ordered
      // controller. The pump below pairs this metadata with that order.
      return false;
    };
    unawaited(() async {
      while (true) {
        final key = await keys.next();
        if (key == null) {
          _pushInput(const _CronAdapterInput.end());
          return;
        }
        final live = _emissionLiveDuringPreview.isEmpty
            ? false
            : _emissionLiveDuringPreview.removeAt(0);
        _pushInput(_CronAdapterInput(key, liveDuringPreview: live));
      }
    }());
  }

  void _pushInput(_CronAdapterInput input) {
    _inputQueue.add(input);
    final available = _inputAvailable;
    _inputAvailable = null;
    available?.complete();
  }

  void _wakeInputConsumer() {
    final available = _inputAvailable;
    _inputAvailable = null;
    available?.complete();
  }

  Future<_CronAdapterInput> _takeInput() async {
    while (_inputQueue.isEmpty) {
      _inputAvailable = Completer<void>();
      await _inputAvailable!.future;
    }
    return _inputQueue.removeAt(0);
  }

  /// Returns typeahead captured before preview input ownership to the front
  /// of the input queue when ownership ends. Live input consumed during the
  /// preview is gone; any still-queued live input remains behind this older
  /// typeahead, preserving stream order for the resuming editor.
  void _restorePreviewTypeahead() {
    if (_previewTypeahead.isEmpty) return;
    _inputQueue.insertAll(0, _previewTypeahead);
    _previewTypeahead.clear();
    _wakeInputConsumer();
  }

  void open() {
    _startInputPump();
    if (!previewConfigured && _linear) {
      // Linear and screen-reader entry without a configured preview use the
      // shared single-line text contract with the cron dialect label. Rich
      // entry is the field-cell stage instead; its first projection opens
      // the stage frame, so no text-input opening may precede it.
      final dialectLabel =
          '$label (${cronProfile.name} profile; expression limit '
          '$cronMaxExpressionLength UTF-16 code units; matching preview is '
          'not configured)';
      runtime.write(() {
        _renderTextInputOpening(
          runtime.output,
          dialectLabel,
          required: true,
          maxLength: cronMaxExpressionLength,
          linear: true,
          instructions: instructions,
          outputProfile: profile,
          colors: colors,
          structure: structure,
          session: runtime.session,
        );
      });
    }
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      while (true) {
        final input = await _takeInput();
        if (input.ended) {
          if (_previewRunning && _previewTypeahead.isNotEmpty) {
            // End-of-input follows every deferred typeahead key in transport
            // order. It must not overtake that typeahead merely because the
            // keys themselves are waiting for preview ownership to end.
            _previewTypeahead.add(input);
            continue;
          }
          return const PromptInputEndedEvent();
        }
        if (_previewRunning && !input.liveDuringPreview) {
          // Keep pre-ownership typeahead undecoded until ownership ends. In
          // particular an Enter in that typeahead must end the resuming
          // editor's line at consumption time, not be swallowed while the
          // preview owns input.
          _previewTypeahead.add(input);
          continue;
        }
        final key = input.key!;
        final event = decodePromptInputKey(key, _decoding);
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          _writeEnterLineEnding();
        }
        // Ownership is a property of when the transport emitted the key,
        // not of when an asynchronous editing queue happened to receive it.
        // Carry that stamp with the decoded event so behavior can arbitrate
        // preview cancellation without racing reader buffering.
        return PromptInputOwnershipEvent(
          event,
          emittedDuringInputOwnership: input.liveDuringPreview,
        );
      }
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  /// The editable-row line ending the legacy editor writes when Enter is
  /// pressed, rendered at decode time exactly where the legacy writer
  /// emitted it. Stage and interaction decide the shape; a pressed Enter
  /// while modal help swallows keys or while a preview consumes input ends
  /// no line.
  void _writeEnterLineEnding() {
    final projection = _projection;
    if (projection == null) return;
    if (projection.helpActive || _previewRunning) return;
    if (_linear) {
      runtime.write(() => runtime.output.writeln());
      return;
    }
    if (projection.textContract) {
      runtime.write(() {
        runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
        runtime.output.writeln();
      });
      _richLiveRowsDrawn = false;
      return;
    }
    if (projection.stage == CronProjectionStage.review &&
        projection.lineText != null) {
      // Rich review editing is linear-command editing over a rich editable
      // row: a non-empty line rewrites the prompt prefix before ending. An
      // empty line activates the focused review action through the
      // interception instead, ending nothing.
      if (_lastLineText.isNotEmpty) {
        final promptPrefix = structureLivePrefix(
          structure,
          ascii: _structureAscii(profile),
        );
        runtime.write(() {
          runtime.output.write(
            '\r\x1b[2K$promptPrefix${DisplayText.from(_lastLineText).value}',
          );
          runtime.output.writeln();
        });
      }
      return;
    }
    // The rich field-cell stage parks below its region when the draft is
    // accepted; that placement is rendering ownership handled when the
    // stage closes, never a behavior concern.
  }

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

  /// Writes one guidance notice exactly as the legacy cron workflow's
  /// writeNotice did: a structural hint block measured against the declared
  /// geometry, taking over the current line first in rich interaction.
  void _writeStageHint(String text) {
    if (!_linear) runtime.output.write('\r\x1b[2K');
    _structureSpine(
      profile,
      structure: structure,
      width: profile == null ? null : _textInputWidth(profile!),
      background: colors.background,
      border: colors.border,
    ).hint(runtime.output, text, foreground: colors.foreground);
  }

  /// Writes one compact editor event exactly as the legacy shared editor's
  /// writeEvent did.
  void _writeEditorEvent(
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

  @override
  void present(PresentationProjection projection) {
    if (projection is! CronProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'CronInput behavior submitted an unknown projection.',
      );
    }
    final previous = _projection;
    // Leaving the rich field-cell stage parks the cursor below the region,
    // exactly where the legacy stage ended before review output began.
    if (_cellStageOpen &&
        (projection.stage == CronProjectionStage.review ||
            projection.cells == null)) {
      runtime.write(_parkBelowRegion);
      _cellStageOpen = false;
    }
    _projection = projection;
    if (projection.previewRunning != null) {
      final wasRunning = _previewRunning;
      _previewRunning = projection.previewRunning!;
      if (wasRunning && !_previewRunning) {
        _restorePreviewTypeahead();
      }
    }
    if (projection.lineText != null) _lastLineText = projection.lineText!;

    if (projection.textContract) {
      _presentTextContract(projection);
      return;
    }
    if (projection.cells != null) {
      _presentCellStage(projection, previous);
      return;
    }
    _presentLinearWorkflow(projection);
  }

  // -------------------------------------------------------------------
  // Linear and review rendering.
  // -------------------------------------------------------------------

  void _presentLinearWorkflow(CronProjection projection) {
    runtime.write(() {
      // Modal help owns painting while open; the runtime centralizes the
      // open/dismiss state machine and deferred-feedback restoration.
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          _writeEditorEvent(
            projection.help?.map((line) => line.value).join('\n') ?? '',
            closes: true,
          );
        },
        repaintPrompt: () {},
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) {
        return;
      }
      final transcriptHelp = projection.help;
      if (!projection.helpActive && transcriptHelp != null) {
        _StructureSpine(
          structure: structure,
          ascii: _structureAscii(profile),
          width: profile == null ? null : _textInputWidth(profile!),
          background: colors.background,
          border: colors.border,
          outputProfile: profile,
        ).write(
          runtime.output,
          transcriptHelp.map((line) => line.value).join('\n'),
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
        return;
      }
      final opening = projection.openingNotices;
      if (opening != null) {
        for (final notice in opening) {
          _writeStageHint(notice);
        }
      }
      final validation = projection.validation?.value;
      if (validation != null) {
        _renderTextInputValidation(
          runtime.output,
          validation,
          linear: _linear,
          instructions: instructions,
          outputProfile: profile,
          colors: colors,
          structure: structure,
        );
      }
      // A successful submission projection is outcome evidence only. Enter
      // already ended the editable row; the legacy editor does not echo the
      // submitted draft a second time before leaving the stage.
      if (projection.submission != null && validation == null) return;
      final notice = projection.notice;
      if (notice != null) {
        if (projection.noticeKind == CronNoticeKind.warning) {
          // An editor rejection: the shared editor's compact warning event.
          if (!_linear && projection.lineText != null) {
            runtime.output.writeln();
          }
          _writeEditorEvent(
            notice,
            closes: true,
            compact: true,
            event: StageEvent.warning,
          );
        } else {
          _writeStageHint(notice);
        }
      }
      final helpTranscript = projection.helpTranscript;
      if (helpTranscript != null) {
        _writeEditorEvent(helpTranscript, closes: true);
      }
      final instants = projection.reportInstants;
      if (instants != null) {
        for (final instant in instants) {
          _structureSpine(
            profile,
            structure: structure,
            width: profile == null ? null : _textInputWidth(profile!),
            background: colors.background,
            border: colors.border,
          ).write(
            runtime.output,
            instant,
            foreground: colors.foreground,
            closes: true,
          );
        }
      }
      if (modalHelp == ProjectionModalHelpPresentation.notModal ||
          modalHelp ==
              ProjectionModalHelpPresentation.dismissalContinuesProjection) {
        _presentLineEcho(projection);
      }
    });
  }

  void _presentLineEcho(CronProjection projection) {
    final text = projection.lineText;
    if (text == null) return;
    if (_linear) {
      final activeProfile = profile;
      final spine = _StructureSpine(
        structure: structure,
        ascii: _structureAscii(activeProfile),
        width: activeProfile == null ? null : _textInputWidth(activeProfile),
        background: colors.background,
        border: colors.border,
        outputProfile: activeProfile,
      );
      spine.write(
        runtime.output,
        'Current text: ${DisplayText.from(text).value}',
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
      );
      spine.write(
        runtime.output,
        'Cursor position: ${projection.lineCaret} of ${projection.lineLength} graphemes.',
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
        closes: true,
      );
      return;
    }
    _repaintRichLineEditor(projection);
  }

  /// The rich review editor's live-row repaint, lifted from the legacy
  /// shared editor's non-sequential display path.
  void _repaintRichLineEditor(CronProjection projection) {
    final output = runtime.output;
    final activeProfile = profile;
    final ascii = _structureAscii(activeProfile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final totalWidth = activeProfile == null
        ? null
        : _textInputWidth(activeProfile);
    final text = projection.lineText ?? '';
    final chars = text.characters.toList();
    final caret = projection.lineCaret.clamp(0, chars.length);
    final displayMap = TextDisplayMap(text);
    var start = 0;
    var end = chars.length;
    if (totalWidth != null) {
      final budget = (totalWidth - liveCells - 2).clamp(
        0,
        _textInputTotalWidthCap,
      );
      int cellsOf(int index) => displayMap.entries[index].cellWidth;
      var used = displayMap.caretCells(caret);
      while (start < caret && used > budget) {
        used -= cellsOf(start++);
      }
      end = caret;
      while (end < chars.length && used + cellsOf(end) <= budget) {
        used += cellsOf(end++);
      }
    }
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}${_colorText(displayMap.displayBetween(start, caret), colors.foreground, colors.background, activeProfile)}\x1b[s${_colorText(displayMap.displayBetween(caret, end), colors.foreground, colors.background, activeProfile)}${end < chars.length ? '>' : ''}\x1b[u',
    );
    // The cron review editor draws no live preview or hint rows, so nothing
    // follows the editable row repaint.
  }

  // -------------------------------------------------------------------
  // Rich field-cell stage rendering, lifted from the legacy stage: token
  // layout, windowing, caret placement, cursor movement and notices are
  // all renderer ownership.
  // -------------------------------------------------------------------

  void _presentCellStage(CronProjection projection, CronProjection? previous) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_sessionRepaint);
    }
    final openingStage = !_cellStageOpen;
    if (openingStage) {
      runtime.write(() => _showCellStageNow(projection));
      _cellStageOpen = true;
    }
    // The opening projection is already painted by [_showCellStageNow];
    // repainting it immediately would duplicate the initial empty row that
    // the legacy stage emits only once.
    if (openingStage) return;
    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () => _writeCellHelp(projection),
        repaintPrompt: () {
          if (!runtime.alternateScreenTransient) {
            // Transcript dismissal rows sit below the spine's counted rows;
            // account for them before rewinding to the editable region.
            _cursorBelowTop = _bottomRow();
          }
          _repaintCellRegionNow(projection);
        },
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) {
        return;
      }
      if (modalHelp == ProjectionModalHelpPresentation.notModal ||
          modalHelp ==
              ProjectionModalHelpPresentation.dismissalContinuesProjection) {
        final notice = projection.notice;
        if (notice != null) {
          _writeCellNotice(notice);
        }
        _repaintCellRegionNow(projection);
      }
    });
  }

  /// Physical cursor row relative to the stage's first row is tracked in
  /// [_cursorBelowTop]; every write path keeps it in step with the bytes it
  /// emits, exactly as the legacy stage did.
  int _bottomRow() =>
      (_cellSpine?._lines ?? 0) +
      (runtime.session?._promptTranscriptRowCount ?? 0);

  void _moveCursorTo(int row) {
    final delta = row - _cursorBelowTop;
    if (delta > 0) {
      runtime.output.write('\x1b[${delta}B');
    } else if (delta < 0) {
      runtime.output.write('\x1b[${-delta}A');
    }
    runtime.output.write('\r');
    _cursorBelowTop = row;
  }

  void _parkBelowRegion() {
    if (!_cellStageOpen) return;
    _moveCursorTo(_bottomRow());
  }

  void _positionCaret() {
    _moveCursorTo(_regionTop + _caretRegionRow);
    if (_caretColumn > 0) runtime.output.write('\x1b[${_caretColumn}C');
  }

  /// The active-format cue always describes the focused field cell.
  String _cellCue(CronProjection projection) {
    final schema = projection.cellSchema!;
    final focus = projection.focus;
    return '${_profileName(projection)} · ${schema[focus].position}/'
        '${schema[focus].total} ${schema[focus].name} '
        '(${schema[focus].rangeCue}'
        '${schema[focus].optional ? ', optional' : ''})';
  }

  String _profileName(CronProjection projection) =>
      projection.cellSchema!.length == 5 ? 'unix' : 'quartz';

  /// The delimiters around one row item, as the legacy stage framed them.
  ({String open, String close}) _rowFrame(bool focused, bool ascii) {
    final square = cellFrame == CronCellFrame.square;
    if (!focused) {
      return (open: square ? '[ ' : '( ', close: square ? ' ]' : ' )');
    }
    final markers = ascii ? ('>', '<') : ('→', '←');
    return (
      open: '${square ? '[' : '('}${markers.$1}',
      close: '${markers.$2}${square ? ']' : ')'}',
    );
  }

  ({String text, int start}) _tailWindow(TextDisplayMap map, int budget) {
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

  ({String text, int caretCells}) _fitInner(
    String inner,
    int innerBudget,
    int caretGrapheme,
    bool ascii,
  ) {
    final map = TextDisplayMap(inner);
    int caretIndex() => caretGrapheme < 0
        ? map.entries.length
        : caretGrapheme.clamp(0, map.entries.length);

    int windowCaret(int caret, int start) => caret <= start
        ? 0
        : map.caretCells(caret.clamp(start, map.entries.length)) -
              map.caretCells(start);

    if (map.cellWidth <= innerBudget) {
      return (text: inner, caretCells: map.caretCells(caretIndex()));
    }
    if (innerBudget <= 0) return (text: '', caretCells: 0);
    final ellipsis = ascii ? '...' : '…';
    final ellipsisCells = TextDisplayMap(ellipsis).cellWidth;
    final caret = caretIndex();
    if (ellipsisCells >= innerBudget) {
      final tail = _tailWindow(map, innerBudget);
      return (text: tail.text, caretCells: windowCaret(caret, tail.start));
    }
    if (2 * ellipsisCells > innerBudget) {
      final tail = _tailWindow(map, innerBudget - ellipsisCells);
      return (
        text: '$ellipsis${tail.text}',
        caretCells: ellipsisCells + windowCaret(caret, tail.start),
      );
    }
    var markLeft = true;
    var markRight = true;
    for (var pass = 0; pass < 3; pass++) {
      final reserve =
          (markLeft ? ellipsisCells : 0) + (markRight ? ellipsisCells : 0);
      final budget = innerBudget - reserve;
      var used = map.caretCells(caret);
      var start = 0;
      while (start < caret && used > budget) {
        used -= map.entries[start].cellWidth;
        start++;
      }
      var end = caret;
      while (end < map.entries.length &&
          used + map.entries[end].cellWidth <= budget) {
        used += map.entries[end].cellWidth;
        end++;
      }
      final hidesLeft = start > 0;
      final hidesRight = end < map.entries.length;
      if (hidesLeft == markLeft && hidesRight == markRight) {
        final shown =
            '${hidesLeft ? ellipsis : ''}'
            '${map.entries.sublist(start, end).map((entry) => entry.original).join()}'
            '${hidesRight ? ellipsis : ''}';
        return (
          text: shown,
          caretCells:
              (hidesLeft ? ellipsisCells : 0) +
              (caret < start
                  ? 0
                  : map.caretCells(caret.clamp(start, end)) -
                        map.caretCells(start)),
        );
      }
      markLeft = hidesLeft;
      markRight = hidesRight;
    }
    final tail = _tailWindow(map, innerBudget);
    return (text: tail.text, caretCells: windowCaret(caret, tail.start));
  }

  ({String text, int caretCells}) _rowToken(
    String inner,
    _StructureSpine spine,
    bool ascii, {
    required bool focused,
    int caret = -1,
  }) {
    final frame = _rowFrame(focused, ascii);
    final openCells = TextDisplayMap(frame.open).cellWidth;
    final budget = spine.bodyWriteWidth;
    String shown;
    int innerCaret;
    if (budget == null) {
      shown = inner;
      final map = TextDisplayMap(inner);
      innerCaret = caret < 0
          ? map.cellWidth
          : map.caretCells(caret.clamp(0, map.entries.length));
    } else {
      final fixed = openCells + TextDisplayMap(frame.close).cellWidth;
      final map = TextDisplayMap(inner);
      if (fixed + map.cellWidth <= budget) {
        shown = inner;
        innerCaret = caret < 0
            ? map.cellWidth
            : map.caretCells(caret.clamp(0, map.entries.length));
      } else {
        final fit = _fitInner(inner, budget - fixed, caret, ascii);
        shown = fit.text;
        innerCaret = fit.caretCells;
      }
    }
    return (
      text: '${frame.open}$shown${frame.close}',
      caretCells: openCells + innerCaret,
    );
  }

  ({List<String> lines, List<String> tokens, int caretLine, int caretColumn})
  _layoutCellRows(
    CronProjection projection,
    _StructureSpine spine,
    bool ascii,
  ) {
    final schema = projection.cellSchema!;
    final cells = projection.cells!;
    final carets = projection.carets!;
    final focus = projection.focus;
    final tokens = <({String text, int caretCells})>[
      for (var i = 0; i < schema.length; i++)
        _rowToken(
          cells[i].isEmpty ? ' ' : cells[i],
          spine,
          ascii,
          focused: i == focus,
          caret: carets[i],
        ),
    ];
    final tokenTexts = [for (final token in tokens) token.text];
    final budget = spine.bodyWriteWidth;
    int rowPrefixCells() => structurePrefixCells(structure, ascii: ascii);
    if (budget == null) {
      var column = 0;
      var caretColumn = 0;
      for (var t = 0; t < tokens.length; t++) {
        if (t == focus) caretColumn = column + tokens[t].caretCells;
        column += TextDisplayMap(tokens[t].text).cellWidth + (t == 0 ? 0 : 1);
      }
      return (
        lines: [tokenTexts.join(' ')],
        tokens: tokenTexts,
        caretLine: 0,
        caretColumn: rowPrefixCells() + caretColumn,
      );
    }
    final lines = <String>[];
    final line = StringBuffer();
    var used = 0;
    var started = false;
    var lineIndex = 0;
    var caretLine = 0;
    var caretColumn = 0;
    for (var t = 0; t < tokens.length; t++) {
      final token = tokens[t];
      final tokenCells = TextDisplayMap(token.text).cellWidth;
      if (started && used + 1 + tokenCells > budget) {
        lines.add(line.toString());
        line.clear();
        used = 0;
        started = false;
        lineIndex++;
      }
      final startColumn = started ? used + 1 : 0;
      if (t == focus) {
        caretLine = lineIndex;
        caretColumn = startColumn + token.caretCells;
      }
      if (started) {
        line.write(' ');
        used += 1;
      }
      line.write(token.text);
      used += tokenCells;
      started = true;
    }
    if (started) lines.add(line.toString());
    return (
      lines: lines,
      tokens: tokenTexts,
      caretLine: caretLine,
      caretColumn: rowPrefixCells() + caretColumn,
    );
  }

  ({List<String> lines, int caretLine, int caretColumn}) _renderCellRegion(
    CronProjection projection,
    _StructureSpine spine,
    bool ascii,
  ) {
    final layout = _layoutCellRows(projection, spine, ascii);
    final buffer = StringBuffer();
    final savedLines = spine._lines;
    final savedOpen = spine._open;
    final savedClosed = spine._closed;
    final savedPendingClose = spine._pendingClose;
    spine._open = true;
    spine._closed = false;
    spine._pendingClose = false;
    try {
      for (final row in layout.lines) {
        spine.write(
          buffer,
          row,
          foreground: colors.foreground,
          atomicText: layout.tokens,
        );
      }
      spine.write(buffer, _cellCue(projection), foreground: colors.foreground);
      // The cue is protected content and stays visible when optional
      // instructions are hidden; the hint keeps only the primary action
      // and help route, matching the shared hidden floor.
      spine.hint(
        buffer,
        _resolvedInstructions(instructions) == InstructionDisplay.hidden
            ? 'Enter ${previewConfigured ? 'reviews' : 'submits'}; '
                  'F1 opens help.'
            : 'Tab/Shift-Tab move; Enter '
                  '${previewConfigured ? 'reviews' : 'submits'}; '
                  'F1 help; Esc cancels.',
        foreground: colors.foreground,
      );
    } finally {
      spine._lines = savedLines;
      spine._open = savedOpen;
      spine._closed = savedClosed;
      spine._pendingClose = savedPendingClose;
    }
    final rendered = buffer.toString().split('\n');
    if (rendered.isNotEmpty && rendered.last.isEmpty) rendered.removeLast();
    return (
      lines: rendered,
      caretLine: layout.caretLine,
      caretColumn: layout.caretColumn,
    );
  }

  void _showCellStageNow(CronProjection projection) {
    final activeProfile = profile;
    final geometry = activeProfile?.geometry;
    if (geometry != null) runtime.session?._setPromptGeometry(geometry);
    final spine = _structureSpine(
      activeProfile,
      structure: structure,
      width: activeProfile == null ? null : _textInputWidth(activeProfile),
      background: colors.background,
      border: colors.border,
      rich: true,
      session: runtime.session,
    );
    _cellSpine = spine;
    final out = runtime.output;
    if (_cursorBelowTop > 0 || _bottomRow() > 0) _moveCursorTo(_bottomRow());
    spine.reset(out);
    spine.opening(
      out,
      title: '${projection.label.value}.',
      body: '',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    _regionTop = spine._lines;
    final region = _renderCellRegion(projection, spine, spine.ascii);
    out.write('${region.lines.join('\n')}\n');
    spine.countRows(region.lines.length);
    _regionRows = region.lines.length;
    _caretRegionRow = region.caretLine;
    _caretColumn = region.caretColumn;
    _cursorBelowTop = _regionTop + region.lines.length;
    out.write('\r');
    _positionCaret();
  }

  void _repaintCellRegionNow(CronProjection projection) {
    final spine = _cellSpine;
    if (spine == null) return;
    final activeProfile = profile;
    spine.width = activeProfile == null ? null : _textInputWidth(activeProfile);
    final out = runtime.output;
    final region = _renderCellRegion(projection, spine, spine.ascii);
    final count = region.lines.length;
    _moveCursorTo(_regionTop);
    final buffer = StringBuffer();
    for (var i = 0; i < count; i++) {
      buffer.write('\x1b[2K${region.lines[i]}');
      if (i < count - 1) buffer.write('\n\r');
    }
    for (var row = count; row < _regionRows; row++) {
      buffer.write('\n\r\x1b[2K');
    }
    out.write(buffer.toString());
    _cursorBelowTop =
        _regionTop + (count > _regionRows ? count : _regionRows) - 1;
    out.write('\r');
    _regionRows = count;
    _caretRegionRow = region.caretLine;
    _caretColumn = region.caretColumn;
    _positionCaret();
  }

  /// The session's repaint hook: feedback writes transcript rows below the
  /// region and then asks for a repaint. The cursor advanced by exactly the
  /// newly recorded rows, so the tracked position stays exact.
  void _sessionRepaint() {
    final projection = _projection;
    if (projection == null || projection.cells == null) return;
    final pending = runtime.session?._promptTranscriptRowCount ?? 0;
    _cursorBelowTop += pending - _lastPendingRows;
    if (_cursorBelowTop < 0) _cursorBelowTop = 0;
    _lastPendingRows = pending;
    _repaintCellRegionNow(projection);
  }

  /// Emits a structural notice below the stage, parking the cursor first so
  /// the notice never corrupts the editable region; the repaint follows.
  void _writeCellNotice(String text) {
    _moveCursorTo(_bottomRow());
    runtime.output.write('\x1b[2K');
    _cellSpine?.write(
      runtime.output,
      text,
      foreground: colors.foreground,
      closes: true,
      event: StageEvent.warning,
    );
    _cursorBelowTop = _bottomRow();
  }

  /// Writes stage help content on the alternate screen or below the stage,
  /// matching the legacy writer: muted content wrapped as its own
  /// structural block measured against live geometry.
  void _writeCellHelp(CronProjection projection) {
    final activeProfile = profile;
    final text = projection.help?.map((line) => line.value).join('\n') ?? '';
    if (runtime.alternateScreenTransient) {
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
      return;
    }
    // Transcript help appends below the stage through the stage spine so
    // its rows stay inside the rewind count.
    _moveCursorTo(_bottomRow());
    runtime.output.write('\x1b[2K');
    _cellSpine?.write(
      runtime.output,
      text,
      foreground: colors.muted,
      closes: true,
      prose: true,
    );
    _cursorBelowTop = _bottomRow();
  }

  // -------------------------------------------------------------------
  // Non-preview shared text-contract rendering, mirroring the proven
  // TextInput slice interpretation with the cron dialect label.
  // -------------------------------------------------------------------

  void _presentTextContract(CronProjection projection) {
    if (_linear) {
      _presentLinearWorkflow(projection);
      return;
    }
    // As in the proven TextInput slice, a successful submission projection
    // only records outcome evidence; the Enter line ending has already been
    // written and no post-submission repaint follows it.
    if (projection.submission != null && projection.validation == null) {
      return;
    }
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintTextContractRich);
    }
    runtime.write(() {
      final validation = projection.validation?.value;
      if (validation != null) {
        _renderTextInputValidation(
          runtime.output,
          validation,
          linear: false,
          instructions: instructions,
          outputProfile: profile,
          colors: colors,
          structure: structure,
        );
      }
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          runtime.write(() {
            if (!runtime.alternateScreenTransient) {
              runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
              runtime.output.write('\r\x1b[2K\n');
            }
            _spine().write(
              runtime.output,
              projection.help?.map((line) => line.value).join('\n') ?? '',
              foreground: colors.foreground,
              closes: true,
              prose: true,
            );
          });
        },
        repaintPrompt: _repaintTextContractRich,
      );
      if (modalHelp != ProjectionModalHelpPresentation.notModal) return;
      _repaintTextContractRich();
    });
  }

  void _repaintTextContractRich() {
    final projection = _projection;
    if (projection == null) return;
    final output = runtime.output;
    final activeProfile = profile;
    final ascii = _structureAscii(activeProfile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final width = activeProfile == null ? null : _textInputWidth(activeProfile);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final text = projection.lineText ?? '';
    final chars = text.characters.toList();
    final caret = projection.lineCaret.clamp(0, chars.length);
    final displayMap = TextDisplayMap(text);
    var start = 0;
    var end = chars.length;
    if (width != null) {
      final budget = (width - liveCells - 2).clamp(0, _textInputTotalWidthCap);
      int cellsOf(int index) => displayMap.entries[index].cellWidth;
      var used = displayMap.caretCells(caret);
      while (start < caret && used > budget) {
        used -= cellsOf(start++);
      }
      end = caret;
      while (end < chars.length && used + cellsOf(end) <= budget) {
        used += cellsOf(end++);
      }
    }
    final before = _colorText(
      displayMap.displayBetween(start, caret),
      colors.foreground,
      colors.background,
      activeProfile,
    );
    final after = _colorText(
      displayMap.displayBetween(caret, end),
      colors.foreground,
      colors.background,
      activeProfile,
    );
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}$before\x1b[s$after${end < chars.length ? '>' : ''}\x1b[u',
    );
    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final guidance = _textInputGuidance(
      linear: false,
      instructions: instructions,
    );
    final rows = <String>[
      for (final row in _wrapText(guidance, hintWidth, prose: true))
        if (row.isNotEmpty) row,
    ];
    output.write('\x1b[s');
    for (var index = 0; index < rows.length; index++) {
      output.write('\n\r\x1b[2K');
      final hintPrefix = usesStructurePrefix(structure)
          ? (index == rows.length - 1
                ? glyphsFor(structure, ascii: ascii).end
                : livePrefix)
          : usesStructureEnclosure(structure)
          ? '  '
          : headingHint != null
          ? (index == 0 ? headingHint.first : headingHint.continuation)
          : livePrefix;
      output.write(
        _colorText(
          '$hintPrefix${rows[index]}',
          colors.muted,
          colors.background,
          activeProfile,
        ),
      );
    }
    output.write('\x1b[J\x1b[u');
    _richLiveRowsDrawn = rows.isNotEmpty;
  }

  void finish() {
    runtime.keys.onKey = null;
    runtime.finishRendering(
      beforeModalAbort: () {
        if (_richLiveRowsDrawn) {
          runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
          _richLiveRowsDrawn = false;
        }
        if (_cellStageOpen) {
          runtime.write(_parkBelowRegion);
          _cellStageOpen = false;
        }
      },
    );
  }
}

/// Runs the projection-based CronInput behavior through the owned session.
Future<PromptResult<CronExpression>> promptProjectionCronInputWithSession(
  TerminalSession session, {
  required String label,
  required CronProfile profile,
  String initialValue = '',
  CronPreviewConfig? preview,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  CronCellFrame cellFrame = CronCellFrame.square,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<CronExpression>((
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
    return Unavailable<CronExpression>(resolution.unavailableReason!);
  }
  final adapter = ProjectionCronInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    cronProfile: profile,
    instructions: instructions,
    cellFrame: cellFrame,
    previewConfigured: preview != null,
  );
  final behavior = ProjectionCronInput(
    label,
    profile: profile,
    initialValue: initialValue,
    preview: preview,
    supplementaryHelp: supplementaryHelp,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    return await behavior.prompt(adapter);
  } finally {
    adapter.finish();
  }
});
