/// Environment-agnostic Multiline behavior for projection migration.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, or which terminal capabilities were detected. In particular it
/// never parses carriage-return or line-feed bytes: the multiline finish
/// gesture arrives as the logical [PromptSurfaceKey.finish] key and newline
/// insertion arrives as decoded text.
library;

import 'package:characters/characters.dart';

import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

String _normalizeLineEndings(String value) =>
    value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// Immutable Multiline configuration; each invocation creates its own state.
final class ProjectionMultiline {
  ProjectionMultiline(
    this.label, {
    this.initialValue = '',
    this.required = false,
    this.validate,
    this.maxLength,
  }) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (maxLength != null && maxLength! < 0) {
      throw ArgumentError.value(maxLength, 'maxLength');
    }
    if (maxLength != null &&
        _normalizeLineEndings(initialValue).characters.length > maxLength!) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final String initialValue;
  final bool required;
  final String? Function(String)? validate;
  final int? maxLength;

  static const _extraCommands = {
    '/list',
    '/edit',
    '/insert',
    '/remove',
    '/done',
  };

  String? _error(String value) {
    if (required && value.isEmpty) return 'Required: enter a non-empty value.';
    if (maxLength != null && value.characters.length > maxLength!) {
      return 'Maximum $maxLength graphemes.';
    }
    return validate?.call(value);
  }

  /// Current-stage help content. Both forms name the actions that actually
  /// accept or edit lines and keep the limits and caller validation
  /// reviewable, exactly as the migrated component's contract defines them.
  String helpText({required bool linear}) {
    final constraints =
        '${required ? 'A value is required' : 'An empty value is allowed'}${maxLength == null ? '' : '; maximum $maxLength graphemes'}.';
    final validation = validate == null
        ? ''
        : ' Your validator runs when the lines are accepted.';
    if (linear) {
      return 'Help: one line per Enter; /list, /edit, /insert, /remove, /done, /help and /cancel are exact commands. Quote a command with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing. /done accepts the joined lines only after validation. $constraints$validation';
    }
    return 'Help: Enter inserts a newline; Ctrl+J finishes the answer from any action. Tab selects Edit, Finish or Insert tab; Enter activates the selected action. Arrows move between lines; Home/End reach line boundaries; Backspace/Delete erase; identified paste keeps its line breaks and tabs. F1 opens this help; Escape returns to editing or cancels; Ctrl+C interrupts. Finish accepts the joined lines only after validation. $constraints$validation';
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    if (surface.interaction == PromptSurfaceInteraction.rich) {
      return _promptRich(surface);
    }
    return _promptLinear(surface);
  }

  // ------------------------------------------------------------------
  // Rich interaction: one multi-line draft edited in place.
  // ------------------------------------------------------------------

