part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for Multiline.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot.
/// Session-coordinated writing, modal help, resize repaint, interaction
/// interpretation and writer-failure propagation go through the shared
/// [ProjectionSessionRuntime] rather than adapter-private copies.
final class ProjectionMultilineSessionAdapter implements PromptSurface {
  ProjectionMultilineSessionAdapter({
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
    required this.maxLength,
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
  final bool required;
  final int? maxLength;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  MultilineProjection? _projection;
  bool _richLiveRowsDrawn = false;
  late final bool _bottomInLiveRegion;

  /// The opening parts exactly as the migrated component composes them.
  ({String title, String guidance}) _openingParts({required bool linear}) => (
    title:
        '$label (${required ? 'Required' : 'Optional'}${maxLength == null ? '' : ', maximum $maxLength graphemes'}).',
    guidance: linear
        ? 'Enter adds a line; /done accepts. /list, /edit, /insert, /remove, /help and /cancel are exact commands; /help opens help. Quote commands with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing.'
        : 'Enter inserts a newline; Ctrl+J finishes the answer. Tab selects Finish or Insert tab; Enter activates the action. Arrows move, Home/End reach line boundaries, Backspace/Delete erase. F1 opens help; Escape cancels; Ctrl+C interrupts.',
  );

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

  /// The long-lived stage spine. The migrated component writes command
  /// workflow output through one spine for the whole stage, while per-entry
  /// reports build a fresh spine of the same shape.
  late final _StructureSpine _stageSpine = _spine();

  void open() {
    _bottomInLiveRegion =
        interaction == PromptSurfaceInteraction.rich && !_spine().screenReader;
    void writeOpening() {
      _writeStructureIntro(
        _stageSpine,
        runtime.output,
        parts: _openingParts(
          linear: interaction != PromptSurfaceInteraction.rich,
        ),
        foreground: colors.foreground,
        includeGuidance: !_bottomInLiveRegion,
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
      final decoding = interaction == PromptSurfaceInteraction.rich
          ? PromptInputDecoding.multiline
          : PromptInputDecoding.singleLine;
      final event = decodePromptInputKey(key, decoding);
      if (interaction != PromptSurfaceInteraction.rich &&
          event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter) {
        // A linear entry commits its line when Enter arrives: the line ending
        // is written as the key is decoded, before behavior interprets the
        // submission, exactly where the byte-level editor ended the line.
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! MultilineProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Multiline behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    transcript?._view(
      TextInputCurrentView(
        text: projection.draft,
        caret: projection.caret,
        containsPaste: projection.containsPaste,
      ),
    );
    final submission = projection.submission;
    if (submission != null) {
      transcript?._event(
        TextInputPresentationEventKind.submitted,
        text: submission.value,
        isLiteral: submission.isLiteral,
        containsPaste: submission.containsPaste,
      );
    }
    if (submission != null && projection.validation != null) {
      transcript?._event(
        TextInputPresentationEventKind.validation,
        text: projection.validation!.value,
      );
    }
    if (projection.help != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }
    if (interaction == PromptSurfaceInteraction.rich) {
      _presentRich(projection);
    } else {
      _presentLinear(projection);
    }
  }

  // ------------------------------------------------------------------
  // Linear interpretation: committed transcript lines per emission.
  // ------------------------------------------------------------------

  void _presentLinear(MultilineProjection projection) {
    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          _writeEventSpine().write(
            runtime.output,
            projection.help?.map((line) => line.value).join('\n') ?? '',
            foreground: colors.muted,
            closes: true,
            prose: true,
          );
        },
        repaintPrompt: () {},
      );
      if (modalHelp == ProjectionModalHelpPresentation.helpOwnsPainting) {
        return;
      }
      for (final event in projection.events) {
        _writeLinearEvent(event);
      }
      if (!projection.presentsView) return;
      _writeLinearView(projection);
    });
  }

  /// Per-entry reports build a fresh spine of the stage's shape, exactly as
  /// the migrated editor's event writes did.
  _StructureSpine _writeEventSpine() {
    final activeProfile = profile;
    return _StructureSpine(
      structure: structure,
      ascii: _structureAscii(activeProfile),
      width: activeProfile == null ? null : _textInputWidth(activeProfile),
      background: colors.background,
      border: colors.border,
      outputProfile: activeProfile,
    );
  }

  void _writeLinearEvent(MultilinePresentationEvent event) {
    final out = runtime.output;
    switch (event) {
      case MultilineListEntryEvent():
        _stageSpine.write(
          out,
          '${event.index}: ${event.text}',
          foreground: colors.foreground,
          closes: event.closes,
        );
      case MultilineLineNumberPromptEvent():
        _stageSpine.write(
          out,
          'Enter line number:',
          foreground: colors.foreground,
          closes: true,
        );
      case MultilineInvalidLineNumberEvent():
        _stageSpine.write(
          out,
          'Invalid line number.',
          foreground: colors.error,
          closes: true,
          event: StageEvent.warning,
        );
      case MultilineRemoveConfirmationEvent():
        _stageSpine.write(
          out,
          'Remove line ${event.line}? Enter y to confirm.',
          foreground: colors.foreground,
          closes: true,
        );
      case MultilineEditLinePromptEvent():
        _stageSpine.write(
          out,
          'Edit line:',
          foreground: colors.foreground,
          closes: true,
        );
      case MultilineQuoteCommandsEvent():
        _stageSpine.write(
          out,
          'Quote commands to enter them as text.',
          foreground: colors.warning,
          closes: true,
          event: StageEvent.warning,
        );
      case MultilineValidationEvent():
        _stageSpine.write(
          out,
          event.message,
          foreground: colors.error,
          closes: true,
          event: StageEvent.warning,
        );
      case MultilineValueRejectionEvent():
        _writeEventSpine().write(
          out,
          event.message,
          foreground: colors.muted,
          closes: true,
          compact: true,
          event: StageEvent.warning,
          prose: true,
        );
      case MultilineInsertionRejectionEvent():
        _writeEventSpine().write(
          out,
          event.message,
          foreground: colors.muted,
          closes: true,
          compact: true,
          event: StageEvent.warning,
          prose: true,
        );
      case MultilinePasteRejectionEvent():
        _writeEventSpine().write(
          out,
          event.message,
          foreground: colors.muted,
          closes: true,
          compact: true,
          event: StageEvent.warning,
          prose: true,
        );
      case MultilineLinearHelpEvent():
        _writeEventSpine().write(
          out,
          event.text,
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
    }
  }

  void _writeLinearView(MultilineProjection projection) {
    final spine = _writeEventSpine();
    spine.write(
      runtime.output,
      'Current text: ${DisplayText.from(projection.draft).value}',
      foreground: colors.muted,
      compact: true,
      event: StageEvent.state,
    );
    spine.write(
      runtime.output,
      'Cursor position: ${projection.caret} of ${projection.length} graphemes.',
      foreground: colors.muted,
      compact: true,
      event: StageEvent.state,
      closes: true,
    );
  }

  // ------------------------------------------------------------------
  // Rich interpretation: live-frame repaint and modal coordination.
  // ------------------------------------------------------------------

  void _presentRich(MultilineProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    // Action announcements are committed transcript lines: the selected
    // action name is written without repainting the frame.
    if (projection.announceAction) {
      runtime.write(() {
        runtime.output.writeln(
          const ['Edit', 'Finish', 'Insert tab'][projection.action],
        );
      });
      return;
    }
    runtime.write(() {
      for (final event in projection.events) {
        _writeRichEvent(event);
      }
    });
    final modalHelp = runtime.presentModalHelp(
      helpActive: projection.helpActive,
      writeHelp: () {
        runtime.write(() {
          _stageSpine.write(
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
    if (!projection.presentsView) return;
    runtime.repaintPrompt();
  }

  void _writeRichEvent(MultilinePresentationEvent event) {
    final out = runtime.output;
    switch (event) {
      case MultilineValidationEvent():
        _stageSpine.write(
          out,
          event.message,
          foreground: colors.error,
          closes: true,
          event: StageEvent.warning,
        );
      case MultilineInsertionRejectionEvent():
        _stageSpine.write(
          out,
          event.message,
          foreground: colors.error,
          closes: true,
          event: StageEvent.warning,
        );
      case MultilinePasteRejectionEvent():
        out.writeln(event.message);
      default:
        // Workflow command events belong to linear interaction; rich editing
        // never produces them.
        break;
    }
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null) return;
    final out = runtime.output;
    final activeProfile = profile;
    final chars = projection.draft.characters.toList();
    final pos = projection.caret.clamp(0, chars.length);
    var start = pos;
    while (start > 0 && chars[start - 1] != '\n') {
      start--;
    }
    var end = pos;
    while (end < chars.length && chars[end] != '\n') {
      end++;
    }
    final line = chars.take(start).where((c) => c == '\n').length + 1;
    String visible(Iterable<String> part) =>
        part.join().replaceAll(r'\', r'\\').replaceAll('\t', r'\t');
    final width = activeProfile == null ? null : _textInputWidth(activeProfile);
    final ascii = _structureAscii(activeProfile);
    final livePrefix = structureLivePrefix(structure, ascii: ascii);
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    var shownStart = start;
    var shownEnd = end;
    if (width != null) {
      // The row prefix and both truthful overflow markers consume cells; the
      // remaining budget centres on the logical caret in the current line,
      // measured in display cells rather than code units.
      int cells(String cluster) => TextDisplayMap(cluster).cellWidth;
      final prefixCells = liveCells + 'Line $line: '.length;
      final budget = (width - prefixCells - 2).clamp(
        0,
        _textInputTotalWidthCap,
      );
      var used = 0;
      for (var index = start; index < pos; index++) {
        used += cells(chars[index]);
      }
      while (shownStart < pos && used > budget) {
        used -= cells(chars[shownStart++]);
      }
      shownEnd = pos;
      while (shownEnd < end && used + cells(chars[shownEnd]) <= budget) {
        used += cells(chars[shownEnd++]);
      }
    }
    out.write(
      '\r\x1b[2K${livePrefix}Line $line: ${shownStart > start ? '<' : ''}${visible(chars.getRange(shownStart, pos))}\x1b[s${visible(chars.getRange(pos, shownEnd))}${shownEnd < end ? '>' : ''}\x1b[u',
    );
    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final richGuidance = _bottomInLiveRegion
        ? _openingParts(linear: false).guidance
        : '';
    final guidanceRows = [
      for (final row in _wrapText(richGuidance, hintWidth, prose: true))
        if (row.isNotEmpty) row,
    ];
    out.write('\x1b[s');
    for (var index = 0; index < guidanceRows.length; index++) {
      final row = guidanceRows[index];
      final hintPrefix = usesStructurePrefix(structure)
          ? (index == guidanceRows.length - 1
                ? glyphsFor(structure, ascii: ascii).end
                : livePrefix)
          : usesStructureEnclosure(structure)
          ? '  '
          : headingHint != null
          ? (index == 0 ? headingHint.first : headingHint.continuation)
          : livePrefix;
      out.write('\n\r\x1b[2K');
      out.write(
        _colorText(
          '$hintPrefix$row',
          colors.muted,
          colors.background,
          activeProfile,
        ),
      );
    }
    out.write('\x1b[J\x1b[u');
    _richLiveRowsDrawn = guidanceRows.isNotEmpty;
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

/// Runs the projection-based Multiline behavior through the owned session.
Future<PromptResult<String>> promptProjectionMultilineWithSession(
  TerminalSession session, {
  required String label,
  String initialValue = '',
  bool required = false,
  String? Function(String)? validate,
  int? maxLength,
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
  final adapter = ProjectionMultilineSessionAdapter(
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
    maxLength: maxLength,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await ProjectionMultiline(
      label,
      initialValue: initialValue,
      required: required,
      validate: validate,
      maxLength: maxLength,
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
    return result;
  } finally {
    adapter.finish();
  }
});
