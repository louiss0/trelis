part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for TextInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot.
final class ProjectionTextInputSessionAdapter implements PromptSurface {
  ProjectionTextInputSessionAdapter({
    required this.output,
    required this.keys,
    required this.session,
    required this.profile,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.label,
    required this.required,
    required this.maxLength,
    required this.instructions,
    this.transcript,
  });

  final StringSink output;
  final SharedTerminalReader keys;
  final TerminalSession? session;
  OutputProfile? profile;
  final ColorTheme colors;
  final PromptStructure structure;
  @override
  final PromptSurfaceInteraction interaction;
  final String label;
  final bool required;
  final int? maxLength;
  final InstructionDisplay instructions;
  final TextInputTranscript? transcript;

  TextInputProjection? _projection;
  bool _helpWritten = false;
  bool _helpOpen = false;
  bool _repaintRegistered = false;
  bool _enterLineEndingPending = false;
  bool _richLiveRowsDrawn = false;

  void open() {
    void writeOpening() {
      _renderTextInputOpening(
        output,
        label,
        required: required,
        maxLength: maxLength,
        linear: interaction != PromptSurfaceInteraction.rich,
        instructions: instructions,
        outputProfile: profile,
        colors: colors,
        structure: structure,
        session: session,
      );
    }

    final activeSession = session;
    if (activeSession == null) {
      writeOpening();
    } else {
      activeSession._writeShared(writeOpening);
    }
    transcript?._event(TextInputPresentationEventKind.opened, text: label);
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await keys.next();
      if (key == null || key == '\x1a') {
        return const PromptInputEndedEvent();
      }
      if (key == '\x03') {
        return const PromptKeyEvent(PromptSurfaceKey.interrupt);
      }
      if (key == '\r' || key == '\n') {
        if (interaction == PromptSurfaceInteraction.rich) {
          _write(() => output.write('\x1b[s\n\r\x1b[J\x1b[u'));
          _richLiveRowsDrawn = false;
        }
        _write(() => output.writeln());
        _enterLineEndingPending = true;
        return const PromptKeyEvent(PromptSurfaceKey.enter);
      }
      if (key == '\x1b') {
        return const PromptKeyEvent(PromptSurfaceKey.escape);
      }
      if (_isHelpGesture(key)) {
        return const PromptKeyEvent(PromptSurfaceKey.help);
      }
      if (key == '\x1b[D') {
        return const PromptKeyEvent(PromptSurfaceKey.arrowLeft);
      }
      if (key == '\x1b[C') {
        return const PromptKeyEvent(PromptSurfaceKey.arrowRight);
      }
      if (key == '\x1b[H' || key == '\x01') {
        return const PromptKeyEvent(PromptSurfaceKey.home);
      }
      if (key == '\x1b[F' || key == '\x05') {
        return const PromptKeyEvent(PromptSurfaceKey.end);
      }
      if (key == '\x7f' || key == '\x08') {
        return const PromptKeyEvent(PromptSurfaceKey.backspace);
      }
      if (key == '\x1b[3~') {
        return const PromptKeyEvent(PromptSurfaceKey.delete);
      }
      if (key == '\x1b[999~') {
        return const PromptRejectedInputEvent(
          'Paste rejected: exceeds 4096 UTF-16 code units.',
        );
      }
      if (key.startsWith('\x1b[200~')) {
        return PromptTextEvent(key.substring(6, key.length - 6), paste: true);
      }
      if (!key.startsWith('\x1b') && key.codeUnitAt(0) >= 32) {
        return PromptTextEvent(key);
      }
      return const PromptIgnoredInputEvent();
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

  void _write(void Function() action) {
    final activeSession = session;
    if (activeSession == null) {
      action();
    } else {
      activeSession._writeShared(action);
    }
  }

  /// Repaints the rich projection against newly observed output geometry.
  void resizeTo(({int columns, int rows}) dimensions) {
    final current = profile;
    if (current == null) return;
    profile = OutputProfile(
      cursor: current.cursor,
      alternateScreen: current.alternateScreen,
      styles: current.styles,
      colorDepth: current.colorDepth,
      glyphs: current.glyphs,
      geometry: OutputGeometry.fixed(
        columns: dimensions.columns,
        rows: dimensions.rows,
      ),
      ambiguousWidth: current.ambiguousWidth,
    );
    if (_helpOpen) return;
    _write(_repaintRich);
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
    session: session,
  );

  void _presentLinear(TextInputProjection projection) {
    _write(() {
      if (projection.helpActive) {
        if (!_helpWritten) {
          final transient =
              profile?.alternateScreen == CapabilitySupport.supported;
          session?._openModalHelp(useAlternateScreen: transient);
          if (session == null && transient) {
            output.write('\x1b[?1049h\x1b[H');
          }
          _spine().write(
            output,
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
        final transient =
            profile?.alternateScreen == CapabilitySupport.supported;
        final activeSession = session;
        if (activeSession != null) {
          activeSession._dismissModalHelp(
            showTranscriptDismissal: !transient,
            repaintPrompt: () {},
          );
        } else if (transient) {
          output.write('\x1b[?1049l');
        } else {
          output.writeln('Help dismissed.');
        }
      }
      final transcriptHelp = projection.help;
      if (transcriptHelp != null) {
        _spine().write(
          output,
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
          output,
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
        output,
        'Current text: $text',
        foreground: colors.muted,
        compact: true,
        event: StageEvent.state,
      );
      spine.write(
        output,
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
      session?._setPromptRepaint(_repaintRich);
    }
    final validation = projection.validation?.value;
    if (validation != null) {
      final endEditableRow = !_enterLineEndingPending;
      _write(() {
        if (endEditableRow) {
          output.write('\x1b[s\n\r\x1b[J\x1b[u');
          output.writeln();
          _richLiveRowsDrawn = false;
        }
        _renderTextInputValidation(
          output,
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

    final activeSession = session;
    if (projection.helpActive) {
      if (!_helpOpen && activeSession != null) {
        _helpOpen = true;
        final transient =
            profile?.alternateScreen == CapabilitySupport.supported;
        activeSession._openModalHelp(useAlternateScreen: transient);
        _write(() {
          if (!transient) {
            output.write('\x1b[s\n\r\x1b[J\x1b[u');
            output.write('\r\x1b[2K\n');
          }
          _spine().write(
            output,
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
      final transient = profile?.alternateScreen == CapabilitySupport.supported;
      activeSession._dismissModalHelp(
        showTranscriptDismissal: !transient,
        repaintPrompt: _repaintRich,
      );
      return;
    }
    _write(_repaintRich);
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null) return;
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
      _write(() => output.write('\x1b[s\n\r\x1b[J\x1b[u'));
      _richLiveRowsDrawn = false;
    }
    if (_helpOpen || _helpWritten) {
      final activeSession = session;
      if (activeSession != null) {
        activeSession._abortModalHelp();
      } else if (profile?.alternateScreen == CapabilitySupport.supported) {
        output.write('\x1b[?1049l');
      }
      _helpOpen = false;
      _helpWritten = false;
    }
    if (_repaintRegistered) {
      session?._setPromptRepaint(null);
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
  var effectiveMode = mode;
  if (effectiveMode == PromptMode.rich &&
      !effectiveProfile.supportsRichInteraction) {
    return Unavailable<String>(
      'Rich interaction unavailable; declare cursor support and positive geometry, or use linear or automatic mode.',
    );
  }
  if (effectiveMode == PromptMode.automatic) {
    effectiveMode = effectiveProfile.supportsRichInteraction
        ? PromptMode.rich
        : PromptMode.linear;
  }
  final interaction = session?._screenReader == true
      ? PromptSurfaceInteraction.screenReader
      : effectiveMode == PromptMode.rich
      ? PromptSurfaceInteraction.rich
      : PromptSurfaceInteraction.linear;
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
  StreamSubscription<void>? resizeSubscription;
  Timer? resizeFallback;
  void stopResizeObservation() {
    resizeFallback?.cancel();
    resizeFallback = null;
    final subscription = resizeSubscription;
    resizeSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  final resizeObserver = scripted.resizeObserver;
  if (interaction == PromptSurfaceInteraction.rich && resizeObserver != null) {
    void observeResize() {
      final ({int columns, int rows})? dimensions;
      try {
        dimensions = resizeObserver.readDimensions();
      } catch (_) {
        return;
      }
      if (dimensions == null ||
          dimensions.columns <= 0 ||
          dimensions.rows <= 0) {
        return;
      }
      final old = adapter.profile?.geometry;
      if (old != null &&
          !old.isAutomatic &&
          old.columns == dimensions.columns &&
          old.rows == dimensions.rows) {
        return;
      }
      try {
        adapter.resizeTo(dimensions);
      } catch (error, stackTrace) {
        stopResizeObservation();
        keys.fail(error, stackTrace);
      }
    }

    resizeSubscription = resizeObserver.notifications.listen(
      (_) => observeResize(),
      onError: (_, _) {},
    );
    final milliseconds = resizeObserver.fallbackInterval.inMilliseconds.clamp(
      100,
      30000,
    );
    resizeFallback = Timer.periodic(Duration(milliseconds: milliseconds), (_) {
      observeResize();
    });
  }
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
    stopResizeObservation();
    adapter.finish();
  }
});
