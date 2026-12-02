part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for TimeInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering and decoded
/// terminal input, while the behavior library across the seam cannot. It
/// interprets time-input projections through the same structural rendering
/// machinery the legacy path uses, so byte-for-byte comparison against the
/// compatibility implementation remains meaningful.
final class ProjectionTimeInputSessionAdapter implements PromptSurface {
  ProjectionTimeInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required this.colors,
    required this.structure,
    required this.interaction,
    required this.behavior,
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
  final ProjectionTimeInput behavior;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  TimeInputProjection? _projection;
  bool _richRepaintActive = false;
  _StructureSpine? _richStageSpine;

  _StructureSpine _spine({bool rich = false}) {
    if (rich) {
      return _richStageSpine ??= _newSpine(rich: true);
    }
    return _newSpine();
  }

  _StructureSpine _newSpine({bool rich = false}) => _structureSpine(
    profile,
    structure: structure,
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    rich: rich,
    session: runtime.session,
  );

  void open() {
    runtime.write(() {
      final spine = _spine();
      spine.opening(
        runtime.output,
        title: '${behavior.label}.',
        body:
            'Format: ${behavior.formatDescription}. Active format cue: ${behavior.seconds ? 'seconds included' : 'minutes only'}; ${behavior.twelveHour ? 'AM/PM period required' : '24-hour clock'}.',
        foreground: colors.foreground,
        bodyForeground: colors.foreground,
        event: StageEvent.state,
      );
      spine.hint(
        runtime.output,
        interaction == PromptSurfaceInteraction.rich
            ? 'Edit one field at a time. F1 opens help; Escape cancels; Ctrl+C interrupts.'
            : 'Enter a time of day, not a date or timezone. /help describes the format; /cancel cancels.',
        foreground: colors.foreground,
      );
    });
    transcript?._event(
      TextInputPresentationEventKind.opened,
      text: behavior.label,
    );
  }

