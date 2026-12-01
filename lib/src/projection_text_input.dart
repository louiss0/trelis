/// Environment-agnostic TextInput behavior for the projection vertical slice.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, or which terminal capabilities were detected.
library;

import 'package:characters/characters.dart';

import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable TextInput configuration; each invocation creates its own state.
final class ProjectionTextInput {
  ProjectionTextInput(
    this.label, {
    this.initialValue = '',
    this.required = false,
    this.validate,
    this.maxLength,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (maxLength != null && maxLength! < 0) {
      throw ArgumentError.value(maxLength, 'maxLength');
    }
    if (initialValue.runes.any((c) => c < 32 || c == 127) ||
        (maxLength != null && initialValue.characters.length > maxLength!)) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final String initialValue;
  final bool required;
  final String? Function(String)? validate;
  final int? maxLength;
  final List<String> supplementaryHelp;

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    var chars = initialValue.characters.toList();
    var caret = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var helpVisible = false;
    var helpTranscriptPending = false;
    String? validation;

    String helpText({required bool linearControls}) {
      final constraints =
          '${required ? 'A value is required' : 'An empty value is allowed'}${maxLength == null ? '' : '; maximum $maxLength graphemes'}.';
      final controls = linearControls
          ? r'Enter text to submit. Exact /help and /cancel are commands. Use \/help or \/cancel for literal commands; double a leading backslash to enter one. Identified paste is literal; unframed paste cannot be distinguished from typing.'
          : 'Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. Escape dismisses help or cancels; Ctrl+C interrupts.';
      return [
        'Help: $controls Validation: $constraints',
        ...supplementaryHelp,
      ].join('\n');
    }

    void emit([TextInputSubmission? submission]) {
      surface.present(
        TextInputProjection(
          label: DisplayText.from(label),
          editable: TextInputEditableRegion(
            beforeCaret: DisplayText.from(chars.take(caret).join()),
            afterCaret: DisplayText.from(chars.skip(caret).join()),
          ),
          caret: caret,
          length: chars.length,
          validation: validation == null ? null : DisplayText.from(validation!),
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
    }

    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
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
      if (maxLength != null &&
          candidate.characters.length > maxLength! &&
          !commandPrefix) {
        validation =
            'Insertion rejected: character limit is $maxLength graphemes.';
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
      validation = null;
    }

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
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
        emit();
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted<String>();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled<String>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          validation = null;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;

      if (key == PromptSurfaceKey.enter) {
        validation = null;
        var text = chars.join();
        var literal = provenance.contains(true);
        if (surface.interaction != PromptSurfaceInteraction.rich &&
            !provenance.contains(true)) {
          if (text == '/cancel') return Cancelled<String>();
          if (text == '/help') {
            validation = null;
            helpTranscriptPending = true;
            emit();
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
        if (maxLength != null && text.characters.length > maxLength!) {
          validation =
              'Value rejected: character limit is $maxLength graphemes.';
          helpVisible = false;
          emit();
          continue;
        }
        final submission = TextInputSubmission(
          value: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
        );
        final message = required && text.isEmpty
            ? 'Required: enter a non-empty value and submit again.'
            : validate?.call(text);
        if (message != null) {
          validation = message;
          helpVisible = false;
          emit(submission);
          continue;
        }
        emit(submission);
        return Accepted<String>(text);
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
        // neither edit the draft nor clear a validation message.
        emit();
        continue;
      }
      validation = null;
      emit();
    }
  }
}