  Future<PromptResult<String>> _promptRich(PromptSurface surface) async {
    var chars = _normalizeLineEndings(initialValue).characters.toList();
    var pos = chars.length;
    var action = 0;
    var help = false;
    var pasted = false;

    void emit({
      List<MultilinePresentationEvent> events = const [],
      bool helpActive = false,
      bool announceAction = false,
      bool presentsView = true,
      List<DisplayText>? helpLines,
      DisplayText? validation,
      MultilineSubmission? submission,
    }) {
      surface.present(
        MultilineProjection(
          label: DisplayText.from(label),
          draft: chars.join(),
          caret: pos,
          length: chars.length,
          events: events,
          help: helpLines,
          helpActive: helpActive,
          action: action,
          announceAction: announceAction,
          presentsView: presentsView,
          validation: validation,
          containsPaste: pasted,
          submission: submission,
        ),
      );
    }

    /// Inserts [text] at the caret, resegmenting the whole draft so input
    /// fragments join the grapheme cluster they complete. Returns a rejection
    /// message when the length budget refuses the insertion.
    String? insertRejection(String text) {
      final before = chars.take(pos).join() + text;
      final candidate = before + chars.skip(pos).join();
      if (maxLength != null && candidate.characters.length > maxLength!) {
        return 'Insertion rejected: character limit is $maxLength graphemes.';
      }
      chars = candidate.characters.toList();
      var offset = 0;
      pos = 0;
      while (pos < chars.length && offset < before.length) {
        offset += chars[pos].length;
        pos++;
      }
      return null;
    }

    /// Validates the current draft for the finish gesture. Returns the
    /// accepted value, or null after presenting the validation failure.
    String? finishValue() {
      final value = chars.join();
      final error = _error(value);
      if (error == null) return value;
      action = 0;
      emit(
        events: [MultilineValidationEvent(error)],
        validation: DisplayText.from(error),
        presentsView: false,
        submission: MultilineSubmission(
          value: value,
          isLiteral: false,
          containsPaste: pasted,
        ),
      );
      return null;
    }

    void acceptIfFinished(String value) {
      emit(
        presentsView: false,
        submission: MultilineSubmission(
          value: value,
          isLiteral: false,
          containsPaste: pasted,
        ),
      );
    }

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<String>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (help) continue;
        help = true;
        emit(
          helpActive: true,
          presentsView: false,
          helpLines: [
            for (final line in helpText(linear: false).split('\n'))
              DisplayText.from(line),
          ],
        );
        continue;
      }
      if (help) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          help = false;
          emit();
        }
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (action != 0) {
          action = 0;
          emit(announceAction: true, presentsView: false);
          continue;
        }
        return Cancelled<String>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.tab) {
        action = (action + 1) % 3;
        emit(announceAction: true, presentsView: false);
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.finish) {
        final value = finishValue();
        if (value != null) {
          acceptIfFinished(value);
          return Accepted<String>(value);
        }
        continue;
      }
      // With an action selected, every key other than the activation
      // newline, the finish chord, Escape and Tab is ignored entirely:
      // no editing and no repaint.
      if (action != 0 &&
          !(event is PromptTextEvent && !event.paste && event.text == '\n')) {
        continue;
      }
      if (event is PromptRejectedInputEvent) {
        emit(events: [MultilinePasteRejectionEvent(event.reason)]);
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        // Unrecognized input still repaints the live frame, exactly as the
        // byte-level loop redrew after keys it did not use.
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (event.paste) {
          final data = _normalizeLineEndings(event.text);
          if (data.runes.any(
            (r) => (r < 32 && r != 9 && r != 10) || r == 127,
          )) {
            emit(
              events: [
                const MultilinePasteRejectionEvent(
                  'Paste rejected: unsupported control character.',
                ),
              ],
            );
            continue;
          }
          final rejection = insertRejection(data);
          if (rejection != null) {
            emit(events: [MultilineInsertionRejectionEvent(rejection)]);
          } else {
            pasted = true;
            emit();
          }
          continue;
        }
        if (event.text == '\n') {
          // The decoded newline key activates the selected action: Finish
          // accepts the answer, Insert tab enters a literal tab, and Edit
          // inserts a line break.
          if (action == 2) {
            final rejection = insertRejection('\t');
            action = 0;
            if (rejection != null) {
              emit(events: [MultilineInsertionRejectionEvent(rejection)]);
            } else {
              emit();
            }
            continue;
          }
          if (action == 1) {
            final value = finishValue();
            if (value != null) {
              acceptIfFinished(value);
              return Accepted<String>(value);
            }
            continue;
          }
        }
        final rejection = insertRejection(event.text);
        if (rejection != null) {
          emit(events: [MultilineInsertionRejectionEvent(rejection)]);
        } else {
          emit();
        }
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.arrowUp ||
          key == PromptSurfaceKey.arrowDown) {
        var start = pos;
        while (start > 0 && chars[start - 1] != '\n') {
          start--;
        }
        final column = pos - start;
        if (key == PromptSurfaceKey.arrowUp && start > 0) {
          final end = start - 1;
          var previous = end;
          while (previous > 0 && chars[previous - 1] != '\n') {
            previous--;
          }
          pos = (previous + column).clamp(previous, end);
        } else if (key == PromptSurfaceKey.arrowDown) {
          var end = pos;
          while (end < chars.length && chars[end] != '\n') {
            end++;
          }
          if (end < chars.length) {
            final next = end + 1;
            var nextEnd = next;
            while (nextEnd < chars.length && chars[nextEnd] != '\n') {
              nextEnd++;
            }
            pos = (next + column).clamp(next, nextEnd);
          }
        }
      } else if (key == PromptSurfaceKey.arrowLeft) {
        if (pos > 0) pos--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (pos < chars.length) pos++;
      } else if (key == PromptSurfaceKey.home) {
        while (pos > 0 && chars[pos - 1] != '\n') {
          pos--;
        }
      } else if (key == PromptSurfaceKey.end) {
        while (pos < chars.length && chars[pos] != '\n') {
          pos++;
        }
      } else if (key == PromptSurfaceKey.backspace) {
        if (pos > 0) {
          chars.removeAt(--pos);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (pos < chars.length) {
          chars.removeAt(pos);
        }
      }
      emit();
    }
  }

  // ------------------------------------------------------------------
  // Linear interaction: lines entered one at a time, with commands.
  // ------------------------------------------------------------------

  Future<PromptResult<String>> _promptLinear(PromptSurface surface) async {
    final lines = initialValue.isEmpty
        ? <String>[]
        : _normalizeLineEndings(initialValue).split('\n');

    // Editor state for the current stage entry.
    var stage = MultilineEditStage.line;
    var chars = <String>[];
    var pos = 0;
    var provenance = <bool>[];
    var synthetic = -1;
    var help = false;
    var pasted = false;

    // Command workflow state: which command is being resolved and, once the
    // line number is known, which line it targets.
    var pendingCommand = '';
    var pendingIndex = 0;

    bool stageHasCommands() =>
        stage == MultilineEditStage.line ||
        stage == MultilineEditStage.lineEdit;

    bool stageMultilinePaste() =>
        stage == MultilineEditStage.line ||
        stage == MultilineEditStage.lineEdit;

    /// The per-entry length budget the current stage enforces, or null when
    /// the stage does not budget entry length.
    int? stageLimit() {
      final limit = maxLength;
      if (limit == null) return null;
      if (stage == MultilineEditStage.line) {
        return (limit -
                (lines.isEmpty ? 0 : lines.join('\n').characters.length + 1))
            .clamp(0, limit);
      }
      if (stage == MultilineEditStage.lineEdit) {
        return (limit -
                (pendingCommand == '/edit'
                    ? lines.join('\n').characters.length -
                          lines[pendingIndex].characters.length
                    : lines.isEmpty
                    ? 0
                    : lines.join('\n').characters.length + 1))
            .clamp(0, limit);
      }
      return null;
    }

    void emit({
      List<MultilinePresentationEvent> events = const [],
      bool helpActive = false,
      List<DisplayText>? helpLines,
      bool presentsView = true,
      DisplayText? validation,
      MultilineSubmission? submission,
    }) {
      surface.present(
        MultilineProjection(
          label: DisplayText.from(label),
          draft: chars.join(),
          caret: pos,
          length: chars.length,
          stage: stage,
          events: events,
          help: helpLines,
          helpActive: helpActive,
          presentsView: presentsView,
          validation: validation,
          containsPaste: pasted || provenance.contains(true),
          submission: submission,
        ),
      );
    }

    /// Resets the editor for the current stage with [initial] content and
    /// presents the opening view of the fresh entry. Command-shaped initial
    /// content gains a synthetic backslash so it cannot run as a command.
    void resetEditor(
      String initial, {
      List<MultilinePresentationEvent> events = const [],
      DisplayText? validation,
      MultilineSubmission? submission,
    }) {
      chars = initial.characters.toList();
      pos = chars.length;
      provenance = List<bool>.filled(chars.length, false, growable: true);
      synthetic = -1;
      if (stageHasCommands() &&
          (initial == '/cancel' ||
              initial == '/help' ||
              _extraCommands.contains(initial) ||
              initial.startsWith('\\'))) {
        chars.insert(0, '\\');
        provenance.insert(0, false);
        pos++;
        synthetic = 0;
      }
      emit(events: events, validation: validation, submission: submission);
    }

    /// The insertion path shared by typing and paste, with grapheme
    /// resegmentation and synthetic-prefix/provenance tracking. Returns a
    /// rejection message, or null when the draft changed.
    String? insertRejection(String data, bool isPaste) {
      final candidate = chars.take(pos).join() + data + chars.skip(pos).join();
      final count = candidate.characters.length - (synthetic >= 0 ? 1 : 0);
      final limit = stageLimit();
      final commandPrefix =
          !isPaste &&
          stageHasCommands() &&
          ({'/help', '/cancel', ..._extraCommands}).any(
            (command) =>
                command.startsWith(candidate) ||
                ('\\$command').startsWith(candidate),
          );
      if (limit != null && count > limit && !commandPrefix) {
        return 'Insertion rejected: character limit is $limit graphemes.';
      }
      final added = data.characters.toList();
      chars.insertAll(pos, added);
      if (synthetic >= pos) synthetic += added.length;
      provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final syntheticOffset = synthetic < 0
          ? -1
          : chars.take(synthetic).join().length;
      final flags = <bool>[];
      for (var i = 0; i < chars.length; i++) {
        flags.addAll(List<bool>.filled(chars[i].length, provenance[i]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      synthetic = -1;
      for (var i = 0; i < chars.length; i++) {
        final end = offset + chars[i].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = i + 1;
        if (syntheticOffset >= offset && syntheticOffset < end) synthetic = i;
        offset = end;
      }
      return null;
    }

    resetEditor('');
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<String>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (help) continue;
        help = true;
        emit(
          helpActive: true,
          presentsView: false,
          helpLines: [
            DisplayText.from(_f1HelpForStage(stageHasCommands(), stageLimit())),
          ],
        );
        continue;
      }
      if (help) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          help = false;
          emit();
        }
        continue;
      }
      if (event is PromptRejectedInputEvent) {
        emit(events: [MultilinePasteRejectionEvent(event.reason)]);
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        return Cancelled<String>();
      }
      if (event is PromptTextEvent) {
        if (event.paste) {
          var data = event.text;
          final multilinePaste = stageMultilinePaste();
          if (multilinePaste) {
            data = _normalizeLineEndings(data);
          }
          if (data.runes.any(
            (r) =>
                (r < 32 && !(multilinePaste && (r == 9 || r == 10))) ||
                r == 127,
          )) {
            emit(
              events: [
                const MultilinePasteRejectionEvent(
                  'Paste rejected: single-line printable text only.',
                ),
              ],
            );
            continue;
          }
          final rejection = insertRejection(data, true);
          if (rejection != null) {
            emit(events: [MultilineInsertionRejectionEvent(rejection)]);
          } else {
            pasted = true;
            emit();
          }
          continue;
        }
        final rejection = insertRejection(event.text, false);
        if (rejection != null) {
          emit(events: [MultilineInsertionRejectionEvent(rejection)]);
        } else {
          emit();
        }
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.enter) {
        var text = chars.join();
        var literal =
            synthetic >= 0 ||
            provenance.contains(true) ||
            text.startsWith(r'\\') ||
            (text.startsWith(r'\') &&
                {
                  '/cancel',
                  '/help',
                  if (stageHasCommands()) ..._extraCommands,
                }.contains(text.substring(1)));
        if (synthetic >= 0) {
          final answer = chars.toList();
          answer[synthetic] = answer[synthetic].substring(1);
          text = answer.join();
        } else if (!provenance.contains(true)) {
          if (text == '/help') {
            final componentHelp = stageHasCommands()
                ? '${helpText(linear: true)} Exact commands: ${_extraCommands.join(', ')}, /help and /cancel. Quote a command with a backslash; double a leading backslash.'
                : _nestedLinearHelp();
            if (stageHasCommands()) {
              chars.clear();
              provenance.clear();
              pos = 0;
              synthetic = -1;
            }
            emit(
              events: [MultilineLinearHelpEvent(componentHelp)],
              helpLines: [DisplayText.from(componentHelp)],
            );
            continue;
          }
          if (text == '/cancel') return Cancelled<String>();
          if (stageHasCommands() && _extraCommands.contains(text)) {
            if (stage == MultilineEditStage.lineEdit) {
              // A command entered where replacement line content was expected
              // never runs: the workflow refuses it and the line survives.
              stage = MultilineEditStage.line;
              resetEditor('', events: [const MultilineQuoteCommandsEvent()]);
              continue;
            }
            final command = text;
            if (command == '/done') {
              final value = lines.join('\n');
              final error = _error(value);
              if (error == null) {
                emit(
                  presentsView: false,
                  submission: MultilineSubmission(
                    value: value,
                    isLiteral: false,
                    containsPaste: pasted,
                  ),
                );
                return Accepted<String>(value);
              }
              stage = MultilineEditStage.line;
              resetEditor(
                '',
                events: [MultilineValidationEvent(error)],
                validation: DisplayText.from(error),
                submission: MultilineSubmission(
                  value: value,
                  isLiteral: false,
                  containsPaste: pasted,
                ),
              );
              continue;
            }
            if (command == '/list') {
              stage = MultilineEditStage.line;
              resetEditor(
                '',
                events: [
                  for (var i = 0; i < lines.length; i++)
                    MultilineListEntryEvent(
                      i + 1,
                      lines[i],
                      closes: i == lines.length - 1,
                    ),
                ],
              );
              continue;
            }
            // /edit, /insert and /remove first need a line number.
            pendingCommand = command;
            stage = MultilineEditStage.lineNumber;
            resetEditor('', events: [const MultilineLineNumberPromptEvent()]);
            continue;
          }
          if (text.startsWith(r'\\') ||
              (text.startsWith(r'\') &&
                  ({
                    '/cancel',
                    '/help',
                    if (stageHasCommands()) ..._extraCommands,
                  }).contains(text.substring(1)))) {
            text = text.substring(1);
          }
        }
        final limit = stageLimit();
        if (limit != null && text.characters.length > limit) {
          emit(
            events: [
              MultilineValueRejectionEvent(
                'Value rejected: character limit is $limit graphemes.',
              ),
            ],
            presentsView: false,
          );
          continue;
        }
        // The entry is accepted; resolve it by workflow stage.
        final submission = MultilineSubmission(
          value: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
        );
        switch (stage) {
          case MultilineEditStage.line:
            lines.addAll(text.split('\n'));
            stage = MultilineEditStage.line;
            resetEditor('', submission: submission);
            continue;
          case MultilineEditStage.lineNumber:
            final index = (int.tryParse(text) ?? 0) - 1;
            if (index < 0 ||
                index >= lines.length + (pendingCommand == '/insert' ? 1 : 0)) {
              stage = MultilineEditStage.line;
              resetEditor(
                '',
                events: [const MultilineInvalidLineNumberEvent()],
                submission: submission,
              );
              continue;
            }
            pendingIndex = index;
            if (pendingCommand == '/remove') {
              stage = MultilineEditStage.removeConfirmation;
              resetEditor(
                '',
                events: [MultilineRemoveConfirmationEvent(index + 1)],
                submission: submission,
              );
              continue;
            }
            stage = MultilineEditStage.lineEdit;
            resetEditor(
              pendingCommand == '/edit' ? lines[index] : '',
              events: [const MultilineEditLinePromptEvent()],
              submission: submission,
            );
            continue;
          case MultilineEditStage.removeConfirmation:
            if (text == 'y') lines.removeAt(pendingIndex);
            stage = MultilineEditStage.line;
            resetEditor('', submission: submission);
            continue;
          case MultilineEditStage.lineEdit:
            if (pendingCommand == '/edit') lines.removeAt(pendingIndex);
            lines.insertAll(pendingIndex, text.split('\n'));
            stage = MultilineEditStage.line;
            resetEditor('', submission: submission);
            continue;
        }
      }
      if (key == PromptSurfaceKey.arrowLeft) {
        if (pos > 0) pos--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (pos < chars.length) pos++;
      } else if (key == PromptSurfaceKey.home) {
        pos = 0;
      } else if (key == PromptSurfaceKey.end) {
        pos = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (pos > 0) {
          pos--;
          chars.removeAt(pos);
          provenance.removeAt(pos);
          if (pos == synthetic) {
            synthetic = -1;
          } else if (pos < synthetic) {
            synthetic--;
          }
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (pos < chars.length) {
          chars.removeAt(pos);
          provenance.removeAt(pos);
          if (pos == synthetic) {
            synthetic = -1;
          } else if (pos < synthetic) {
            synthetic--;
          }
        }
      }
      emit();
    }
  }

  /// The F1 help content for one linear stage. Linear entry presents the
  /// generic single-line editing help against the stage's remaining length
  /// budget; the multiline command workflow itself is described by the
  /// `/help` command rather than the F1 gesture.
  String _f1HelpForStage(bool commands, int? limit) {
    const controls =
        'Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. Escape dismisses help or cancels; Ctrl+C interrupts.';
    final constraints =
        'An empty value is allowed${limit == null ? '' : '; maximum $limit graphemes'}.';
    return 'Help: $controls Validation: $constraints';
  }

  /// The generic single-line linear help the nested line-number and
  /// confirmation entries present for `/help`: those stages have no command
  /// workflow of their own.
  static String _nestedLinearHelp() {
    const controls =
        r'Enter text to submit. Exact /help and /cancel are commands. Use \/help or \/cancel for literal commands; double a leading backslash to enter one. Identified paste is literal; unframed paste cannot be distinguished from typing.';
    const constraints = 'An empty value is allowed.';
    return 'Help: $controls Validation: $constraints';
  }
}
