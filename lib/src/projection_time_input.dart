/// Environment-agnostic TimeInput behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable time-input projections. It does not know how input was acquired,
/// how output is written, or which terminal capabilities were detected.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// The workflow stage help is requested for.
enum TimeHelpStage { field, formatted, submit }

/// Immutable TimeInput configuration; each invocation creates its own state.
final class ProjectionTimeInput {
  ProjectionTimeInput(
    this.label, {
    this.twelveHour = false,
    this.seconds = false,
    this.initialValue,
  }) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue != null && parse(initialValue!) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final bool twelveHour;
  final bool seconds;
  final String? initialValue;

  String get formatDescription =>
      '${seconds ? 'HH:mm:ss' : 'HH:mm'}${twelveHour ? ' AM or PM (period required; hours 01-12)' : ' (hours 00-23)'}; minutes${seconds ? ' and seconds' : ''} 00-59';
  String get errorText => 'Enter $formatDescription.';

  ({int hour, int minute, int? second})? parse(String value) {
    final pattern = seconds
        ? r'^([0-9]{2}):([0-9]{2}):([0-9]{2})'
        : r'^([0-9]{2}):([0-9]{2})';
    final match = RegExp('$pattern${twelveHour ? r' (AM|PM)' : ''}\$')
        .firstMatch(value);
    if (match == null) return null;
    var hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    final second = seconds ? int.parse(match[3]!) : null;
    if (minute > 59 ||
        (second != null && second > 59) ||
        (twelveHour ? hour < 1 || hour > 12 : hour > 23)) {
      return null;
    }
    if (twelveHour) {
      final period = match[seconds ? 4 : 3];
      hour = hour % 12 + (period == 'PM' ? 12 : 0);
    }
    return (hour: hour, minute: minute, second: second);
  }