  @override
  Future<PromptInputEvent> nextEvent() async {
    try {
      final key = await runtime.keys.next();
      if (key == null) {
        return const PromptInputEndedEvent();
      }
      final event = decodePromptInputKey(
        key,
        const PromptInputDecoding(gestureChords: true),
      );
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        runtime.write(() => runtime.output.writeln());
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! TimeInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'TimeInput behavior submitted an unknown projection.',
      );
    }
    _projection = projection;
    final review = projection.review?.value;
    if (interaction == PromptSurfaceInteraction.rich) {
      _presentRich(projection);
    } else {
      _presentLinear(projection);
    }
    if (review != null) {
      // The accepted-review message is terminal staging: nothing repaints
      // after it.
      _richRepaintActive = false;
    }
  }

  /// Writes one workflow stage message exactly as the legacy component does:
  /// the stage spine body line with the component foreground.
  void _writeStageMessage(String text, {bool rich = false}) {
    _spine(
      rich: rich,
    ).write(runtime.output, text, foreground: colors.foreground, closes: true);
  }

  /// Writes one editing-time refusal as a compact warning event, matching
  /// the legacy editor notice byte for byte.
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

  void _presentLinear(TimeInputProjection projection) {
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
      final review = projection.review?.value;
      if (review != null) {
        _writeStageMessage(review);
        return;
      }
      final validation = projection.validation?.value;
      if (validation != null) {
        _writeStageMessage(validation);
      }
      final notice = projection.preStageNotice?.value;
      if (notice != null) {
        _writeNotice(notice);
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

  /// Writes the rich stage presentation: reset, opening with the current
  /// draft, and the focus hint.
  void _writeStagePresentation(TimeInputProjection projection) {
    final spine = _spine(rich: true);
    spine.reset(runtime.output);
    spine.opening(
      runtime.output,
      title: projection.label.value,
      body:
          'Format: ${projection.formatDescription}. Draft: ${projection.draftText.trim().isEmpty ? 'not set' : projection.draftText}.',
      foreground: colors.foreground,
      bodyForeground: colors.foreground,
    );
    spine.hint(
      runtime.output,
      'Focus: ${projection.focusLabel}. Tab moves; Up/Down or + and - adjust a segment without wrapping; Enter edits a field or activates an action; F1 opens help; Escape cancels; Ctrl+C interrupts.',
      foreground: colors.foreground,
      suppressInScreenReader: false,
    );
  }

  void _presentRich(TimeInputProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    _richRepaintActive = true;
    runtime.write(() {
      // Accepted review is terminal staging: unlike a validation failure it
      // is not followed by another stage repaint.
      if (projection.review == null) {
        switch (projection.cycle) {
          case TimeInputCycle.stageTransition:
            runtime.output.writeln();
            final pre = projection.preStageNotice?.value;
            if (pre != null) _writeStageMessage(pre, rich: true);
            _writeStagePresentation(projection);
            final post = projection.postStageNotice?.value;
            if (post != null) _writeStageMessage(post, rich: true);
          case TimeInputCycle.stageContinuation:
            final pre = projection.preStageNotice?.value;
            if (pre != null) _writeStageMessage(pre, rich: true);
            _writeStagePresentation(projection);
            final post = projection.postStageNotice?.value;
            if (post != null) _writeStageMessage(post, rich: true);
          case TimeInputCycle.inEditNotice:
            final pre = projection.preStageNotice?.value;
            if (pre != null) _writeStageMessage(pre, rich: true);
          case TimeInputCycle.editRefusal:
            runtime.output.writeln();
            final notice = projection.validation?.value;
            if (notice != null) _writeNotice(notice);
          case TimeInputCycle.fieldEdit:
            break;
        }
      }
      final review = projection.review?.value;
      if (review != null) {
        _writeStageMessage(review, rich: true);
      }
    });
    if (projection.review != null) return;

    final modalHelp = runtime.presentModalHelp(
      helpActive: projection.helpActive,
      writeHelp: () {
        runtime.write(() {
          if (!runtime.alternateScreenTransient) {
            runtime.output.write('\r\x1b[2K\n');
          }
          _StructureSpine(
            structure: structure,
            ascii: _structureAscii(profile),
            width: profile == null ? null : _textInputWidth(profile!),
            background: colors.background,
            border: colors.border,
            outputProfile: profile,
          ).write(
            runtime.output,
            projection.help?.map((line) => line.value).join('\n') ?? '',
            foreground: colors.muted,
            closes: true,
            prose: true,
          );
        });
      },
      repaintPrompt: _repaintRich,
    );
    if (modalHelp ==
        ProjectionModalHelpPresentation.dismissalConsumedProjection) {
      // The dismissal line is already stable transcript above the repainted
      // editable row. A later stage repaint must not rewind and re-emit it.
      runtime.session?._takePromptTranscriptRows();
    }
    if (modalHelp != ProjectionModalHelpPresentation.notModal) return;
    runtime.repaintPrompt();
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null) return;
    if (!_richRepaintActive) return;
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
          beforeCaret: DisplayText.from(
            displayMap.displayBetween(start, caret),
          ),
          afterCaret: DisplayText.from(displayMap.displayBetween(caret, end)),
        ),
      ),
    );
    final editable = _slot(composition, PresentationSlot.body);
    output.write(
      '\r\x1b[2K$livePrefix${start > 0 ? '<' : ''}${_colorText(_renderEditableText(editable, beforeCaret: true), colors.foreground, colors.background, profile)}\x1b[s${_colorText(_renderEditableText(editable, beforeCaret: false), colors.foreground, colors.background, profile)}${end < chars.length ? '>' : ''}\x1b[u',
    );
  }

  void finish() {
    runtime.finishRendering();
  }
}

/// Runs the projection-based TimeInput behavior through the owned session.
Future<PromptResult<({int hour, int minute, int? second})>>
promptProjectionTimeInputWithSession(
  TerminalSession session, {
  required String label,
  bool twelveHour = false,
  bool seconds = false,
  String? initialValue,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<({int hour, int minute, int? second})>((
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
    return Unavailable<({int hour, int minute, int? second})>(
      resolution.unavailableReason!,
    );
  }
  final behavior = ProjectionTimeInput(
    label,
    twelveHour: twelveHour,
    seconds: seconds,
    initialValue: initialValue,
  );
  final adapter = ProjectionTimeInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: scripted.resizeObserver,
    colors: colors,
    structure: structure,
    interaction: interaction,
    behavior: behavior,
    transcript: scripted.transcript,
  );
  adapter.open();
  adapter.runtime.startRendering();
  try {
    final result = await behavior.prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<({int hour, int minute, int? second})>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<({int hour, int minute, int? second})>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<({int hour, int minute, int? second})>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
    return result;
  } finally {
    adapter.finish();
  }
});
