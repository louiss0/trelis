/// Environment-agnostic DateInput behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable date-input projections. It does not know how input was acquired,
/// how output is written, which terminal capabilities were detected, or which
/// operating system supplied the active locale profile.
library;

import 'package:characters/characters.dart';

import 'date_value.dart';
import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Mutable editing state private to one projection behavior invocation.
final class _DraftEditor {
  _DraftEditor(String initial)
    : chars = initial.characters.toList(),
      provenance = List<bool>.filled(
        initial.characters.length,
        false,
        growable: true,
      ) {
    caret = chars.length;
  }

  List<String> chars;
  List<bool> provenance;
  late int caret;

  String get text => chars.join();
  bool get containsPaste => provenance.contains(true);

  TextInputEditableRegion get editable => TextInputEditableRegion(
    beforeCaret: DisplayText.from(chars.take(caret).join()),
    afterCaret: DisplayText.from(chars.skip(caret).join()),
  );

  /// Inserts text with single-line printable paste and length semantics.
  /// Returns the refusal text when no insertion happened.
  String? insert(String data, {required bool paste, int? maxLength}) {
    if (paste && data.runes.any((rune) => rune < 32 || rune == 127)) {
      return 'Paste rejected: single-line printable text only.';
    }
    final candidate =
        chars.take(caret).join() + data + chars.skip(caret).join();
    if (maxLength != null && candidate.characters.length > maxLength) {
      return 'Insertion rejected: character limit is $maxLength graphemes.';
    }
    final added = data.characters.toList();
    chars.insertAll(caret, added);
    provenance.insertAll(caret, List<bool>.filled(added.length, paste));
    caret += added.length;

    // Input arrives in code-point fragments, while editing is defined over
    // grapheme clusters. Re-split the whole draft after insertion so a
    // modifier or combining mark joins the cluster it completes.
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
    return null;
  }

  /// Applies one editing key. Returns false when the key is not an editing key.
  bool edit(PromptSurfaceKey key) {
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
      return false;
    }
    return true;
  }

  void clear() {
    chars = <String>[];
    provenance = <bool>[];
    caret = 0;
  }

  void replace(
    String text, {
    bool pasteProvenance = false,
    List<bool>? exactProvenance,
  }) {
    chars = text.characters.toList();
    provenance = exactProvenance == null
        ? List<bool>.filled(chars.length, pasteProvenance, growable: true)
        : List<bool>.of(exactProvenance, growable: true);
    if (provenance.length != chars.length) {
      provenance = List<bool>.filled(
        chars.length,
        pasteProvenance,
        growable: true,
      );
    }
    caret = chars.length;
  }
}