  /// Component help for one interaction stage, matching the legacy content.
  String help({
    required bool linear,
    String? field,
    TimeHelpStage stage = TimeHelpStage.field,
  }) {
    final clockSpec =
        '$formatDescription (${seconds ? 'seconds included' : 'minutes only'}, ${twelveHour ? '12-hour clock with required AM/PM' : '24-hour clock'}).';
    if (linear) {
      return HelpMenu(
        title: 'TimeInput — Entering a complete $formatDescription time',
        warnings: const ['Time of day only, not a date or timezone.'],
        restrictions: const ['An invalid draft stays editable for correction.'],
        commands: standardLinearCommands,
        commandNote: shortCommandQuotingNote,
        format: [clockSpec],
      ).render();
    }
    if (stage == TimeHelpStage.submit) {
      return HelpMenu(
        title: 'TimeInput — Submit',
        warnings: const ['Time of day only, not a date or timezone.'],
        restrictions: const ['Retained draft stays available until accepted.'],
        shortcuts: const [
          HelpEntry('Enter', 'Accept completed time'),
          HelpEntry('Tab', 'Move to fields'),
          HelpEntry('Shift+Tab / Ctrl+B', 'Move back'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [clockSpec],
      ).render();
    }
    if (stage == TimeHelpStage.formatted) {
      return HelpMenu(
        title: 'TimeInput — Editing formatted time',
        warnings: const ['Time of day only, not a date or timezone.'],
        shortcuts: const [
          HelpEntry('Enter', 'Reload labeled fields from formatted value'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [clockSpec],
      ).render();
    }
    return HelpMenu(
      title: 'TimeInput — Editing the ${field ?? 'focused'} field',
      warnings: const ['Time of day only, not a date or timezone.'],
      restrictions: const [
        'One labeled field at a time; incomplete fields remain drafts.',
        'Up/Down or +/- adjust only the focused field without wrapping.',
      ],
      shortcuts: const [
        HelpEntry('Tab', 'Move between fields and actions'),
        HelpEntry('Shift+Tab / Ctrl+B', 'Move back'),
        HelpEntry('Up/Down / +/-', 'Adjust focused field without wrapping'),
        HelpEntry('Enter', 'Advance or activate focused action'),
        HelpEntry('F1', 'Open help'),
        HelpEntry('Escape', 'Dismiss help or cancel'),
        HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      format: [clockSpec],
    ).render();
  }

  Future<PromptResult<({int hour, int minute, int? second})>> prompt(
    PromptSurface surface,
  ) async {
    if (surface.interaction == PromptSurfaceInteraction.rich) {
      return _promptRich(surface);
    }
    return _promptLinear(surface);
  }

  /// Linear interaction: whole-draft entry with command-aware editing.
  Future<PromptResult<({int hour, int minute, int? second})>> _promptLinear(
    PromptSurface surface,
  ) async {
    var chars = (initialValue ?? '').characters.toList();
    var caret = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    String? validation;
    String? notice;
    String? review;
    var helpVisible = false;
    var helpTranscriptPending = false;

    void emit() {
      surface.present(
        TimeInputProjection(
          label: DisplayText.from('$label.'),
          formatDescription: formatDescription,
          cycle: TimeInputCycle.fieldEdit,
          draftText: chars.join(),
          focusLabel: '',
          editable: TextInputEditableRegion(
            beforeCaret: DisplayText.from(chars.take(caret).join()),
            afterCaret: DisplayText.from(chars.skip(caret).join()),
          ),
          caret: caret,
          length: chars.length,
          validation: validation == null ? null : DisplayText.from(validation!),
          preStageNotice: notice == null ? null : DisplayText.from(notice!),
          review: review == null ? null : DisplayText.from(review!),
          help: helpVisible || helpTranscriptPending
              ? [
                  for (final line in help(linear: true).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          containsPaste: provenance.contains(true),
        ),
      );
      if (!helpVisible) helpTranscriptPending = false;
      validation = null;
      notice = null;
      review = null;
    }

    /// Inserts text with the legacy single-line editing semantics. Returns
    /// without inserting when the input is rejected, carrying the refusal as
    /// a notice.
    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        notice = 'Paste rejected: single-line printable text only.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(caret, added);
      provenance.insertAll(caret, List<bool>.filled(added.length, paste));
      caret += added.length;
      final caretOffset = chars.take(caret).join().length;
      final flags = <bool>[];
      for (var index = 0; index < chars.length; index++) {
        flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      caret = 0;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) caret = index + 1;
        offset = end;
      }
    }

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) {
        return InputEnded<({int hour, int minute, int? second})>();
      }
      if (event is PromptRejectedInputEvent) {
        notice = event.reason;
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          insert(event.text, event.paste);
          emit();
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        if (!helpVisible) emit();
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) {
        return Interrupted<({int hour, int minute, int? second})>();
      }
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled<({int hour, int minute, int? second})>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;
      if (key == PromptSurfaceKey.enter) {
        final text = chars.join();
        if (!provenance.contains(true)) {
          if (text == '/cancel') {
            return Cancelled<({int hour, int minute, int? second})>();
          }
          if (text == '/help') {
            helpTranscriptPending = true;
            emit();
            // clearHelpCommand: the command draft is discarded after help.
            chars = <String>[];
            provenance = <bool>[];
            caret = 0;
            emit();
            continue;
          }
          if (text.startsWith(r'\')) {
            final unquoted = text.substring(1);
            if (unquoted == '/help' ||
                unquoted == '/cancel' ||
                unquoted.startsWith(r'\')) {
              // A quoted command becomes literal answer data.
              chars = unquoted.characters.toList();
              provenance = List<bool>.filled(
                chars.length,
                true,
                growable: true,
              );
              caret = chars.length;
            }
          }
        }
        final draft = chars.join();
        final parsed = parse(draft);
        if (parsed != null) {
          review = 'Review: $draft is a time of day without date or timezone.';
          emit();
          return Accepted<({int hour, int minute, int? second})>(parsed);
        }
        validation = '$errorText Correct the retained draft.';
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.arrowLeft) {
        if (caret > 0) caret--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (caret < chars.length) caret++;
      } else if (key == PromptSurfaceKey.home) {
        caret = 0;
      } else if (key == PromptSurfaceKey.end) {
        caret = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (caret < chars.length) {
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else {
        emit();
        continue;
      }
      emit();
    }
  }

  /// Rich interaction: labeled segment editing with focus movement,
  /// adjustment, formatted-time editing and an explicit submit action.
  Future<PromptResult<({int hour, int minute, int? second})>> _promptRich(
    PromptSurface surface,
  ) async {
    final labels = <String>['Hour', 'Minute', if (seconds) 'Second'];
    final draft = initialValue ?? '';
    final clock = draft.split(' ').first.split(':');
    final fields = List<String>.generate(
      labels.length,
      (index) => index < clock.length ? clock[index] : '',
    );
    var period = draft.contains(' ') ? draft.split(' ').skip(1).join(' ') : '';
    final controls = [
      ...labels,
      if (twelveHour) 'Period',
      'Edit formatted time',
      'Submit',
    ];
    var focus = 0;

    String current() {
      if (fields.every((field) => field.isEmpty) && period.isEmpty) return '';
      final clockText = fields.join(':');
      return twelveHour ? '$clockText $period' : clockText;
    }

    var chars = <String>[];
    var caret = 0;
    var provenance = <bool>[];
    var helpVisible = false;

    int segmentCount() => labels.length + (twelveHour ? 1 : 0);
    bool inSegments() => focus < segmentCount();
    bool isPeriod() => inSegments() && controls[focus] == 'Period';
    bool inFormatted() => focus == segmentCount();
    bool inSubmit() => focus == controls.length - 1;

    void loadField() {
      final initial = inSegments()
          ? (isPeriod() ? period : fields[focus])
          : inFormatted()
          ? current()
          : '';
      chars = initial.characters.toList();
      caret = chars.length;
      provenance = List<bool>.filled(chars.length, false, growable: true);
    }

    void storeField() {
      if (inSegments()) {
        if (isPeriod()) {
          period = chars.join();
        } else {
          fields[focus] = chars.join();
        }
      }
    }

    String stageHelp() {
      if (inFormatted()) {
        return help(linear: false, stage: TimeHelpStage.formatted);
      }
      if (inSubmit()) return help(linear: false, stage: TimeHelpStage.submit);
      return help(linear: false, field: controls[focus]);
    }

    void emit({
      required TimeInputCycle cycle,
      String? preStageNotice,
      String? postStageNotice,
      String? editNotice,
      String? review,
    }) {
      surface.present(
        TimeInputProjection(
          label: DisplayText.from('$label.'),
          formatDescription: formatDescription,
          cycle: cycle,
          draftText: current(),
          focusLabel: controls[focus],
          editable: TextInputEditableRegion(
            beforeCaret: DisplayText.from(chars.take(caret).join()),
            afterCaret: DisplayText.from(chars.skip(caret).join()),
          ),
          caret: caret,
          length: chars.length,
          preStageNotice: preStageNotice == null
              ? null
              : DisplayText.from(preStageNotice),
          postStageNotice: postStageNotice == null
              ? null
              : DisplayText.from(postStageNotice),
          validation: editNotice == null ? null : DisplayText.from(editNotice),
          review: review == null ? null : DisplayText.from(review),
          help: helpVisible
              ? [
                  for (final line in stageHelp().split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          containsPaste: provenance.contains(true),
        ),
      );
    }

    /// The adjustment result for the focused segment, or null when the field
    /// is not numeric. Mirrors the legacy no-wrap semantics, including the
    /// period toggle.
    String? adjust(int delta) {
      final before = isPeriod() ? period : fields[focus];
      if (isPeriod()) {
        final next = delta > 0
            ? (before == 'AM' ? 'PM' : before)
            : (before == 'PM' ? 'AM' : before);
        period = next;
        return next;
      }
      final number = int.tryParse(before);
      if (number == null) return null;
      final min = focus == 0 && twelveHour ? 1 : 0;
      final max = focus == 0 ? (twelveHour ? 12 : 23) : 59;
      final next = number + delta;
      if (next >= min && next <= max) {
        fields[focus] = next.toString().padLeft(before.length, '0');
      }
      return fields[focus];
    }

    /// Applies a focus-moving or adjusting action, then re-presents the
    /// stage exactly as the legacy workflow does.
    void transition({String? preStageNotice, bool endsLine = true}) {
      loadField();
      emit(
        cycle: endsLine
            ? TimeInputCycle.stageTransition
            : TimeInputCycle.stageContinuation,
        preStageNotice: preStageNotice,
        postStageNotice: inFormatted()
            ? 'Edit formatted time; Enter finishes editing.'
            : null,
      );
    }

    void adjustAndTransition(int delta) {
      final before = isPeriod() ? period : fields[focus];
      final numeric = isPeriod() || int.tryParse(before) != null;
      adjust(delta);
      transition(
        preStageNotice: numeric
            ? null
            : 'Enter a complete numeric field before adjustment.',
      );
    }

    loadField();
    // The opening stage presentation: shown without ending an editable line.
    emit(cycle: TimeInputCycle.stageContinuation, postStageNotice: null);
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) {
        return InputEnded<({int hour, int minute, int? second})>();
      }
      if (event is PromptRejectedInputEvent) {
        emit(cycle: TimeInputCycle.editRefusal, editNotice: event.reason);
        continue;
      }
      if (event is PromptTextEvent) {
        if (helpVisible) continue;
        // Paste carrying time separators edits one field at a time.
        if (event.paste &&
            inSegments() &&
            (event.text.contains(':') || event.text.contains(' '))) {
          emit(
            cycle: TimeInputCycle.inEditNotice,
            preStageNotice: 'Paste only one time field at a time.',
          );
          continue;
        }
        if (inSegments() && !event.paste) {
          if (event.text == ':' || (isPeriod() && event.text == ' ')) {
            storeField();
            focus = (focus + 1) % controls.length;
            transition();
            continue;
          }
          if (event.text == '+') {
            storeField();
            adjustAndTransition(1);
            continue;
          }
          if (event.text == '-') {
            storeField();
            adjustAndTransition(-1);
            continue;
          }
        }
        // Insert with the segment length limit when editing a field.
        if (event.paste &&
            event.text.runes.any((rune) => rune < 32 || rune == 127)) {
          emit(
            cycle: TimeInputCycle.editRefusal,
            editNotice: 'Paste rejected: single-line printable text only.',
          );
          continue;
        }
        final maxLength = inSegments() ? 2 : null;
        final candidate =
            chars.take(caret).join() + event.text + chars.skip(caret).join();
        if (maxLength != null && candidate.characters.length > maxLength) {
          emit(
            cycle: TimeInputCycle.editRefusal,
            editNotice:
                'Insertion rejected: character limit is $maxLength graphemes.',
          );
          continue;
        }
        final added = event.text.characters.toList();
        chars.insertAll(caret, added);
        provenance.insertAll(
          caret,
          List<bool>.filled(added.length, event.paste),
        );
        caret += added.length;
        final caretOffset = chars.take(caret).join().length;
        final flags = <bool>[];
        for (var index = 0; index < chars.length; index++) {
          flags.addAll(
            List<bool>.filled(chars[index].length, provenance[index]),
          );
        }
        chars = chars.join().characters.toList();
        provenance = <bool>[];
        var offset = 0;
        caret = 0;
        for (var index = 0; index < chars.length; index++) {
          final end = offset + chars[index].length;
          provenance.add(flags.sublist(offset, end).contains(true));
          if (offset < caretOffset) caret = index + 1;
          offset = end;
        }
        emit(cycle: TimeInputCycle.fieldEdit);
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit(cycle: TimeInputCycle.fieldEdit);
        continue;
      }
      if (event is PromptGestureEvent) {
        final isControlB =
            event.key == 'B' &&
            event.modifiers.contains(PromptKeyModifier.control);
        if (isControlB) {
          if (!helpVisible) {
            storeField();
            if (inSubmit()) {
              focus = segmentCount();
            } else {
              focus = (focus + controls.length - 1) % controls.length;
            }
            transition();
          }
          continue;
        }
        emit(cycle: TimeInputCycle.fieldEdit);
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) {
        return Interrupted<({int hour, int minute, int? second})>();
      }
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit(cycle: TimeInputCycle.fieldEdit);
          continue;
        }
        if (inFormatted()) {
          // Escape inside the formatted-time edit abandons the edit and
          // returns to the stage rather than cancelling the prompt.
          loadField();
          emit(
            cycle: TimeInputCycle.stageContinuation,
            postStageNotice: 'Edit formatted time; Enter finishes editing.',
          );
          continue;
        }
        return Cancelled<({int hour, int minute, int? second})>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit(cycle: TimeInputCycle.fieldEdit);
        }
        continue;
      }
      if (helpVisible) continue;
      if (key == PromptSurfaceKey.enter) {
        if (inSubmit()) {
          final parsed = parse(current());
          if (parsed != null) {
            surface.present(
              TimeInputProjection(
                label: DisplayText.from('$label.'),
                formatDescription: formatDescription,
                cycle: chars.isNotEmpty
                    ? TimeInputCycle.stageTransition
                    : TimeInputCycle.stageContinuation,
                draftText: current(),
                focusLabel: controls[focus],
                editable: TextInputEditableRegion(
                  beforeCaret: DisplayText.from(chars.take(caret).join()),
                  afterCaret: DisplayText.from(chars.skip(caret).join()),
                ),
                caret: caret,
                length: chars.length,
                review: DisplayText.from(
                  'Review: ${current()} is a time of day without date or timezone.',
                ),
              ),
            );
            return Accepted<({int hour, int minute, int? second})>(parsed);
          }
          final hadSubmitDraft = chars.isNotEmpty;
          loadField();
          emit(
            cycle: hadSubmitDraft
                ? TimeInputCycle.stageTransition
                : TimeInputCycle.stageContinuation,
            preStageNotice: errorText,
          );
          continue;
        }
        if (inFormatted()) {
          // Finishing the formatted edit reloads the labeled fields.
          final edited = chars.join();
          final parts = edited.split(' ');
          final editedClock = parts.first.split(':');
          for (var index = 0; index < fields.length; index++) {
            fields[index] = index < editedClock.length
                ? editedClock[index]
                : '';
          }
          period = twelveHour && parts.length > 1
              ? parts.skip(1).join(' ')
              : '';
          final invalid = parse(current()) == null;
          // A submitted formatted edit reloads the labeled fields but keeps
          // focus on the formatted-time control, exactly as the legacy loop.
          transition(
            preStageNotice: invalid ? errorText : null,
            endsLine: false,
          );
          continue;
        }
        storeField();
        focus = (focus + 1) % controls.length;
        transition(endsLine: false);
        continue;
      }
      if (key == PromptSurfaceKey.tab) {
        storeField();
        if (inSubmit()) {
          focus = 0;
        } else if (inFormatted()) {
          focus++;
        } else {
          focus = (focus + 1) % controls.length;
        }
        transition();
        continue;
      }
      if (key == PromptSurfaceKey.backtab) {
        storeField();
        focus = (focus + controls.length - 1) % controls.length;
        transition();
        continue;
      }
      if (key == PromptSurfaceKey.arrowUp ||
          key == PromptSurfaceKey.arrowDown) {
        if (inSegments()) {
          storeField();
          adjustAndTransition(key == PromptSurfaceKey.arrowUp ? 1 : -1);
          continue;
        }
        emit(cycle: TimeInputCycle.fieldEdit);
        continue;
      }
      if (key == PromptSurfaceKey.arrowLeft) {
        if (caret > 0) caret--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (caret < chars.length) caret++;
      } else if (key == PromptSurfaceKey.home) {
        caret = 0;
      } else if (key == PromptSurfaceKey.end) {
        caret = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (caret < chars.length) {
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else {
        emit(cycle: TimeInputCycle.fieldEdit);
        continue;
      }
      emit(cycle: TimeInputCycle.fieldEdit);
    }
  }
}
