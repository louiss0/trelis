part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for ColorInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. All
/// measurement, placement, colour, geometry, cursor movement, narrow-terminal
/// windowing and modal-help presentation live here or in the shared runtime;
/// the behavior only submits workflow state.
final class ProjectionColorInputSessionAdapter implements PromptSurface {
  ProjectionColorInputSessionAdapter({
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
    required this.instructions,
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
  final InstructionDisplay instructions;

  OutputProfile? get profile => runtime.profile;

  static const _decoding = PromptInputDecoding(gestureChords: true);

  ColorInputProjection? _projection;
  bool _enterLineEndingPending = false;
  bool _richLiveRowsDrawn = false;

  bool get _linear => interaction != PromptSurfaceInteraction.rich;

  void open() {
    runtime.write(() {
      _renderTextInputOpening(
        runtime.output,
        ProjectionColorInput.dialectLabel(label),
        required: required,
        maxLength: null,
        linear: _linear,
        instructions: instructions,
        outputProfile: profile,
        colors: colors,
        structure: structure,
        session: runtime.session,
      );
    });
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) {
        return const PromptInputEndedEvent();
      }
      final event = decodePromptInputKey(key, _decoding);
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final projection = _projection;
        if (projection == null || !projection.helpActive) {
          if (interaction == PromptSurfaceInteraction.rich &&
              _richLiveRowsDrawn) {
            runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
            _richLiveRowsDrawn = false;
          }
          runtime.write(() => runtime.output.writeln());
          _enterLineEndingPending = true;
        }
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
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

  @override
  void present(PresentationProjection projection) {
    if (projection is! ColorInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'ColorInput behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    // A successful submission projection is outcome evidence only. Enter
    // already ended the editable row; the editor does not echo the submitted
    // draft a second time before leaving the stage.
    if (projection.submission != null && projection.validation == null) {
      if (interaction == PromptSurfaceInteraction.rich) {
        runtime.unregisterPromptRepaint();
      }
      return;
    }
    if (_linear) {
      _presentLinear(projection);
    } else {
      _presentRich(projection);
    }
  }

  // -------------------------------------------------------------------
  // Linear and screen-reader rendering.
  // -------------------------------------------------------------------

  void _presentLinear(ColorInputProjection projection) {
    runtime.write(() {
      final opening = projection.openingNotices;
      if (opening != null) {
        for (final notice in opening) {
          _writeStageHint(notice);
        }
      }
      final transcriptHelp = projection.helpTranscript;
      if (transcriptHelp != null) {
        _spine().write(
          runtime.output,
          transcriptHelp,
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
        return;
      }
      final notice = projection.notice;
      if (notice != null) {
        _writeEditorEvent(notice, closes: true, event: StageEvent.warning);
      }
      final validation = projection.validation?.value;
      if (validation != null) {
        _renderTextInputValidation(
          runtime.output,
          validation,
          linear: true,
          instructions: instructions,
          outputProfile: profile,
          colors: colors,
          structure: structure,
        );
      }
      // A loop-bottom projection presents its live preview after any
      // validation error and before the editable view report, exactly as the
      // pre-migration editor fired its change callback between them.
      if (projection.previewRows != null) {
        _writePreviewRows(projection);
      }
      final text = projection.lineText;
      if (text != null) {
        final spine = _spine();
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
      }
    });
  }

  /// Writes one guidance notice exactly as the legacy workflow's writeNotice
  /// did: a structural hint block measured against the declared geometry.
  void _writeStageHint(String text) {
    _structureSpine(
      profile,
      structure: structure,
      width: profile == null ? null : _textInputWidth(profile!),
      background: colors.background,
      border: colors.border,
    ).hint(runtime.output, text, foreground: colors.foreground);
  }

  /// Writes one compact editor event exactly as the shared editor's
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

  void _writePreviewRows(ColorInputProjection projection) {
    final rows = projection.previewRows ?? const <DisplayText>[];
    if (rows.isEmpty) return;
    final previewSpine = _structureSpine(
      profile,
      structure: structure,
      width: switch (profile) {
        null => null,
        final value => _textInputWidth(value),
      },
      background: colors.background,
      border: colors.border,
    );
    if (projection.previewUnavailable) {
      previewSpine.hint(
        runtime.output,
        rows.first.value,
        foreground: colors.warning,
        suppressInScreenReader: false,
      );
    } else {
      for (var row = 0; row < rows.length; row++) {
        previewSpine.write(
          runtime.output,
          rows[row].value,
          foreground: colors.foreground,
          compact: true,
          closes: row == rows.length - 1,
        );
      }
    }
  }

  // -------------------------------------------------------------------
  // Rich rendering: one repainted region with the editable row on top and
  // the live preview rows below, exactly as the shared text editor draws
  // them. RGB/HSL cell entry replaces the editable row content with the
  // framed cell row; measurement, windowing and caret placement are
  // renderer ownership.
  // -------------------------------------------------------------------

  void _presentRich(ColorInputProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    final validation = projection.validation?.value;
    if (validation != null) {
      final endEditableRow = !_enterLineEndingPending;
      runtime.write(() {
        if (endEditableRow) {
          runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
          runtime.output.writeln();
          _richLiveRowsDrawn = false;
        }
        _renderTextInputValidation(
          runtime.output,
          validation,
          linear: false,
          instructions: instructions,
          outputProfile: profile,
          colors: colors,
          structure: structure,
        );
      });
    }
    _enterLineEndingPending = false;

    final notice = projection.notice;
    if (notice != null) {
      runtime.write(() {
        if (_richLiveRowsDrawn) {
          runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
          _richLiveRowsDrawn = false;
        }
        runtime.output.write('\r\x1b[2K\n');
        _writeEditorEvent(notice, closes: true, event: StageEvent.warning);
      });
    }

    final modalHelp = runtime.presentModalHelp(
      helpActive: projection.helpActive,
      writeHelp: () {
        runtime.write(() {
          if (!runtime.alternateScreenTransient) {
            if (_richLiveRowsDrawn) {
              runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
              _richLiveRowsDrawn = false;
            }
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
      repaintPrompt: _repaintRich,
    );
    if (modalHelp != ProjectionModalHelpPresentation.notModal) return;
    runtime.repaintPrompt();
  }

  /// The delimiters around one cell row item, as the cron stage framed them.
  ({String open, String close}) _cellFrame(bool focused, bool ascii) {
    if (!focused) return (open: '[ ', close: ' ]');
    final markers = ascii ? ('>', '<') : ('→', '←');
    return (open: '[${markers.$1}', close: '${markers.$2}]');
  }

  /// Builds the editable row content as a before-caret and after-caret pair
  /// so the shared save/restore cursor mechanism positions the terminal
  /// caret exactly at the focused cell's caret. In free-text mode this is
  /// the line split at the caret; in cell modes the framed cells row with
  /// the focused cell split at its caret.
  ({String before, String after}) _editableRow(
    ColorInputProjection projection,
  ) {
    final width = switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    };
    final ascii = _structureAscii(profile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final prefixCells = TextDisplayMap(livePrefix).cellWidth;
    final budget = width == null
        ? null
        : (width - prefixCells - 2).clamp(0, _textInputTotalWidthCap);

    if (projection.mode == ColorInputMode.text) {
      final text = projection.lineText ?? '';
      final chars = text.characters.toList();
      final caret = projection.lineCaret.clamp(0, chars.length);
      final map = TextDisplayMap(text);
      var start = 0;
      var end = chars.length;
      if (budget != null) {
        int cellsOf(int index) => map.entries[index].cellWidth;
        var used = map.caretCells(caret);
        while (start < caret && used > budget) {
          used -= cellsOf(start++);
        }
        end = caret;
        while (end < chars.length && used + cellsOf(end) <= budget) {
          used += cellsOf(end++);
        }
      }
      return (
        before: '${start > 0 ? '<' : ''}${map.displayBetween(start, caret)}',
        after:
            '${map.displayBetween(caret, end)}${end < chars.length ? '>' : ''}',
      );
    }

    // RGB/HSL cells row: framed cells joined by single spaces. Cell content
    // is inherently short (at most 12 digits plus sign and decimal point);
    // when the row exceeds the width budget the focused cell is windowed
    // around its caret and unfocused cells are tail-truncated.
    final cells = projection.cells ?? const <String>[];
    final carets = projection.carets ?? const <int>[];
    final focus = projection.focus;
    final frames = [
      for (var i = 0; i < cells.length; i++) _cellFrame(i == focus, ascii),
    ];
    var frameOverhead = cells.length - 1; // joining spaces
    for (var i = 0; i < cells.length; i++) {
      frameOverhead += TextDisplayMap('${frames[i].open}${frames[i].close}')
          .cellWidth;
    }
    final contentBudget = budget == null
        ? null
        : (budget - frameOverhead).clamp(cells.length, budget);
    final perCell = contentBudget == null
        ? null
        : (contentBudget ~/ cells.length).clamp(1, contentBudget);

    String windowContent(int index, String content, int caret) {
      if (perCell == null) return content;
      final map = TextDisplayMap(content);
      if (map.cellWidth <= perCell) return content;
      if (index != focus) {
        // Unfocused cells truncate the tail with an ellipsis.
        final ellipsis = ascii ? '.' : '…';
        final ellipsisCells = TextDisplayMap(ellipsis).cellWidth;
        var used = 0;
        final keep = <String>[];
        for (final entry in map.entries) {
          if (used + entry.cellWidth + ellipsisCells > perCell) break;
          used += entry.cellWidth;
          keep.add(entry.original);
        }
        return '${keep.join()}$ellipsis';
      }
      // The focused cell windows around its caret.
      final chars = content.characters.toList();
      final clamped = caret.clamp(0, chars.length);
      var start = 0;
      var end = chars.length;
      int cellsOf(int i) => map.entries[i].cellWidth;
      var used = map.caretCells(clamped);
      while (start < clamped && used > perCell) {
        used -= cellsOf(start++);
      }
      end = clamped;
      while (end < chars.length && used + cellsOf(end) <= perCell) {
        used += cellsOf(end++);
      }
      return map.displayBetween(start, end);
    }

    final before = StringBuffer();
    final after = StringBuffer();
    var caretPassed = false;
    for (var i = 0; i < cells.length; i++) {
      final sink = caretPassed ? after : before;
      if (i > 0) sink.write(' ');
      sink.write(frames[i].open);
      final content = windowContent(i, cells[i], carets[i]);
      if (i == focus) {
        final graphemes = cells[i].characters.toList();
        final caret = carets[i].clamp(0, graphemes.length);
        // The windowed content may be narrower than the full cell; split it
        // at the caret relative to the windowed start. Because the windowed
        // content always starts at or before the caret, splitting the full
        // content at the caret and then windowing each side consistently
        // keeps the caret exact whenever the row fits, and approximately
        // correct when truncated.
        final beforeCaret = windowContent(
          i,
          graphemes.take(caret).join(),
          caret,
        );
        final afterCaret = windowContent(i, graphemes.skip(caret).join(), 0);
        before.write(beforeCaret);
        caretPassed = true;
        after.write(afterCaret);
        after.write(frames[i].close);
      } else {
        sink.write(content);
        sink.write(frames[i].close);
      }
    }
    return (before: before.toString(), after: after.toString());
  }

  /// The active-format cue always describes the focused field cell.
  String? _cellCue(ColorInputProjection projection) {
    final schema = projection.cellSchema;
    if (schema == null) return null;
    final focus = projection.focus;
    final modeName = projection.mode == ColorInputMode.rgb ? 'RGB' : 'HSL';
    return '$modeName · ${schema[focus].position}/'
        '${schema[focus].total} ${schema[focus].name} '
        '(${schema[focus].rangeCue}'
        '${schema[focus].optional ? ', optional' : ''})';
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null) return;
    final output = runtime.output;
    final ascii = _structureAscii(profile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final width = switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    };
    final row = _editableRow(projection);
    final before = _colorText(
      row.before,
      colors.foreground,
      colors.background,
      profile,
    );
    final after = _colorText(
      row.after,
      colors.foreground,
      colors.background,
      profile,
    );
    output.write('\r\x1b[2K$livePrefix$before\x1b[s$after\x1b[u');

    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final cue = _cellCue(projection);
    // Cell modes advertise their own editing vocabulary: Tab moves across
    // cells, Up/Down steps values and F2 cycles entry modes. Free-text
    // entry keeps the shared single-line guidance exactly.
    final guidance = cue == null
        ? _textInputGuidance(linear: false, instructions: instructions)
        : 'Tab moves across cells; Up/Down step the focused cell; Enter '
              'submits. F2 switches entry mode; F1 opens help. Escape '
              'cancels; Ctrl+C interrupts.';
    final resolvedGuidance = switch (_resolvedInstructions(instructions)) {
      InstructionDisplay.compact =>
        cue == null
            ? guidance
            : 'Enter submits. F2 switches mode; F1 opens help.',
      InstructionDisplay.hidden =>
        cue == null
            ? guidance
            : 'Enter submits. F2 switches mode; F1 opens help.',
      _ => guidance,
    };
    final rows = <String>[
      if (cue != null)
        for (final row in _wrapText(cue, hintWidth, prose: true))
          if (row.isNotEmpty) row,
      for (final row in _wrapText(resolvedGuidance, hintWidth, prose: true))
        if (row.isNotEmpty) row,
    ];
    final previewRows = projection.previewRows ?? const <DisplayText>[];
    final prefixCells = TextDisplayMap(livePrefix).cellWidth;
    final previewWidth = width == null
        ? null
        : (width - prefixCells).clamp(1, width);
    output.write('\x1b[s');
    for (final previewRow in previewRows) {
      for (final wrapped in _wrapText(
        previewRow.value,
        previewWidth,
        prose: true,
      )) {
        if (wrapped.isEmpty) continue;
        output.write('\n\r\x1b[2K');
        output.write(
          _colorText(
            '$livePrefix$wrapped',
            colors.foreground,
            colors.background,
            profile,
          ),
        );
      }
    }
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
          profile,
        ),
      );
    }
    if (rows.isEmpty && previewRows.isEmpty) {
      output.write('\n\r\x1b[J\x1b[u');
    } else {
      output.write('\x1b[J\x1b[u');
    }
    _richLiveRowsDrawn = true;
  }

  void finish() {
    runtime.finishRendering(
      beforeModalAbort: () {
        if (_richLiveRowsDrawn) {
          runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
          _richLiveRowsDrawn = false;
        }
      },
    );
  }
}

/// Runs the projection-based color-entry behavior through the owned session.
Future<PromptResult<ColorValue?>> promptProjectionColorInputWithSession(
  TerminalSession session, {
  required String label,
  bool required = true,
  String initialValue = '',
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<ColorValue?>((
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
    return Unavailable<ColorValue?>(resolution.unavailableReason!);
  }
  final adapter = ProjectionColorInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    required: required,
    instructions: instructions,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    return await ProjectionColorInput(
      label,
      required: required,
      initialValue: initialValue,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
  } finally {
    adapter.finish();
  }
});
