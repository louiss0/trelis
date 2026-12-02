part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for DateInput.
///
/// This adapter is deliberately inside the legacy terminal library during the
/// expand phase: it may coordinate sessions, structural rendering, locale
/// discovery and decoded terminal input, while the behavior library across the
/// seam cannot. It interprets date projections through the same structural
/// rendering machinery the legacy path uses, so byte-for-byte comparison
/// against the compatibility implementation remains meaningful.
final class ProjectionDateInputSessionAdapter implements PromptSurface {
  ProjectionDateInputSessionAdapter({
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
  final ProjectionDateInput behavior;
  final TextInputTranscript? transcript;

  OutputProfile? get profile => runtime.profile;

  DateInputProjection? _projection;
  bool _richRepaintActive = false;
  _StructureSpine? _richStageSpine;
  _StructureSpine? _linearStageSpine;

  _StructureSpine _spine({bool rich = false}) {
    if (rich) return _richStageSpine ??= _newSpine(rich: true);
    // Outer date stage messages share one structural spine across the whole
    // legacy invocation. In particular, a review opening leaves a rail open
    // and its following hint is the row that closes it.
    return _linearStageSpine ??= _newSpine();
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
            'Active format: ${behavior.formatDescription}; ${behavior.calendar.name} calendar.',
        foreground: colors.foreground,
        bodyForeground: colors.foreground,
        event: StageEvent.state,
      );
      spine.write(
        runtime.output,
        'ASCII and ${behavior.digits.name} digits (one repertoire per field); four-digit year, one or two digit month and day. Slash separators.',
        foreground: colors.foreground,
      );
      final sampleYear = behavior.calendar == DateCalendar.buddhist
          ? '2567'
          : '2024';
      final example = switch (behavior.order) {
        DateFieldOrder.dayMonthYear => '29/2/$sampleYear',
        DateFieldOrder.monthDayYear => '2/29/$sampleYear',
        DateFieldOrder.yearMonthDay => '$sampleYear/2/29',
      };
      spine.write(
        runtime.output,
        'Year is ${behavior.calendar == DateCalendar.buddhist ? 'Buddhist era 2484-9999' : 'CE 0001-9999'}; Gregorian-derived months, no leap-month context. Example: $example. Arithmetic profile; date only, no timezone.',
        foreground: colors.foreground,
      );
      spine.hint(
        runtime.output,
        interaction == PromptSurfaceInteraction.rich
            ? 'Enter one field at a time. F1 opens help; Escape cancels; Ctrl+C interrupts.'
            : 'Enter a date, then review. /help describes the format; /cancel cancels.',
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
      if (key == null) return const PromptInputEndedEvent();
      final event = decodePromptInputKey(
        key,
        const PromptInputDecoding(gestureChords: true),
      );
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        runtime.write(() {
          final current = _projection;
          final linearEcho =
              current != null &&
              (interaction == PromptSurfaceInteraction.rich
                  ? current.stage == DateInputStage.review
                  : profile?.supportsRichInteraction == true);
          final echoText = current == null
              ? ''
              : current.editable.beforeCaret.value +
                    current.editable.afterCaret.value;
          if (linearEcho && echoText.isNotEmpty) {
            final livePrefix = structureLivePrefix(
              structure,
              ascii: _structureAscii(profile),
            );
            final text =
                current.editable.beforeCaret.value +
                current.editable.afterCaret.value;
            runtime.output.write('\r\x1b[2K$livePrefix$text');
          }
          runtime.output.writeln();
        });
      }
      return event;
    } catch (error, stackTrace) {
      return PromptInputFailureEvent(error, stackTrace);
    }
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is! DateInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'DateInput behavior submitted an unknown projection.',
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
    if (projection.help != null) {
      transcript?._event(TextInputPresentationEventKind.help);
    }
    // Final review acceptance carries submission evidence but produces no
    // further presentation: Enter already committed the review editor row.
    if (projection.stage == DateInputStage.review &&
        submission != null &&
        projection.validation == null &&
        projection.review == null &&
        projection.help == null &&
        projection.postStageNotice == null) {
      return;
    }
    if (interaction == PromptSurfaceInteraction.rich) {
      _presentRich(projection);
    } else {
      _presentLinear(projection);
    }
  }

