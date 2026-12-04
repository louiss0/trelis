part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for PathInput,
/// FilePicker and DirectoryPicker.
///
/// The adapter owns decoded input, structural rows, width, glyphs, colour,
/// geometry, live-row painting, modal help and resize coordination. Behavior
/// across the seam submits semantic filesystem projections only.
final class ProjectionFilesystemSessionAdapter implements PromptSurface {
  /// Browser kinds decode navigation gestures (arrows, paging, home/end)
  /// rather than entry-editing control keys; PathInput keeps line editing.
  static const _browserDecoding = PromptInputDecoding(
    gestureChords: true,
    editingControlKeys: false,
  );

  ProjectionFilesystemSessionAdapter({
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
    required this.base,
    required this.target,
    required this.allowNonexistent,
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
  final FilesystemProjectionKind kind;
  final String base;
  final String target;
  final bool allowNonexistent;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  FilesystemProjection? _projection;
  _StructureSpine? _spine;
  bool _richLiveRowsDrawn = false;
  bool _helpActive = false;

  bool get _rich => interaction == PromptSurfaceInteraction.rich;
  bool get _browser => kind != FilesystemProjectionKind.pathInput;

  int? get _width => profile == null ? null : _textInputWidth(profile!);

  _StructureSpine _newSpine({bool rich = false}) => _structureSpine(
    profile,
    structure: structure,
    width: _width,
    background: colors.background,
    border: colors.border,
    rich: rich,
    session: runtime.session,
  );

  _StructureSpine _eventSpine() => _StructureSpine(
    structure: structure,
    ascii: _structureAscii(profile),
    width: _width,
    // The legacy filesystem family never passed its component palette into the
    // shared line editor. Editor-owned sequential reports, paste notices and
    // modal help therefore keep the default terminal palette even when the
    // surrounding component frame is themed.
    background: ColorThemes.terminalDefault.background,
    border: ColorThemes.terminalDefault.border,
    outputProfile: profile,
  );

  /// A fresh prose spine for component-owned events outside the shared editor.
  ///
  /// Browser review messages historically use a new stage spine rather than the
  /// repeatedly reset browsing spine, while retaining the component palette.
  _StructureSpine _stageEventSpine() => _StructureSpine(
    structure: structure,
    ascii: _structureAscii(profile),
    width: _width,
    background: colors.background,
    border: colors.border,
    outputProfile: profile,
  );

  void open() {
    if (_browser) {
      _spine = _newSpine(rich: _rich);
    } else {
      _spine = _newSpine();
      runtime.write(() {
        final spine = _spine!;
        spine.opening(
          runtime.output,
          title: '$label.',
          body:
              'Base: $base. ${allowNonexistent ? 'Nonexistent targets permitted' : 'Existing target required'}; target type: $target.',
          foreground: colors.foreground,
          bodyForeground: colors.foreground,
        );
        spine.write(
          runtime.output,
          'Literal native path; no shell expansion. Returned paths do not guarantee later operations succeed.',
          foreground: colors.muted,
        );
        final guidance = _rich
            ? 'Enter edits the path, then review and confirm. F1 opens help; Escape cancels; Ctrl+C interrupts.'
            : r'Enter edits the path, then review and confirm. Exact /help and /cancel are commands; quote them with a backslash. Double a leading backslash: enter three for a UNC pair. Identified paste is literal. Escape cancels; Ctrl+C interrupts.';
        if (_rich || interaction == PromptSurfaceInteraction.screenReader) {
          spine.closeEnclosure(runtime.output);
        }
        if (!_rich) {
          spine.hint(runtime.output, guidance, foreground: colors.muted);
        }
      });
    }
    transcript?._event(TextInputPresentationEventKind.opened, text: label);
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) return const PromptInputEndedEvent();
      final event = decodePromptInputKey(
        key,
        _browser ? _browserDecoding : const PromptInputDecoding(),
      );
      final editing =
          !_browser ||
          interaction != PromptSurfaceInteraction.rich ||
          _projection?.editor != null;
      if (event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter &&
          editing &&
          !_helpActive) {
        runtime.write(() {
          if (_rich) _finishLiveRows();
          runtime.output.writeln();
        });
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  void _writeEvent(
    String text, {
    bool closes = false,
    bool compact = false,
    StageEvent event = StageEvent.body,
  }) {
    _eventSpine().write(
      runtime.output,
      text,
      foreground: ColorThemes.terminalDefault.muted,
      closes: closes,
      compact: compact,
      event: event,
      prose: true,
    );
  }

  TerminalColor _noticeColor(FilesystemNoticeKind kind) => switch (kind) {
    FilesystemNoticeKind.warning => colors.warning,
    FilesystemNoticeKind.accent => colors.accent,
    FilesystemNoticeKind.success => colors.success,
    FilesystemNoticeKind.muted => colors.muted,
    FilesystemNoticeKind.body => colors.foreground,
  };

  void _writeNotices(FilesystemProjection projection) {
    for (final notice in projection.notices) {
      // Browser workflow notices historically use the browsing stage spine;
      // review/literal-path notices use an event spine in the legacy code. The
      // structural result is identical for plain grammars and preserving the
      // split keeps enclosure/heading grammars truthful.
      if (!(_browser && projection.stage == FilesystemProjectionStage.review)) {
        _spine!.write(
          runtime.output,
          notice.text,
          foreground: _noticeColor(notice.kind),
          closes: notice.closes,
          event: notice.kind == FilesystemNoticeKind.warning
              ? StageEvent.warning
              : StageEvent.body,
        );
      } else {
        _stageEventSpine().write(
          runtime.output,
          notice.text,
          foreground: _noticeColor(notice.kind),
          closes: notice.closes,
          event: notice.kind == FilesystemNoticeKind.warning
              ? StageEvent.warning
              : StageEvent.body,
        );
      }
    }
  }

  /// Erases live rows drawn below the rich editable row.
  void _finishLiveRows() {
    if (!_richLiveRowsDrawn) return;
    _richLiveRowsDrawn = false;
    runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
  }

  /// Ends the current rich editable row before modal output owns painting.
  void _finishEditableRow() {
    if (!_rich) return;
    _finishLiveRows();
    runtime.output.write('\r\x1b[2K\n');
  }

  static const _richWindowSize = 10;

  bool get _multi => kind == FilesystemProjectionKind.filesPicker;

  void _drawBrowsing(FilesystemProjection projection) {
    final spine = _spine!;
    spine.width = _width;
    spine.reset(runtime.output);
    final targetDescription = _multi
        ? 'existing files; Space toggles, Enter reviews the selection'
        : projection.target == 'directory'
        ? 'one existing directory; descend and run /select to choose'
        : 'one existing file';
    spine.opening(
      runtime.output,
      title: '$label.',
      body: 'Current directory: ${projection.currentDirectory}. $targetDescription.',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    if (_rich) {
      spine.write(
        runtime.output,
        'Up/Down navigate; Right opens a directory; Left or /parent moves up. Type / for commands. F1 help; Escape cancels; Ctrl+C interrupts.',
        foreground: colors.muted,
      );
    } else {
      spine.write(
        runtime.output,
        'Type an entry number and press Enter to activate it. Commands: /parent, /refresh, /hidden, /links N${projection.target == 'directory' && !_multi ? ', /select' : ''}, /next, /previous.',
        foreground: colors.muted,
      );
    }
    final selectionNote = _multi
        ? ' Selected: ${projection.selectedPaths.length}.'
        : '';
    spine.write(
      runtime.output,
      'Hidden entries: ${projection.showHidden ? 'shown' : 'hidden'}. Links require explicit per-open approval. The base is not a sandbox.$selectionNote',
      foreground: colors.warning,
      closes: true,
      event: StageEvent.warning,
    );
    final listingError = projection.listingError;
    if (listingError != null) {
      spine.write(
        runtime.output,
        listingError,
        foreground: colors.warning,
        event: StageEvent.warning,
      );
      return;
    }
    final entries = projection.entries;
    if (entries.isEmpty) {
      spine.write(
        runtime.output,
        'No entries.',
        foreground: colors.muted,
      );
      return;
    }
    final typeAhead = projection.typeAheadPrefix;
    if (_rich && typeAhead.isNotEmpty) {
      spine.write(
        runtime.output,
        'Jump: $typeAhead',
        foreground: colors.muted,
        event: StageEvent.state,
      );
    }
    final focus = projection.focusReference;
    final List<FilesystemBrowsingEntry> shown;
    if (_rich) {
      if (entries.length <= _richWindowSize) {
        shown = entries;
      } else {
        final focusedIndex = focus < 1 ? 0 : focus - 1;
        var start = focusedIndex - _richWindowSize ~/ 2;
        if (start < 0) start = 0;
        if (start + _richWindowSize > entries.length) {
          start = entries.length - _richWindowSize;
        }
        shown = entries.sublist(start, start + _richWindowSize);
        if (start > 0) {
          spine.write(
            runtime.output,
            '↑ $start more',
            foreground: colors.muted,
          );
        }
      }
    } else {
      final pageSize = projection.pageSize;
      final pages = (entries.length + pageSize - 1) ~/ pageSize;
      spine.write(
        runtime.output,
        'Page ${projection.page + 1} of $pages.',
        foreground: colors.muted,
        event: StageEvent.state,
      );
      shown = entries
          .skip(projection.page * pageSize)
          .take(pageSize)
          .toList();
    }
    final focusMarker = _structureAscii(profile) ? '> ' : '❯ ';
    for (final entry in shown) {
      final focused = _rich && entry.reference == focus;
      final toggle = _multi && entry.type == 'file'
          ? projection.selectedPaths.contains(entry.path)
              ? '[x] '
              : '[ ] '
          : '';
      spine.write(
        runtime.output,
        '${focused ? focusMarker : ''}${entry.reference}. $toggle${entry.name} [${entry.type}]',
        foreground: focused ? colors.accent : colors.foreground,
      );
    }
    if (_rich && entries.length > _richWindowSize) {
      final lastShown = shown.last.reference;
      if (lastShown < entries.length) {
        spine.write(
          runtime.output,
          '↓ ${entries.length - lastShown} more',
          foreground: colors.muted,
        );
      }
    }
  }

  void _writeLinearEditor(FilesystemProjection projection) {
    final editor = projection.editor;
    if (editor == null || !editor.visible) return;
    final text =
        editor.editable.beforeCaret.value + editor.editable.afterCaret.value;
    final spine = _eventSpine();
    spine.write(
      runtime.output,
      'Current text: $text',
      foreground: ColorThemes.terminalDefault.muted,
      compact: true,
      event: StageEvent.state,
    );
    spine.write(
      runtime.output,
      'Cursor position: ${editor.caret} of ${editor.length} graphemes.',
      foreground: ColorThemes.terminalDefault.muted,
      compact: true,
      event: StageEvent.state,
      closes: true,
    );
  }

  String? get _richBottomHint {
    final projection = _projection;
    if (projection == null ||
        kind != FilesystemProjectionKind.pathInput ||
        projection.stage != FilesystemProjectionStage.entry) {
      return null;
    }
    return 'Enter edits the path, then review and confirm. F1 opens help; Escape cancels; Ctrl+C interrupts.';
  }

  /// Paints the rich editable row. Measurement, display-safe mapping,
  /// narrow-terminal scrolling, structural prefix and caret placement are all
  /// renderer-owned here.
  void _repaintRich() {
    final projection = _projection;
    if (projection == null ||
        projection.helpActive ||
        (projection.submission?.accepted ?? false)) {
      return;
    }
    // Rich browsing is a cursor-driven frame: the whole listing repaints in
    // place so focus movement, windowing, toggles and type-ahead stay visible
    // even when no command line is open.
    if (_browser && projection.stage == FilesystemProjectionStage.browse) {
      _drawBrowsing(projection);
    }
    final editor = projection.editor;
    if (editor == null || !editor.visible) {
      return;
    }
    final output = runtime.output;
    final text =
        editor.editable.beforeCaret.value + editor.editable.afterCaret.value;
    final chars = text.characters.toList();
    final caret = editor.caret.clamp(0, chars.length);
    final displayMap = TextDisplayMap(text);
    final ascii = _structureAscii(profile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final width = _width;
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
    final composition = _composeTextInput(
      TextInputPresentationContent(
        label: DisplayText.from(''),
        context: DisplayText.from(''),
        editable: TextInputEditableRegion(
          beforeCaret: DisplayText.from(
            displayMap.displayBetween(start, caret),
          ),
          afterCaret: DisplayText.from(displayMap.displayBetween(caret, end)),
        ),
      ),
    );
    final editable = _slot(composition, PresentationSlot.body);
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}${_colorText(_renderEditableText(editable, beforeCaret: true), ColorThemes.terminalDefault.foreground, ColorThemes.terminalDefault.background, profile)}\x1b[s${_colorText(_renderEditableText(editable, beforeCaret: false), ColorThemes.terminalDefault.foreground, ColorThemes.terminalDefault.background, profile)}${end < chars.length ? '>' : ''}\x1b[u',
    );

    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final bottomHint = interaction == PromptSurfaceInteraction.screenReader
        ? null
        : _richBottomHint;
    final rows = bottomHint == null
        ? const <String>[]
        : [
            for (final row in _wrapText(bottomHint, hintWidth, prose: true))
              if (row.isNotEmpty) row,
          ];
    if (rows.isEmpty && !_richLiveRowsDrawn) return;
    output.write('\x1b[s');
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final hintPrefix = usesStructurePrefix(structure)
          ? (index == rows.length - 1
                ? glyphsFor(structure, ascii: ascii).end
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
          ColorThemes.terminalDefault.muted,
          ColorThemes.terminalDefault.background,
          profile,
        ),
      );
    }
    if (rows.isEmpty) {
      output.write('\n\r\x1b[J\x1b[u');
    } else {
      output.write('\x1b[J\x1b[u');
    }
    _richLiveRowsDrawn = rows.isNotEmpty;
  }

  void _writeValidation(FilesystemProjection projection) {
    final validation = projection.validation?.value;
    if (validation == null) return;
    if (projection.validationIsNotice) {
      _writeEvent(
        validation,
        closes: true,
        compact: true,
        event: StageEvent.warning,
      );
      return;
    }
    _spine!.write(
      runtime.output,
      validation,
      foreground: colors.warning,
      closes: true,
      event: StageEvent.warning,
    );
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! FilesystemProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Filesystem behavior submitted an unknown projection.',
      );
    }
    final previous = _projection;
    _projection = projection;
    _helpActive = projection.helpActive;
    final editor = projection.editor;
    if (editor != null) {
      transcript?._view(
        TextInputCurrentView(
          text:
              editor.editable.beforeCaret.value +
              editor.editable.afterCaret.value,
          caret: editor.caret,
          containsPaste: editor.containsPaste,
        ),
      );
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
    if (projection.validation != null) {
      transcript?._event(
        TextInputPresentationEventKind.validation,
        text: projection.validation!.value,
      );
    }
    if (projection.helpActive || projection.transcriptHelp != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }

    if (_rich && !runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }

    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          if (_rich && !runtime.alternateScreenTransient) {
            _finishEditableRow();
          }
          _writeEvent(
            projection.help?.map((line) => line.value).join('\n') ?? '',
            closes: true,
          );
        },
        repaintPrompt: _rich
            ? _repaintRich
            : () {
                final current = _projection;
                if (current != null) _writeLinearEditor(current);
              },
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) return;
      final dismissalConsumed =
          modalHelp ==
          ProjectionModalHelpPresentation.dismissalConsumedProjection;
      final dismissalContinues =
          modalHelp ==
          ProjectionModalHelpPresentation.dismissalContinuesProjection;
      if (dismissalConsumed) return;

      // Terminal accepted submissions carry evidence but produce no additional
      // component output in the filesystem family.
      if (submission != null && submission.accepted) return;

      _writeNotices(projection);
      final transcriptHelp = projection.transcriptHelp;
      if (transcriptHelp != null) {
        _writeEvent(
          transcriptHelp.map((line) => line.value).join('\n'),
          closes: true,
        );
        return;
      }
      _writeValidation(projection);
      if (projection.redrawBrowsing && !_rich) _drawBrowsing(projection);
      if (dismissalContinues) return;
      if (_rich) {
        // Rich browsing repaints the whole listing frame in place whenever
        // browsing state is present; the command line or review editor row is
        // painted below it. Notice-only stage transitions deliberately do not
        // repaint a stale row.
        final browsing = _browser &&
            projection.stage == FilesystemProjectionStage.browse &&
            projection.redrawBrowsing;
        if ((editor != null && editor.visible) || browsing) {
          runtime.repaintPrompt();
        } else if (previous?.editor != null && editor == null) {
          // A notice-only projection follows an Enter key whose editable row
          // was already ended by the input seam; no row cleanup is needed.
        }
      } else {
        _writeLinearEditor(projection);
      }
    });
  }

  void finish() {
    runtime.finishRendering(
      beforeModalAbort: () {
        if (_richLiveRowsDrawn) {
          runtime.write(_finishLiveRows);
        }
      },
    );
  }
}

