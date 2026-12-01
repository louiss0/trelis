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
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.required,
    required this.maxLength,
    required this.instructions,
    this.transcript,
  }) : runtime = ProjectionSessionRuntime(
         output: output,
         keys: keys,
         session: session,
         profile: profile,
         interaction: interaction,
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

  OutputProfile? get profile => runtime.profile;

  TextInputProjection? _projection;
  bool _helpWritten = false;
  bool _helpOpen = false;
  bool _repaintRegistered = false;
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
    if (projection is! TextInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'TextInput behavior submitted an unknown projection.',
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

  /// Repaints the rich projection against newly observed output geometry.
  void resizeTo(({int columns, int rows}) dimensions) {
    if (runtime.profile == null) return;
    runtime.resizeTo(dimensions);
    if (_helpOpen) return;
    runtime.write(_repaintRich);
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
      if (projection.helpActive) {
        if (!_helpWritten) {
          runtime.openModalHelp();
          _spine().write(
            runtime.output,
            projection.help?.map((line) => line.value).join('\n') ?? '',
            foreground: colors.muted,
            closes: true,
            prose: true,
          );
          _helpWritten = true;
        }
        return;
      }
      final dismissedHelp = _helpWritten;
      _helpWritten = false;
      if (dismissedHelp) {
        runtime.dismissModalHelp(repaintPrompt: () {});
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
    if (!_repaintRegistered) {
      _repaintRegistered = true;
      runtime.session?._setPromptRepaint(_repaintRich);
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

    final activeSession = runtime.session;
    if (projection.helpActive) {
      if (!_helpOpen && activeSession != null) {
        _helpOpen = true;
        runtime.openModalHelp();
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
      }
      return;
    }
    if (_helpOpen && activeSession != null) {
      _helpOpen = false;
      runtime.dismissModalHelp(repaintPrompt: _repaintRich);
      return;
    }
    runtime.write(_repaintRich);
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
          profile,
        ),
      );
    }
    output.write('\x1b[J\x1b[u');
    _richLiveRowsDrawn = rows.isNotEmpty;
  }

  void finish() {
    if (_richLiveRowsDrawn) {
      runtime.write(() => runtime.output.write('\x1b[s\n\r\x1b[J\x1b[u'));
      _richLiveRowsDrawn = false;
    }
    if (_helpOpen || _helpWritten) {
      runtime.abortModalHelp();
      _helpOpen = false;
      _helpWritten = false;
    }
    if (_repaintRegistered) {
      runtime.session?._setPromptRepaint(null);
      _repaintRegistered = false;
    }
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
    colors: colors,
    structure: structure,
    interaction: interaction,
    label: label,
    required: required,
    maxLength: maxLength,
    instructions: instructions,
    transcript: scripted.transcript,
  );
  adapter.open();
  final resizeObservation = interaction == PromptSurfaceInteraction.rich
      ? ProjectionResizeObservation.start(
          observer: scripted.resizeObserver,
          currentGeometry: () => adapter.profile?.geometry,
          applyResize: adapter.resizeTo,
          failInput: keys.fail,
        )
      : null;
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
    resizeObservation?.stop();
    adapter.finish();
  }
});
