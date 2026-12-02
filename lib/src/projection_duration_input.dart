/// Environment-agnostic DurationInput behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable duration projections. It does not know how input was acquired,
/// how output is written, or which terminal capabilities were detected.
library;

import 'package:characters/characters.dart';

import 'duration_value.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable DurationInput configuration; each invocation creates its own
/// editing state.
final class ProjectionDurationInput {
  ProjectionDurationInput(
    this.label, {
    required this.durationMode,
    this.signed = false,
    this.allowZero = true,
    this.minimumMicroseconds,
    this.initialValue,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (durationMode == DurationInputMode.calendarRelative &&
        minimumMicroseconds != null) {
      throw ArgumentError('Calendar periods do not have an elapsed minimum.');
    }
    if (initialValue != null && parse(initialValue!) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final DurationInputMode durationMode;
  final bool signed;
  final bool allowZero;
  final int? minimumMicroseconds;
  final String? initialValue;
  final List<String> supplementaryHelp;

  static const _maxLength = 1024;

  /// The full presented label: the task label plus the format cue.
  String get presentedLabel {
    final cue = durationMode == DurationInputMode.elapsed
        ? 'elapsed duration; units w d h m s ms us${signed ? '; one global sign allowed' : ''}'
        : 'calendar-relative duration; whole y mo w d plus elapsed h m s ms us; period is unapplied${signed ? '; one global sign allowed' : ''}';
    return '$label ($cue).';
  }

  /// The duration-format supplementary help line prepended to application
  /// supplementary help.
  String get formatHelp {
    final description = durationMode == DurationInputMode.elapsed
        ? 'elapsed; units w d h m s ms us; d is 24 hours, w is 7 days; minimum ${minimumMicroseconds?.toString() ?? (signed ? "none" : "0")} microseconds'
        : 'calendar-relative; whole y mo w d and elapsed h m s ms us; unapplied period';
    return 'Duration format: $description; ${signed ? 'one global sign is allowed' : 'amounts are nonnegative'}; ${allowZero ? 'zero is allowed unless below the minimum' : 'zero is forbidden'}. Use ASCII amounts, optional dot fractions where exact, and space-separated case-sensitive tokens; fractions must convert exactly to integer microseconds, with maximum magnitude 9223372036854775807. Calendar periods are unapplied and do not imply an elapsed total.';
  }

  DurationValue? parse(String text) => parseDurationValue(
    text,
    durationMode: durationMode,
    signed: signed,
    allowZero: allowZero,
    minimumMicroseconds: minimumMicroseconds,
  );

  ({String text, bool unavailable}) interpretation(String draft) =>
      durationInterpretation(
        draft,
        durationMode: durationMode,
        signed: signed,
        allowZero: allowZero,
        minimumMicroseconds: minimumMicroseconds,
      );

  Future<PromptResult<DurationValue>> prompt(PromptSurface surface) async {
    var chars = (initialValue ?? '').characters.toList();
    var caret = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var helpVisible = false;
    var helpTranscriptPending = false;
    String? validation;
    String? notice;
    // Whether the current cycle commits the draft interpretation to a linear
    // transcript: every editing cycle except paste-rejection, help and
    // dismissal-continuation cycles.
    var writeInterpretation = true;

    String helpText({required bool linearControls}) {
      const constraints =
          'A value is required; maximum $_maxLength graphemes.';
      final controls = linearControls
          ? r'Enter text to submit. Exact /help and /cancel are commands. Use \/help or \/cancel for literal commands; double a leading backslash to enter one. Identified paste is literal; unframed paste cannot be distinguished from typing.'
          : 'Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. Escape dismisses help or cancels; Ctrl+C interrupts.';
      return [
        'Help: $controls Validation: $constraints',
        formatHelp,
        ...supplementaryHelp,
      ].join('\n');
    }

    void emit([DurationInputSubmission? submission]) {
      final current = interpretation(chars.join());
      surface.present(
        DurationInputProjection(
          label: DisplayText.from(presentedLabel),
          editable: TextInputEditableRegion(
            beforeCaret: DisplayText.from(chars.take(caret).join()),
            afterCaret: DisplayText.from(chars.skip(caret).join()),
          ),
          caret: caret,
          length: chars.length,
          interpretation: current.text,
          interpretationUnavailable: current.unavailable,
          interpretationInTranscript: writeInterpretation,
          validation: validation == null
              ? null
              : DisplayText.from(validation!),
          notice: notice == null ? null : DisplayText.from(notice!),
          help: helpVisible || helpTranscriptPending
              ? [
                  for (final line in helpText(
                    linearControls: helpTranscriptPending && !helpVisible,
                  ).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          containsPaste: provenance.contains(true),
          submission: submission,
        ),
      );
      if (!helpVisible) helpTranscriptPending = false;
      validation = null;
      notice = null;
      writeInterpretation = true;
    }

    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        notice = 'Paste rejected: single-line printable text only.';
        // A control-character paste rejection ends the editing cycle before
        // the change interpretation is committed.
        writeInterpretation = false;
        return;
      }
      final candidate =
          chars.take(caret).join() + text + chars.skip(caret).join();
      final commandPrefix =
          !paste &&
          surface.interaction != PromptSurfaceInteraction.rich &&
          {
            '/help',
            '/cancel',
            r'\/help',
            r'\/cancel',
          }.any((command) => command.startsWith(candidate));
      if (candidate.characters.length > _maxLength && !commandPrefix) {
        notice =
            'Insertion rejected: character limit is $_maxLength graphemes.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(caret, added);
      provenance.insertAll(caret, List<bool>.filled(added.length, paste));
      caret += added.length;

      // Input arrives in code-point fragments, while editing is defined over
      // grapheme clusters. Re-split the whole draft after insertion so a
      // modifier or combining mark joins the cluster it completes; preserve
      // the logical caret and paste provenance across that resegmentation.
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
      if (event is PromptInputEndedEvent) return InputEnded<DurationValue>();
      if (event is PromptRejectedInputEvent) {
        notice = event.reason;
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          insert(event.text, event.paste);
        }
        emit();
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit();
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) {
        return Interrupted<DurationValue>();
      }
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          writeInterpretation = false;
          emit();
          continue;
        }
        return Cancelled<DurationValue>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          validation = null;
          notice = null;
          writeInterpretation = false;
          emit();
        }
        continue;
      }
      if (helpVisible) {
        emit();
        continue;
      }

      if (key == PromptSurfaceKey.enter) {
        var text = chars.join();
        var literal = provenance.contains(true);
        if (surface.interaction != PromptSurfaceInteraction.rich &&
            !provenance.contains(true)) {
          if (text == '/cancel') return Cancelled<DurationValue>();
          if (text == '/help') {
            helpTranscriptPending = true;
            writeInterpretation = false;
            emit();
            writeInterpretation = false;
            emit();
            continue;
          }
          if (text.startsWith(r'\')) {
            final unquoted = text.substring(1);
            if (unquoted == '/help' ||
                unquoted == '/cancel' ||
                unquoted.startsWith(r'\')) {
              text = unquoted;
              literal = true;
            }
          }
        }
        if (text.characters.length > _maxLength) {
          notice = 'Value rejected: character limit is $_maxLength graphemes.';
          emit();
          continue;
        }
        final submission = DurationInputSubmission(
          value: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
        );
        final message = text.isEmpty
            ? 'Required: enter a non-empty value and submit again.'
            : parse(text) == null
            ? 'Invalid duration: use unique case-sensitive unit tokens and exact microseconds within bounds.'
            : null;
        if (message != null) {
          validation = message;
          emit(submission);
          continue;
        }
        emit(submission);
        return Accepted<DurationValue>(parse(text)!);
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
        // Keys this component does not use — vertical navigation, paging,
        // tab, insert, the multiline finish chord — are ignored input: they
        // neither edit the draft nor clear a refusal.
        emit();
        continue;
      }
      emit();
    }
  }
}