/// Runs projection-based PathInput behavior through the owned session.
Future<PromptResult<String>> promptProjectionPathInputWithSession(
  TerminalSession session, {
  required String label,
  String? base,
  String initialValue = '',
  bool allowNonexistent = false,
  required PathTarget target,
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
  final capturedBase = base ?? Directory.current.path;
  final behavior = ProjectionPathInput(
    label,
    base: capturedBase,
    initialValue: initialValue,
    allowNonexistent: allowNonexistent,
    target: target.name,
    supplementaryHelp: supplementaryHelp,
  );
  final adapter = ProjectionFilesystemSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    kind: FilesystemProjectionKind.pathInput,
    base: capturedBase,
    target: target.name,
    allowNonexistent: allowNonexistent,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await behavior.prompt(adapter);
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

/// Runs projection-based FilePicker or DirectoryPicker behavior through the
/// owned session.
Future<PromptResult<String>> promptProjectionFilesystemPickerWithSession(
  TerminalSession session, {
  required String label,
  String? base,
  required PathTarget target,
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
  final capturedBase = base ?? Directory.current.path;
  final behavior = ProjectionFilesystemPicker(
    label,
    base: capturedBase,
    target: target.name,
    supplementaryHelp: supplementaryHelp,
  );
  final adapter = ProjectionFilesystemSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    kind: target == PathTarget.directory
        ? FilesystemProjectionKind.directoryPicker
        : FilesystemProjectionKind.filePicker,
    base: capturedBase,
    target: target.name,
    allowNonexistent: false,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await behavior.prompt(adapter);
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

/// Runs projection-based filesPicker behavior through the owned session.
Future<PromptResult<List<String>>> promptProjectionFilesPickerWithSession(
  TerminalSession session, {
  required String label,
  String? base,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<List<String>>((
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
    return Unavailable<List<String>>(resolution.unavailableReason!);
  }
  final capturedBase = base ?? Directory.current.path;
  final behavior = ProjectionFilesPicker(
    label,
    base: capturedBase,
    supplementaryHelp: supplementaryHelp,
  );
  final adapter = ProjectionFilesystemSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    kind: FilesystemProjectionKind.filesPicker,
    base: capturedBase,
    target: 'file',
    allowNonexistent: false,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await behavior.prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<List<String>>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<List<String>>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<List<String>>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
    return result;
  } finally {
    adapter.finish();
  }
});