  /// Writes one workflow stage message exactly as the legacy component does:
  /// the stage spine body line with the component foreground.
  void _writeStageMessage(
    String text, {
    bool rich = false,
    bool closes = true,
  }) {
    _spine(rich: rich).write(
      runtime.output,
      text,
      foreground: colors.foreground,
      closes: closes,
    );
  }

  /// Writes one stage hint with the foreground and screen-reader visibility
  /// used by the legacy date workflow.
  void _writeStageHint(String text, {bool rich = false}) {
    _spine(rich: rich).hint(
      runtime.output,
      text,
      foreground: colors.foreground,
      suppressInScreenReader: false,
    );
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

  void _presentLinear(DateInputProjection projection) {
    // Linear interaction still uses a live editable row when the selected
    // output positively supports rich interaction. This is a renderer fact:
    // legacy sequential reports are the fallback for outputs without cursor
    // capability, not a behavioral difference visible to the component.
    final liveEditable = profile?.supportsRichInteraction == true;
    if (liveEditable && !runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    if (liveEditable) _richRepaintActive = true;
    var repaint = false;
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
        repaint = liveEditable;
        if (projection.stage == DateInputStage.entry) return;
      }

      // Opening the review stage writes the review evidence and action guidance
      // before the empty review editor reports its state.
      final review = projection.review?.value;
      if (review != null) {
        _writeStageMessage(review, closes: false);
        _writeStageHint(
          'Type /submit to accept or /edit to return to the draft; /cancel cancels.',
        );
      }
      final validation = projection.validation?.value;
      if (validation != null) _writeStageMessage(validation);
      final notice = projection.preStageNotice?.value;
      if (notice != null) {
        if (liveEditable) runtime.output.writeln();
        _writeNotice(notice);
      }

      if (liveEditable) {
        repaint = true;
        return;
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
    if (repaint) runtime.repaintPrompt();
  }

  /// Writes the rich date stage presentation: reset, opening with the current
  /// draft, and the focus cue. All enclosure/heading/rail glyph decisions stay
  /// inside the structural spine.
  void _writeStagePresentation(DateInputProjection projection) {
    final spine = _spine(rich: true);
    final focus = projection.focusLabel;
    if (spine.encloses) {
      spine.reset(runtime.output);
      spine.write(
        runtime.output,
        '${projection.label.value} Active format: ${projection.formatDescription}; ${projection.calendarState.calendar.name} calendar. Draft: ${projection.draftText}.',
        foreground: colors.foreground,
      );
    } else if (spine.heads) {
      spine.reset(runtime.output);
      spine.opening(
        runtime.output,
        title: projection.label.value,
        body:
            'Active format: ${projection.formatDescription}; ${projection.calendarState.calendar.name} calendar. Draft: ${projection.draftText}.',
        foreground: colors.foreground,
        bodyForeground: colors.foreground,
        event: StageEvent.state,
      );
    }
    spine.hint(
      runtime.output,
      focus == 'Review'
          ? 'Focus: Review. Enter reviews; Tab moves forward; Shift-Tab or Ctrl+B moves back.'
          : 'Focus: $focus. Tab or slash moves forward; Shift-Tab or Ctrl+B moves back; Up/Down adjusts without carry. Enter advances or reviews.',
      foreground: colors.foreground,
      suppressInScreenReader: false,
    );
  }

  void _writeReviewOpening(DateInputProjection projection) {
    final review = projection.review?.value;
    if (review == null) return;
    _writeStageMessage(review, rich: true, closes: false);
    _writeStageHint(
      'Type /submit to accept or /edit to return to the draft; /cancel cancels.',
      rich: true,
    );
    _writeStageHint(
      'Review action: Edit. Tab or Ctrl+B changes action; Enter activates.',
      rich: true,
    );
  }

  void _presentRich(DateInputProjection projection) {
    if (!runtime.promptRepaintRegistered) {
      runtime.registerPromptRepaint(_repaintRich);
    }
    _richRepaintActive = true;
    runtime.write(() {
      switch (projection.cycle) {
        case DateInputCycle.stageTransition:
          runtime.output.writeln();
          final pre = projection.preStageNotice?.value;
          if (pre != null) _writeStageMessage(pre, rich: true);
          _writeStagePresentation(projection);
        case DateInputCycle.stageContinuation:
          final pre = projection.preStageNotice?.value;
          if (pre != null) _writeStageMessage(pre, rich: true);
          _writeStagePresentation(projection);
        case DateInputCycle.inEditNotice:
          final pre = projection.preStageNotice?.value;
          if (pre != null) _writeStageMessage(pre, rich: true);
        case DateInputCycle.editRefusal:
          runtime.output.writeln();
          final notice = projection.validation?.value;
          if (notice != null) _writeNotice(notice);
        case DateInputCycle.review:
          _writeReviewOpening(projection);
        case DateInputCycle.fieldEdit:
          final transcriptHelp = projection.help;
          if (transcriptHelp != null && !projection.helpActive) {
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
          }
          final validation = projection.validation?.value;
          if (validation != null) {
            _writeStageMessage(validation, rich: true);
          }
          final reviewAction = projection.reviewAction;
          if (projection.postStageNotice != null) {
            _writeStageHint(projection.postStageNotice!.value, rich: true);
          } else if (reviewAction != null &&
              projection.validation == null &&
              projection.review == null &&
              projection.submission == null &&
              projection.help == null &&
              projection.cycle == DateInputCycle.fieldEdit) {
            // Review-action changes are explicit projections. Ordinary editing
            // in the review action has the same cycle but carries no action
            // change marker; behavior supplies one only for focus changes.
          }
      }
    });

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
      runtime.session?._takePromptTranscriptRows();
    }
    if (modalHelp != ProjectionModalHelpPresentation.notModal) return;
    runtime.repaintPrompt();
  }

  void _repaintRich() {
    final projection = _projection;
    if (projection == null || !_richRepaintActive) return;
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

/// Runs the projection-based DateInput behavior through the owned session.
Future<PromptResult<CivilDate>> promptProjectionDateInputWithSession(
  TerminalSession session, {
  required String label,
  DateFieldOrder? order,
  DateCalendar? calendar,
  DateDigits? digits,
  String? initialValue,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) {
  if (order == null && (calendar != null || digits != null)) {
    throw ArgumentError(
      'A calendar or digit override requires an explicit field order.',
    );
  }
  return session._promptRunner<CivilDate>((
    source,
    mode, {
    outputProfile,
    keys,
    session,
  }) async {
    var resolvedOrder = order;
    var resolvedCalendar = calendar ?? DateCalendar.gregorian;
    var resolvedDigits = digits ?? DateDigits.ascii;
    var resolvedLabel = label;
    if (resolvedOrder == null) {
      final system = _systemDateProfile();
      if (system == null) {
        return Unavailable<CivilDate>(
          'System date preferences are unsupported or unresolved; specify a calendar and field order.',
        );
      }
      resolvedOrder = system.order;
      resolvedCalendar = system.calendar;
      resolvedDigits = system.digits;
      resolvedLabel =
          '$label (effective system pattern ${system.pattern}, adapted to slash)';
    }
    final scripted = source as ScriptedInput;
    final effectiveProfile = _effectiveOutputProfile(scripted, outputProfile);
    final resolution = resolveProjectionInteraction(
      profile: effectiveProfile,
      mode: mode,
      screenReader: session?._screenReader == true,
    );
    final interaction = resolution.interaction;
    if (interaction == null) {
      return Unavailable<CivilDate>(resolution.unavailableReason!);
    }
    final behavior = ProjectionDateInput(
      resolvedLabel,
      order: resolvedOrder,
      calendar: resolvedCalendar,
      digits: resolvedDigits,
      initialValue: initialValue,
      supplementaryHelp: supplementaryHelp,
    );
    final adapter = ProjectionDateInputSessionAdapter(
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
        if (result is Cancelled<CivilDate>) {
          transcript._event(TextInputPresentationEventKind.cancelled);
        } else if (result is Interrupted<CivilDate>) {
          transcript._event(TextInputPresentationEventKind.interrupted);
        } else if (result is InputEnded<CivilDate>) {
          transcript._event(TextInputPresentationEventKind.inputEnded);
        }
      }
      return result;
    } finally {
      adapter.finish();
    }
  });
}
