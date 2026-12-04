part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for TextInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot.
/// Session-coordinated writing, modal help, resize repaint, interaction
/// interpretation and writer-failure propagation go through the shared
/// [ProjectionSessionRuntime] rather than adapter-private copies.
final class ProjectionTextInputSessionAdapter implements PromptSurface {
  ProjectionTextInputSessionAdapter({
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
    required this.instructions,
    this.transcript,
    this.deferredEntryEnd = false,
    this.decoding = PromptInputDecoding.singleLine,
    this.showRichGuidance = true,
    this.linearLiveEditing = false,
    this.replacesComponentRepaint = false,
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
  final InstructionDisplay instructions;
  final TextInputTranscript? transcript;

  /// Whether Enter's editable-row ending is presented by behavior projections
  /// instead of written as an input-decoding side effect. Composed editors
  /// need this because interception can consume Enter before it is editor
  /// input; ordinary one-shot text entry keeps the historic default.
  final bool deferredEntryEnd;

  /// The family-specific input decoding profile.
  final PromptInputDecoding decoding;

  /// Whether the rich editable region includes the standard instruction
  /// guidance rows. Composed legacy editors supplied no bottom hint, so their
  /// adapters disable this while ordinary TextInput keeps it enabled.
  final bool showRichGuidance;

  /// Whether a linear nested editor uses the legacy non-sequential live-row
  /// editing form because the selected output is rich-capable.
  ///
  /// Interaction remains linear for behavior and modal ownership; only the
  /// editable row presentation uses the in-place repaint form.
  final bool linearLiveEditing;

  /// Whether this composed editor intentionally replaces an already registered
  /// component repaint frame while it owns nested editing.
  final bool replacesComponentRepaint;

  OutputProfile? get profile => runtime.profile;

  TextInputProjection? _projection;
  bool _enterLineEndingPending = false;
  bool _richLiveRowsDrawn = false;

  void open() {
    void writeOpening() {
      _renderTextInputOpening(
        runtime.output,
        label,
        required: required,
        maxLength: maxLength,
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
      final event = decodePromptInputKey(key, decoding);
      if (!deferredEntryEnd &&
          event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.enter) {
        if (interaction == PromptSurfaceInteraction.rich &&
            _richLiveRowsDrawn) {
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
    if (projection is! TextInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'TextInput behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    if (deferredEntryEnd && !projection.entryEnd) {
      // A non-entry projection belongs to a later editing event or a new
      // composed editing invocation, so any previous accepted-entry boundary
      // is no longer pending.
      _enterLineEndingPending = false;
    }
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
    if (deferredEntryEnd && projection.entryEnd) {
      if (linearLiveEditing && interaction != PromptSurfaceInteraction.rich) {
        final text =
            projection.editable.beforeCaret.value +
            projection.editable.afterCaret.value;
        final livePrefix = structureLivePrefix(
          structure,
          ascii: _structureAscii(profile),
        );
        runtime.write(
          () => runtime.output.write(
            '\r\x1b[2K$livePrefix${DisplayText.from(text).value}',
          ),
        );
      }
      if ((interaction == PromptSurfaceInteraction.rich || linearLiveEditing) &&
          _richLiveRowsDrawn) {
        runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
        _richLiveRowsDrawn = false;
      }
      runtime.write(() => runtime.output.writeln());
      _enterLineEndingPending = true;
    }
    if (submission != null && projection.validation == null) {
      if (deferredEntryEnd && projection.entryEnd) {
        runtime.unregisterPromptRepaint();
      }
      return;
    }
    // A command or cancellation end has no validation/help presentation and
    // does not reopen an editable view: the invocation is already finished.
    if (projection.entryEnd &&
        submission == null &&
        projection.validation == null &&
        projection.help == null) {
      if (deferredEntryEnd) runtime.unregisterPromptRepaint();
      return;
    }
    final transcriptHelp =
        interaction != PromptSurfaceInteraction.rich &&
        projection.help != null &&
        !projection.helpActive;
    if ((interaction == PromptSurfaceInteraction.rich || linearLiveEditing) &&
        !transcriptHelp) {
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

  void _presentLinear(TextInputProjection projection) {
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
      // A loop-bottom projection presents its live preview after any
      // validation error and before the editable view report, exactly as the
      // pre-migration editor fired its change callback between them. The
      // preview spine mirrors the legacy construction: no session, so
      // screen-reader suppression never applies to preview rows.
      final preview = projection.preview;
      if (preview != null && projection.previewFresh) {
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
        if (preview.unavailable) {
          previewSpine.hint(
            runtime.output,
            preview.rows.first.value,
            foreground: colors.warning,
            suppressInScreenReader: false,
          );
        } else {
          for (var row = 0; row < preview.rows.length; row++) {
            previewSpine.write(
              runtime.output,
              preview.rows[row].value,
              foreground: colors.foreground,
              compact: true,
              closes: row == preview.rows.length - 1,
            );
          }
        }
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

  void _presentRich(TextInputProjection projection) {
    // Registration is replacement, not first-writer-wins: composed masked and
    // tag editors temporarily take over a component-owned repaint frame, and
    // repeated projections of the standalone editor install the same semantic
    // paint operation. The runtime owns the idempotent session coordination.
    if (replacesComponentRepaint || !runtime.promptRepaintRegistered) {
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
    final before = _colorText(
      displayMap.displayBetween(start, caret),
      colors.foreground,
      colors.background,
      profile,
    );
    final after = _colorText(
      displayMap.displayBetween(caret, end),
      colors.foreground,
      colors.background,
      profile,
    );
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}$before\x1b[s$after${end < chars.length ? '>' : ''}\x1b[u',
    );
    final headingHint = _headingLiveHint(structure, ascii: ascii, width: width);
    final hintWidth = width == null
        ? null
        : ((headingHint?.width ?? width) - (headingHint?.cells ?? liveCells))
              .clamp(1, headingHint?.width ?? width);
    final guidance = showRichGuidance
        ? _textInputGuidance(linear: false, instructions: instructions)
        : null;
    final rows = <String>[
      if (guidance != null)
        for (final row in _wrapText(guidance, hintWidth, prose: true))
          if (row.isNotEmpty) row,
    ];
    // Live preview rows belong to the same rewritten region, before
    // the guidance rows, drawn with the live prefix and the foreground
    // colour exactly as the pre-migration editor drew them.
    final previewRows = projection.preview?.rows ?? const <DisplayText>[];
    if (rows.isEmpty && previewRows.isEmpty && !_richLiveRowsDrawn) {
      return;
    }
    output.write('\x1b[s');
    for (final previewRow in previewRows) {
      output.write('\n\r\x1b[2K');
      output.write(
        _colorText(
          '$livePrefix${previewRow.value}',
          colors.foreground,
          colors.background,
          profile,
        ),
      );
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
    _richLiveRowsDrawn = rows.isNotEmpty || previewRows.isNotEmpty;
  }

  /// Marks the start of another composed editing invocation after a prior
  /// submission or command ended its editable row.
  void beginEntry() {
    _enterLineEndingPending = false;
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

/// Runs the projection-based TextInput behavior through the owned session.
Future<PromptResult<String>> promptProjectionTextInputWithSession(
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
  final adapter = ProjectionTextInputSessionAdapter(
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
    instructions: instructions,
    transcript: scripted.transcript,
    linearLiveEditing:
        interaction == PromptSurfaceInteraction.linear &&
        effectiveProfile.supportsRichInteraction,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await ProjectionTextInput(
      label,
      initialValue: initialValue,
      required: required,
      validate: validate,
      maxLength: maxLength,
      supplementaryHelp: supplementaryHelp,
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
