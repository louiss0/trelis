part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for
/// DurationInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. It
/// interprets duration projections through the same structural rendering
/// machinery the legacy path uses, so byte-for-byte comparison against the
/// compatibility implementation remains meaningful.
final class ProjectionDurationInputSessionAdapter implements PromptSurface {
  ProjectionDurationInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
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

  /// The shared runtime seam: session-coordinated writing, modal help,
  /// resize repaint and writer-failure propagation.
  final ProjectionSessionRuntime runtime;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;

  /// The full presented label including the duration format cue.
  final String label;
  final InstructionDisplay instructions;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  DurationInputProjection? _projection;
  bool _enterLineEndingPending = false;
  bool _richLiveRowsDrawn = false;

  void open() {
    void writeOpening() {
      _renderTextInputOpening(
        runtime.output,
        label,
        required: true,
        maxLength: 1024,
        linear: interaction != PromptSurfaceInteraction.rich,
        instructions: instructions,
        outputProfile: profile,
        colors: colors,
        structure: structure,
        session: runtime.session,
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
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        if (interaction == PromptSurfaceInteraction.rich) {
          runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
          _richLiveRowsDrawn = false;
        }
        runtime.write(() => runtime.output.writeln());
        _enterLineEndingPending = true;
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! DurationInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'DurationInput behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    transcript?._view(
      TextInputCurrentView(
        text:
            projection.editable.beforeCaret.value +
            projection.editable.afterCaret.value,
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
    if (submission != null && projection.validation == null) return;
    if (interaction == PromptSurfaceInteraction.rich) {
      _presentRich(projection);
    } else {
      _presentLinear(projection);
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

  /// Writes one editing-time refusal as a compact warning event of the
  /// current stage, matching the legacy editor notice byte for byte.
  void _writeNotice(String text) {
    _StructureSpine(
      structure: structure,
      ascii: _structureAscii(profile),
      width: profile == null ? null : _textInputWidth(profile!),
      background: colors.background,
      border: colors.border,
      outputProfile: profile,
    ).write(
      runtime.output,
      text,
      foreground: colors.muted,
      closes: true,
      compact: true,
      event: StageEvent.warning,
      prose: true,
    );
  }

  /// Writes the committed interpretation of the current draft.
  ///
  /// The legacy component builds this spine without an output profile and
  /// without width, and keeps that construction independent of the editing
  /// profile; the interpretation facts themselves come from the projection.
  void _writeInterpretation(DurationInputProjection projection) {
    _structureSpine(
      null,
      structure: structure,
      width: null,
      background: colors.background,
      border: colors.border,
    ).hint(
      runtime.output,
      projection.interpretation,
      foreground: projection.interpretationUnavailable
          ? colors.warning
          : colors.muted,
      suppressInScreenReader: false,
    );
  }

  void _presentLinear(DurationInputProjection projection) {
    runtime.write(() {
      final modalHelp = runtime.presentModalHelp(
        helpActive: projection.helpActive,
        writeHelp: () {
          _spine().write(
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
      final transcriptHelp = projection.help;
      if (transcriptHelp != null) {
        _spine().write(
          runtime.output,
          transcriptHelp.map((line) => line.value).join('\n'),
          foreground: colors.muted,
          closes: true,
          prose: true,
        );
        return;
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
      final notice = projection.notice?.value;
      if (notice != null) {
        _writeNotice(notice);
      }
      if (projection.interpretationInTranscript) {
        _writeInterpretation(projection);
      }
      final text =
          projection.editable.beforeCaret.value +
          projection.editable.afterCaret.value;
      final spine = _spine();
      spine.write(
        runtime.output,
        'Current text: $text',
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
    });
  }

  void _presentRich(DurationInputProjection projection) {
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

    final notice = projection.notice?.value;
    if (notice != null) {
      runtime.write(() {
        if (_richLiveRowsDrawn) {
          runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u');
          _richLiveRowsDrawn = false;
        }
        runtime.output.writeln();
        _writeNotice(notice);
      });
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
      repaintPrompt: _repaintRich,
    );
    if (modalHelp != ProjectionModalHelpPresentation.notModal) return;
    runtime.repaintPrompt();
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
    final liveCells = TextDisplayMap(livePrefix).cellWidth;
    final text =
        projection.editable.beforeCaret.value +
        projection.editable.afterCaret.value;
    final chars = text.characters.toList();
    final caret = projection.caret.clamp(0, chars.length);
    final displayMap = TextDisplayMap(text);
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
          beforeCaret: DisplayText.from(displayMap.displayBetween(start, caret)),
          afterCaret: DisplayText.from(displayMap.displayBetween(caret, end)),
        ),
      ),
    );
    final editable = _slot(composition, PresentationSlot.body);
    final previewRows = projection.interpretation.split('\n');
    final headingHint = _headingLiveHint(
      structure,
      ascii: ascii,
      width: width,
    );
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final guidance = _textInputGuidance(
      linear: false,
      instructions: instructions,
    );
    final hintRows = <String>[
      for (final row in _wrapText(guidance, hintWidth, prose: true))
        if (row.isNotEmpty) row,
    ];
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}${_colorText(_renderEditableText(editable, beforeCaret: true), colors.foreground, colors.background, profile)}\x1b[s${_colorText(_renderEditableText(editable, beforeCaret: false), colors.foreground, colors.background, profile)}${end < chars.length ? '>' : ''}\x1b[u',
    );
    output.write('\x1b[s');
    for (final row in previewRows) {
      output.write('\n\r\x1b[2K');
      output.write(
        _colorText(
          '$livePrefix$row',
          colors.foreground,
          colors.background,
          profile,
        ),
      );
    }
    for (var index = 0; index < hintRows.length; index++) {
      final row = hintRows[index];
      final hintPrefix = usesStructurePrefix(structure)
          ? (index == hintRows.length - 1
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
          colors.muted,
          colors.background,
          profile,
        ),
      );
    }
    output.write('\x1b[J\x1b[u');
    _richLiveRowsDrawn = previewRows.isNotEmpty || hintRows.isNotEmpty;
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

/// Runs the projection-based DurationInput behavior through the owned session.
Future<PromptResult<DurationValue>> promptProjectionDurationInputWithSession(
  TerminalSession session, {
  required String label,
  required DurationInputMode durationMode,
  bool signed = false,
  bool allowZero = true,
  int? minimumMicroseconds,
  String? initialValue,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<DurationValue>((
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
    return Unavailable<DurationValue>(resolution.unavailableReason!);
  }
  final behavior = ProjectionDurationInput(
    label,
    durationMode: durationMode,
    signed: signed,
    allowZero: allowZero,
    minimumMicroseconds: minimumMicroseconds,
    initialValue: initialValue,
    supplementaryHelp: supplementaryHelp,
  );
  final adapter = ProjectionDurationInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: behavior.presentedLabel,
    instructions: instructions,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await behavior.prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<DurationValue>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<DurationValue>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<DurationValue>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
    return result;
  } finally {
    adapter.finish();
  }
});