/// Immutable DateInput configuration; each invocation creates its own state.
final class ProjectionDateInput {
  ProjectionDateInput(
    this.label, {
    required this.order,
    required this.calendar,
    required this.digits,
    this.initialValue,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    final initial = initialValue;
    if (initial != null && parse(initial) == null) {
      throw ArgumentError.value(initial, 'initialValue');
    }
  }

  final String label;
  final DateFieldOrder order;
  final DateCalendar calendar;
  final DateDigits digits;
  final String? initialValue;

  /// Retained as immutable configuration for parity with the legacy
  /// component. The legacy date workflow does not splice these lines into its
  /// stage-specific help; projection behavior preserves that observable
  /// contract rather than inventing a new one.
  final List<String> supplementaryHelp;

  String get formatDescription => formatDateFieldOrder(order);

  CivilDate? parse(String value) =>
      parseArithmeticCivilDateText(value, order, calendar, digits);

  int? segmentNumber(String value) => dateSegmentNumber(value, digits);

  DateInputCalendarState calendarState([CivilDate? value]) {
    String? iso;
    if (value != null) {
      iso =
          '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
    }
    return DateInputCalendarState(
      calendar: calendar == DateCalendar.buddhist
          ? DateInputCalendarSystem.buddhist
          : DateInputCalendarSystem.gregorian,
      digits: switch (digits) {
        DateDigits.ascii => DateInputDigitRepertoire.ascii,
        DateDigits.thai => DateInputDigitRepertoire.thai,
        DateDigits.arabicIndic => DateInputDigitRepertoire.arabicIndic,
      },
      order: switch (order) {
        DateFieldOrder.dayMonthYear =>
          DateInputFieldOrderProjection.dayMonthYear,
        DateFieldOrder.monthDayYear =>
          DateInputFieldOrderProjection.monthDayYear,
        DateFieldOrder.yearMonthDay =>
          DateInputFieldOrderProjection.yearMonthDay,
      },
      inputYear: value?.inputYear,
      month: value?.month,
      day: value?.day,
      prolepticYear: value?.year,
      isoDate: iso,
    );
  }

  /// Component help for one interaction stage, matching the legacy content.
  String help({required bool linear, String? field, bool review = false}) {
    final formatLines = [
      '${calendar.name} calendar, $formatDescription, ASCII and ${digits.name} digits.',
      'Four-digit year and one- or two-digit month and day.',
    ];
    if (linear) {
      return HelpMenu(
        title: review ? 'DateInput — Review' : 'DateInput — Entering a date',
        restrictions: const [
          'Incomplete fields remain drafts until review.',
          'Date only, no timezone.',
        ],
        shortcuts: review
            ? const [HelpEntry('Escape', 'Return to date entry')]
            : const [],
        commands: [
          if (review) const HelpEntry('/submit', 'Accept reviewed date'),
          ...standardLinearCommands,
        ],
        commandNote: shortCommandQuotingNote,
        format: [
          ...formatLines,
          if (!review) 'Write the whole date, then review it with /submit; Escape returns from review.',
        ],
      ).render();
    }
    if (review) {
      return HelpMenu(
        title: 'DateInput — Review',
        restrictions: const ['Incomplete fields remain drafts until review.'],
        shortcuts: const [
          HelpEntry('Tab / Ctrl+B', 'Change review action'),
          HelpEntry('Enter', 'Activate selected review action'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or return to fields'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        commands: const [
          HelpEntry('/submit', 'Accept reviewed date'),
          HelpEntry('/edit', 'Return to fields'),
          HelpEntry('/cancel', 'Cancel prompt'),
        ],
        format: formatLines,
      ).render();
    }
    return HelpMenu(
      title: 'DateInput — Editing the ${field ?? 'focused'} field',
      restrictions: const [
        'One numeric field at a time; incomplete fields remain drafts until review.',
        'Up/Down adjusts only the focused field without carry.',
      ],
      shortcuts: const [
        HelpEntry('Tab or /', 'Move to next field'),
        HelpEntry('Shift+Tab / Ctrl+B', 'Move to previous field'),
        HelpEntry('Up/Down', 'Adjust focused field without carry'),
        HelpEntry('Enter', 'Advance or open review'),
        HelpEntry('F1', 'Open help'),
        HelpEntry('Escape', 'Dismiss help or cancel'),
        HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      format: formatLines,
    ).render();
  }

  String dateError(String draft) {
    final parts = draft.split('/');
    if (parts.length != 3) {
      return 'Invalid date: enter all three slash-separated fields.';
    }
    final labels = switch (order) {
      DateFieldOrder.dayMonthYear => ['day', 'month', 'year'],
      DateFieldOrder.monthDayYear => ['month', 'day', 'year'],
      DateFieldOrder.yearMonthDay => ['year', 'month', 'day'],
    };
    final values = <String, int>{};
    for (var i = 0; i < 3; i++) {
      final field = labels[i];
      final value = segmentNumber(parts[i]);
      final width = parts[i].runes.length;
      if (value == null ||
          (field == 'year' ? width != 4 : width < 1 || width > 2)) {
        return 'Invalid date: $field must use the indicated width and one digit repertoire.';
      }
      values[field] = value;
    }
    final year = values['year']!;
    final month = values['month']!;
    if (year < (calendar == DateCalendar.buddhist ? 2484 : 1)) {
      return 'Invalid date: year is outside the supported calendar range.';
    }
    if (month < 1 || month > 12) {
      return 'Invalid date: month must be 1 through 12.';
    }
    return 'Invalid date: day does not exist in the selected month and year.';
  }

  Future<PromptResult<CivilDate>> prompt(PromptSurface surface) async {
    if (surface.interaction == PromptSurfaceInteraction.rich) {
      return _promptRich(surface);
    }
    return _promptLinear(surface);
  }

  void _present(
    PromptSurface surface, {
    required DateInputCycle cycle,
    required DateInputStage stage,
    required String draftText,
    required String focusLabel,
    required _DraftEditor editor,
    CivilDate? validDate,
    DateInputReviewAction? reviewAction,
    String? preStageNotice,
    String? postStageNotice,
    String? validation,
    String? review,
    List<String>? help,
    bool helpActive = false,
    DateInputSubmission? submission,
  }) {
    surface.present(
      DateInputProjection(
        label: DisplayText.from('$label.'),
        formatDescription: formatDescription,
        cycle: cycle,
        stage: stage,
        calendarState: calendarState(validDate),
        draftText: draftText,
        focusLabel: focusLabel,
        editable: editor.editable,
        caret: editor.caret,
        length: editor.chars.length,
        reviewAction: reviewAction,
        preStageNotice: preStageNotice == null
            ? null
            : DisplayText.from(preStageNotice),
        postStageNotice: postStageNotice == null
            ? null
            : DisplayText.from(postStageNotice),
        validation: validation == null ? null : DisplayText.from(validation),
        review: review == null ? null : DisplayText.from(review),
        help: help == null
            ? null
            : [
                for (final line in help.join('\n').split('\n'))
                  DisplayText.from(line),
              ],
        helpActive: helpActive,
        containsPaste: editor.containsPaste,
        submission: submission,
      ),
    );
  }

  /// Unquotes a linear command exactly as the legacy editor does. Paste
  /// provenance makes the whole draft literal, so pasted commands are data.
  ({String text, bool literal, String? command}) _commanded(
    _DraftEditor editor,
    Set<String> extraCommands,
  ) {
    final text = editor.text;
    if (editor.containsPaste) {
      return (text: text, literal: true, command: null);
    }
    final commands = {'/cancel', '/help', ...extraCommands};
    if (commands.contains(text)) {
      return (text: text, literal: false, command: text);
    }
    var literal = false;
    var unquoted = text;
    if (text.startsWith(r'\\') ||
        (text.startsWith(r'\') && commands.contains(text.substring(1)))) {
      unquoted = text.substring(1);
      literal = true;
    }
    return (text: unquoted, literal: literal, command: null);
  }

  /// Linear interaction: whole-draft entry followed by command-aware review.
  Future<PromptResult<CivilDate>> _promptLinear(PromptSurface surface) async {
    final entry = _DraftEditor(initialValue ?? '');
    final reviewEditor = _DraftEditor('');
    var inReview = false;
    CivilDate? validDate;
    var acceptedDraft = '';
    var acceptedPaste = false;
    var helpVisible = false;

    void emitEntry({
      String? validation,
      String? notice,
      List<String>? helpLines,
      bool helpActive = false,
      DateInputSubmission? submission,
    }) {
      _present(
        surface,
        cycle: DateInputCycle.fieldEdit,
        stage: DateInputStage.entry,
        draftText: entry.text,
        focusLabel: '',
        editor: entry,
        validation: validation,
        preStageNotice: notice,
        help: helpLines,
        helpActive: helpActive,
        submission: submission,
      );
    }

    void emitReview({
      String? validation,
      List<String>? helpLines,
      bool helpActive = false,
      DateInputSubmission? submission,
      bool opening = false,
    }) {
      final value = validDate;
      final iso = value == null
          ? null
          : '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
      _present(
        surface,
        cycle: opening ? DateInputCycle.review : DateInputCycle.fieldEdit,
        stage: DateInputStage.review,
        draftText: acceptedDraft,
        focusLabel: 'Review',
        editor: reviewEditor,
        validDate: value,
        validation: validation,
        review: opening && value != null
            ? 'Review: ${calendar.name} year ${value.inputYear}, month ${value.month}, day ${value.day}; ISO date: $iso.'
            : null,
        help: helpLines,
        helpActive: helpActive,
        submission: submission,
      );
    }

    emitEntry();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<CivilDate>();
      if (event is PromptRejectedInputEvent) {
        if (inReview) {
          emitReview(validation: event.reason);
        } else {
          emitEntry(notice: event.reason);
        }
        continue;
      }
      if (event is PromptTextEvent) {
        if (helpVisible) continue;
        final editor = inReview ? reviewEditor : entry;
        final refusal = editor.insert(
          event.text,
          paste: event.paste,
          maxLength: inReview ? null : 10,
        );
        if (inReview) {
          emitReview(validation: refusal);
        } else {
          emitEntry(notice: refusal);
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        if (!helpVisible) {
          if (inReview) {
            emitReview();
          } else {
            emitEntry();
          }
        }
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted<CivilDate>();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          if (inReview) {
            emitReview();
          } else {
            emitEntry();
          }
          continue;
        }
        if (inReview) {
          // Escape is the way back: review returns to entry with the
          // accepted draft restored; cancellation is one more Escape away
          // in the entry stage.
          inReview = false;
          validDate = null;
          entry.replace(acceptedDraft, pasteProvenance: acceptedPaste);
          emitEntry();
          continue;
        }
        return Cancelled<CivilDate>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          final text = help(linear: true, review: inReview);
          if (inReview) {
            emitReview(helpLines: [text], helpActive: true);
          } else {
            emitEntry(helpLines: [text], helpActive: true);
          }
        }
        continue;
      }
      if (helpVisible) continue;

      if (key == PromptSurfaceKey.enter) {
        final editor = inReview ? reviewEditor : entry;
        final extra = inReview ? const {'/submit'} : const <String>{};
        final commanded = _commanded(editor, extra);
        final command = commanded.command;
        if (command == '/cancel') return Cancelled<CivilDate>();
        if (command == '/help') {
          final text = help(linear: true, review: inReview);
          if (inReview) {
            reviewEditor.clear();
            emitReview(helpLines: [text]);
          } else {
            emitEntry(helpLines: [text]);
            emitEntry();
          }
          continue;
        }
        if (inReview && command == '/submit') {
          final submission = DateInputSubmission(
            value: acceptedDraft,
            isLiteral: false,
            containsPaste: acceptedPaste,
          );
          emitReview(submission: submission);
          return Accepted<CivilDate>(validDate!);
        }

        final submission = DateInputSubmission(
          value: commanded.text,
          isLiteral: commanded.literal,
          containsPaste: editor.containsPaste,
        );
        if (!inReview) {
          final parsed = parse(commanded.text);
          if (parsed == null) {
            emitEntry(
              validation:
                  '${dateError(commanded.text)} Correct the retained draft.',
              submission: submission,
            );
            continue;
          }
          validDate = parsed;
          acceptedDraft = commanded.text;
          acceptedPaste = editor.containsPaste;
          inReview = true;
          reviewEditor.clear();
          emitReview(opening: true, submission: submission);
          continue;
        }
        reviewEditor.clear();
        emitReview(
          validation: 'Use /submit, or press Escape to return.',
          submission: submission,
        );
        continue;
      }

      final editor = inReview ? reviewEditor : entry;
      editor.edit(key);
      if (inReview) {
        emitReview();
      } else {
        emitEntry();
      }
    }
  }

  /// Rich interaction: labeled segment editing, then the explicit review
  /// workflow. The behavior works in fields and typed actions only; all stage,
  /// colour, width and glyph interpretation belongs to the renderer.
  Future<PromptResult<CivilDate>> _promptRich(PromptSurface surface) async {
    final names = switch (order) {
      DateFieldOrder.dayMonthYear => ['day', 'month', 'year'],
      DateFieldOrder.monthDayYear => ['month', 'day', 'year'],
      DateFieldOrder.yearMonthDay => ['year', 'month', 'day'],
    };
    final split = (initialValue ?? '').split('/');
    final segments = List<String>.generate(
      3,
      (index) => index < split.length ? split[index] : '',
    );
    final segmentProvenance = List<List<bool>>.generate(
      3,
      (index) => List<bool>.filled(segments[index].characters.length, false),
    );
    var acceptedSegmentProvenance = List<List<bool>>.generate(
      3,
      (index) => List<bool>.filled(segments[index].characters.length, false),
    );
    var focus = 0;
    final editor = _DraftEditor(segments[0]);
    final reviewEditor = _DraftEditor('');
    var inReview = false;
    var reviewFocus = DateInputReviewAction.edit;
    CivilDate? validDate;
    var acceptedDraft = '';
    var acceptedPaste = false;
    var helpVisible = false;

    String draft() => segments.join('/');
    bool inReviewControl() => focus == 3;
    int maxLength() => names[focus] == 'year' ? 4 : 2;

    void loadField() {
      if (inReviewControl()) {
        editor.replace('');
      } else {
        editor.replace(
          segments[focus],
          exactProvenance: segmentProvenance[focus],
        );
      }
    }

    void storeField() {
      if (!inReviewControl()) {
        segments[focus] = editor.text;
        segmentProvenance[focus] = List<bool>.of(editor.provenance);
      }
    }

    String stageHelp() => help(
      linear: false,
      field: inReviewControl() ? null : names[focus],
      review: inReviewControl(),
    );

    void emitEntry({
      required DateInputCycle cycle,
      String? preStageNotice,
      String? validation,
      List<String>? helpLines,
      bool helpActive = false,
      DateInputSubmission? submission,
    }) {
      _present(
        surface,
        cycle: cycle,
        stage: DateInputStage.entry,
        draftText: draft(),
        focusLabel: inReviewControl() ? 'Review' : names[focus],
        editor: editor,
        preStageNotice: preStageNotice,
        validation: validation,
        help: helpLines ?? (helpVisible ? [stageHelp()] : null),
        helpActive: helpActive,
        submission: submission,
      );
    }

    void emitReview({
      required DateInputCycle cycle,
      String? validation,
      String? postStageNotice,
      List<String>? helpLines,
      bool helpActive = false,
      DateInputSubmission? submission,
      bool opening = false,
    }) {
      final value = validDate;
      final iso = value == null
          ? null
          : '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
      _present(
        surface,
        cycle: cycle,
        stage: DateInputStage.review,
        draftText: acceptedDraft,
        focusLabel: 'Review',
        editor: reviewEditor,
        validDate: value,
        reviewAction: reviewFocus,
        validation: validation,
        postStageNotice: postStageNotice,
        review: opening && value != null
            ? 'Review: ${calendar.name} year ${value.inputYear}, month ${value.month}, day ${value.day}; ISO date: $iso.'
            : null,
        help:
            helpLines ??
            (helpVisible ? [help(linear: false, review: true)] : null),
        helpActive: helpActive,
        submission: submission,
      );
    }

    void restartEntry(String error) {
      final splitAgain = draft().split('/');
      for (var index = 0; index < 3; index++) {
        segments[index] = index < splitAgain.length ? splitAgain[index] : '';
        final accepted = acceptedSegmentProvenance[index];
        segmentProvenance[index] =
            accepted.length == segments[index].characters.length
            ? List<bool>.of(accepted)
            : List<bool>.filled(segments[index].characters.length, false);
      }
      focus = 0;
      loadField();
      emitEntry(
        cycle: DateInputCycle.stageContinuation,
        preStageNotice: '$error Correct the retained draft.',
      );
    }

    bool submitSegments() {
      final value = draft();
      final parsed = parse(value);
      if (parsed == null) {
        restartEntry(dateError(value));
        return false;
      }
      validDate = parsed;
      acceptedDraft = value;
      acceptedPaste = segmentProvenance.any(
        (provenance) => provenance.contains(true),
      );
      acceptedSegmentProvenance = [
        for (final provenance in segmentProvenance) List<bool>.of(provenance),
      ];
      inReview = true;
      reviewFocus = DateInputReviewAction.edit;
      reviewEditor.clear();
      emitReview(
        cycle: DateInputCycle.review,
        opening: true,
        submission: DateInputSubmission(
          value: value,
          isLiteral: false,
          containsPaste: acceptedPaste,
        ),
      );
      return true;
    }

    void adjust(int delta) {
      storeField();
      final name = names[focus];
      final before = segments[focus];
      String? notice;
      final number = segmentNumber(before);
      if (number == null) {
        notice = 'Enter a numeric segment before adjustment.';
      } else {
        final next = number + delta;
        final max = name == 'year'
            ? 9999
            : name == 'month'
            ? 12
            : 31;
        if (next >= 1 && next <= max) {
          final ascii = next.toString().padLeft(before.runes.length, '0');
          final first = before.runes.first;
          final base = first >= 0x30 && first <= 0x39
              ? 0x30
              : dateNativeZero(digits);
          segments[focus] = String.fromCharCodes(
            ascii.runes.map((rune) => rune - 0x30 + base),
          );
          segmentProvenance[focus] = List<bool>.filled(
            segments[focus].characters.length,
            false,
          );
        }
      }
      loadField();
      emitEntry(cycle: DateInputCycle.stageTransition, preStageNotice: notice);
    }

    void moveFocus(int delta, {required bool endsLine}) {
      storeField();
      if (inReviewControl()) {
        focus = delta > 0 ? 0 : 2;
      } else {
        focus = (focus + 4 + delta) % 4;
      }
      loadField();
      emitEntry(
        cycle: endsLine
            ? DateInputCycle.stageTransition
            : DateInputCycle.stageContinuation,
      );
    }

    void returnToEntry() {
      inReview = false;
      validDate = null;
      final splitAgain = acceptedDraft.split('/');
      for (var index = 0; index < 3; index++) {
        segments[index] = index < splitAgain.length ? splitAgain[index] : '';
        final accepted = acceptedSegmentProvenance[index];
        segmentProvenance[index] =
            accepted.length == segments[index].characters.length
            ? List<bool>.of(accepted)
            : List<bool>.filled(segments[index].characters.length, false);
      }
      focus = 0;
      loadField();
      emitEntry(cycle: DateInputCycle.stageContinuation);
    }

    // Opening stage: the stage is presented and the first field editor paints
    // without a preceding editable-line ending.
    emitEntry(cycle: DateInputCycle.stageContinuation);
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<CivilDate>();
      if (event is PromptRejectedInputEvent) {
        if (inReview) {
          emitReview(
            cycle: DateInputCycle.editRefusal,
            validation: event.reason,
          );
        } else {
          emitEntry(
            cycle: DateInputCycle.editRefusal,
            validation: event.reason,
          );
        }
        continue;
      }
      if (event is PromptTextEvent) {
        if (helpVisible) continue;
        final currentEditor = inReview ? reviewEditor : editor;
        if (!inReview && !inReviewControl()) {
          if (event.paste && event.text.contains('/')) {
            emitEntry(
              cycle: DateInputCycle.inEditNotice,
              preStageNotice: 'Paste only one numeric segment at a time.',
            );
            continue;
          }
          if (!event.paste && event.text == '/') {
            final valid =
                segmentNumber(editor.text) != null &&
                editor.text.runes.length <= maxLength() &&
                (names[focus] != 'year' || editor.text.runes.length == 4);
            if (valid && focus < 2) {
              moveFocus(1, endsLine: true);
            } else {
              emitEntry(
                cycle: DateInputCycle.inEditNotice,
                preStageNotice:
                    'Slash cannot skip an incomplete field or submit.',
              );
            }
            continue;
          }
          if (!event.paste && (event.text == '+' || event.text == '-')) {
            adjust(event.text == '+' ? 1 : -1);
            continue;
          }
        }
        final refusal = currentEditor.insert(
          event.text,
          paste: event.paste,
          maxLength: inReview || inReviewControl() ? null : maxLength(),
        );
        if (refusal != null) {
          if (inReview) {
            emitReview(cycle: DateInputCycle.editRefusal, validation: refusal);
          } else {
            emitEntry(cycle: DateInputCycle.editRefusal, validation: refusal);
          }
          continue;
        }
        if (inReview) {
          emitReview(cycle: DateInputCycle.fieldEdit);
        } else {
          emitEntry(cycle: DateInputCycle.fieldEdit);
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        if (!helpVisible) {
          if (inReview) {
            emitReview(cycle: DateInputCycle.fieldEdit);
          } else {
            emitEntry(cycle: DateInputCycle.fieldEdit);
          }
        }
        continue;
      }
      if (event is PromptGestureEvent) {
        final controlB =
            event.key == 'B' &&
            event.modifiers.contains(PromptKeyModifier.control);
        if (controlB && !helpVisible) {
          if (inReview) {
            reviewFocus = reviewFocus == DateInputReviewAction.edit
                ? DateInputReviewAction.submit
                : DateInputReviewAction.edit;
            emitReview(
              cycle: DateInputCycle.fieldEdit,
              postStageNotice:
                  'Review action: ${reviewFocus == DateInputReviewAction.edit ? 'Edit' : 'Submit'}.',
            );
          } else {
            moveFocus(-1, endsLine: true);
          }
          continue;
        }
        if (!helpVisible) {
          if (inReview) {
            emitReview(cycle: DateInputCycle.fieldEdit);
          } else {
            emitEntry(cycle: DateInputCycle.fieldEdit);
          }
        }
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted<CivilDate>();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          if (inReview) {
            emitReview(cycle: DateInputCycle.fieldEdit);
          } else {
            emitEntry(cycle: DateInputCycle.fieldEdit);
          }
          continue;
        }
        if (inReview) {
          returnToEntry();
          continue;
        }
        return Cancelled<CivilDate>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          if (inReview) {
            emitReview(cycle: DateInputCycle.fieldEdit, helpActive: true);
          } else {
            emitEntry(cycle: DateInputCycle.fieldEdit, helpActive: true);
          }
        }
        continue;
      }
      if (helpVisible) continue;

      if (inReview) {
        if (key == PromptSurfaceKey.tab || key == PromptSurfaceKey.backtab) {
          reviewFocus = reviewFocus == DateInputReviewAction.edit
              ? DateInputReviewAction.submit
              : DateInputReviewAction.edit;
          emitReview(
            cycle: DateInputCycle.fieldEdit,
            postStageNotice:
                'Review action: ${reviewFocus == DateInputReviewAction.edit ? 'Edit' : 'Submit'}.',
          );
          continue;
        }
        if (key == PromptSurfaceKey.enter && reviewEditor.text.isEmpty) {
          if (reviewFocus == DateInputReviewAction.submit) {
            emitReview(
              cycle: DateInputCycle.fieldEdit,
              submission: DateInputSubmission(
                value: acceptedDraft,
                isLiteral: false,
                containsPaste: acceptedPaste,
              ),
            );
            return Accepted<CivilDate>(validDate!);
          }
          returnToEntry();
          continue;
        }
        if (key == PromptSurfaceKey.enter) {
          final commanded = _commanded(reviewEditor, const {'/submit'});
          final command = commanded.command;
          if (command == '/cancel') return Cancelled<CivilDate>();
          if (command == '/help') {
            final component = help(linear: true, review: true);
            reviewEditor.clear();
            emitReview(
              cycle: DateInputCycle.fieldEdit,
              helpLines: [
                '$component Exact commands: /submit, /help and /cancel. Quote a command with a backslash; double a leading backslash.',
              ],
            );
            continue;
          }
          if (command == '/submit') {
            emitReview(
              cycle: DateInputCycle.fieldEdit,
              submission: DateInputSubmission(
                value: acceptedDraft,
                isLiteral: false,
                containsPaste: acceptedPaste,
              ),
            );
            return Accepted<CivilDate>(validDate!);
          }
          final submission = DateInputSubmission(
            value: commanded.text,
            isLiteral: commanded.literal,
            containsPaste: reviewEditor.containsPaste,
          );
          reviewEditor.clear();
          emitReview(
            cycle: DateInputCycle.fieldEdit,
            validation: 'Use /submit, or press Escape to return.',
            submission: submission,
          );
          continue;
        }
        reviewEditor.edit(key);
        emitReview(cycle: DateInputCycle.fieldEdit);
        continue;
      }

      if (key == PromptSurfaceKey.enter) {
        if (inReviewControl()) {
          if (editor.text.isEmpty) {
            storeField();
            submitSegments();
          } else {
            // A non-empty generic submission in the review control is discarded
            // and the same control is re-presented, matching the legacy loop.
            editor.clear();
            emitEntry(cycle: DateInputCycle.stageContinuation);
          }
          continue;
        }
        storeField();
        if (focus < 2) {
          focus++;
          loadField();
          emitEntry(cycle: DateInputCycle.stageContinuation);
        } else {
          submitSegments();
        }
        continue;
      }
      if (key == PromptSurfaceKey.tab) {
        moveFocus(1, endsLine: true);
        continue;
      }
      if (key == PromptSurfaceKey.backtab) {
        moveFocus(-1, endsLine: true);
        continue;
      }
      if (key == PromptSurfaceKey.arrowUp ||
          key == PromptSurfaceKey.arrowDown) {
        if (!inReviewControl()) {
          adjust(key == PromptSurfaceKey.arrowUp ? 1 : -1);
        } else {
          emitEntry(cycle: DateInputCycle.fieldEdit);
        }
        continue;
      }
      editor.edit(key);
      emitEntry(cycle: DateInputCycle.fieldEdit);
    }
  }
}
