/// Environment-agnostic composable line-editing behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, or which terminal capabilities were detected.
library;

import 'package:characters/characters.dart';

import 'presentation.dart';
import 'prompt_surface.dart';

/// How one composed line-editing invocation ended.
enum ProjectionLineEditAction {
  /// Enter submitted answer text to the invoking component.
  submit,

  /// Enter named one of the invoking component's exact commands.
  command,

  /// A component-specific interception finished the invocation.
  custom,

  cancel,
  interrupt,
  inputEnded,
}

/// The behavior result of one composed line-editing invocation.
///
/// Commands are behavior results rather than renderer state: only behavior
/// knows which exact strings are component controls, how paste provenance
/// protects literal text, and whether an interception is a workflow action.
final class ProjectionLineEditResult {
  const ProjectionLineEditResult._(
    this.action,
    this.value, {
    this.isLiteral = false,
    this.containsPaste = false,
    this.customAction,
  });

  final ProjectionLineEditAction action;
  final String value;
  final bool isLiteral;
  final bool containsPaste;

  /// The component-specific action when [action] is
  /// [ProjectionLineEditAction.custom].
  final String? customAction;
}

/// How component behavior intercepts one decoded input event in a composed
/// line editor.
final class ProjectionLineEditInterception {
  const ProjectionLineEditInterception._(this.customAction);

  /// The event was consumed; editing resumes after the current view is
  /// presented.
  const ProjectionLineEditInterception.handled() : this._(null);

  /// The event ends this editing invocation with a component-specific action.
  const ProjectionLineEditInterception.finish(String action) : this._(action);

  /// Null means handled-and-continue; non-null is the custom finish action.
  final String? customAction;
}

/// Decoded-event interception hook for composed line editing. The draft is
/// supplied as task state; the event has already been decoded and carries no
/// terminal byte-sequence meaning.
typedef ProjectionLineEditInterceptor =
    ProjectionLineEditInterception? Function(
      PromptInputEvent event,
      String draft,
    );

/// Immutable label-less-capable line editor configuration; each invocation creates its own state.
final class ProjectionLineEditor {
  ProjectionLineEditor(
    this.label, {
    this.initialValue = '',
    this.required = false,
    this.validate,
    this.maxLength,
    this.preview,
    List<String> supplementaryHelp = const [],
    Set<String> extraCommands = const {},
    this.clearHelpCommand,
    this.allowCommandPrefixes = false,
    this.exemptCommandsFromLimit = false,
    this.richHelp,
    this.linearHelp,
    this.intercept,
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp),
       extraCommands = Set.unmodifiable(extraCommands) {
    if ((label.isNotEmpty && label.trim().isEmpty) ||
        label.runes.any((c) => c < 32 || c == 127)) {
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

  /// The live preview interpretation of the current draft, when the
  /// component contract includes one. This is pure task logic: rows and the
  /// unavailable fact, never terminal facts.
  final TextInputPreview Function(String draft)? preview;
  final List<String> supplementaryHelp;

  /// Additional exact linear commands this composed editor reports as
  /// behavior results instead of answer submissions.
  final Set<String> extraCommands;

  /// Whether exact `/help` input is cleared after transcript help. Null keeps
  /// the interaction default: screen-reader interaction clears the command;
  /// other interaction forms retain it unless extra commands exist.
  final bool? clearHelpCommand;

  /// Whether partially typed commands may exceed the answer length limit.
  final bool allowCommandPrefixes;

  /// Whether commands are exempt from the insertion length limit in linear
  /// interaction even when [extraCommands] is empty.
  final bool exemptCommandsFromLimit;

  /// Dynamic rich/modal component help, evaluated when help is requested.
  final String Function()? richHelp;

  /// Dynamic linear transcript component help, evaluated at `/help` time.
  final String Function()? linearHelp;

  /// Component-specific decoded-event interception, before ordinary editing.
  final ProjectionLineEditInterceptor? intercept;

  Future<ProjectionLineEditResult> edit(PromptSurface surface) async {
    var chars = initialValue.characters.toList();
    var caret = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var synthetic = -1;
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    if (linear &&
        (initialValue == '/cancel' ||
            initialValue == '/help' ||
            extraCommands.contains(initialValue) ||
            initialValue.startsWith(r'\'))) {
      chars.insert(0, r'\');
      provenance.insert(0, false);
      caret++;
      synthetic = 0;
    }
    var helpVisible = false;
    var helpTranscriptPending = false;
    String? validation;
    // Whether this projection answers an event the pre-migration linear
    // editor answered with its change callback: initialization, validation
    // failure re-entry and every key that reaches the bottom of the editing
    // loop — text, caret movement and unrecognised keys alike. Help gestures,
    // the linear help command, the length limit rejection and the control
    // paste rejection left the loop before the callback, and the accepted
    // submission never returns to it.
    var loopBottom = true;
    final effectiveClearHelp =
        clearHelpCommand ??
        surface.interaction == PromptSurfaceInteraction.screenReader;
    final effectiveCommandPrefixes =
        allowCommandPrefixes ||
        surface.interaction == PromptSurfaceInteraction.screenReader;

    String genericHelp({required bool linearControls}) {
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

    String helpText({required bool linearControls}) {
      if (!linearControls) {
        return richHelp?.call() ?? genericHelp(linearControls: false);
      }
      final componentHelp = linearHelp?.call();
      if (componentHelp != null) {
        return extraCommands.isEmpty
            ? componentHelp
            : '$componentHelp Exact commands: ${extraCommands.join(', ')}, /help and /cancel. Quote a command with a backslash; double a leading backslash.';
      }
      if (extraCommands.isNotEmpty) {
        return 'Help: ${extraCommands.join(', ')}, /help and /cancel are exact commands. Quote a command with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing.';
      }
      return genericHelp(linearControls: true);
    }

    void emit([TextInputSubmission? submission, bool endEntry = false]) {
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
          preview: preview?.call(chars.join()),
          previewFresh: loopBottom,
          entryEnd: endEntry,
        ),
      );
      loopBottom = false;
      // Validation and rejection messages are events in the pre-migration
      // editor — written once for the key that produced them — never state
      // re-written for later keystrokes.
      validation = null;
      if (!helpVisible) helpTranscriptPending = false;
    }

    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
        return;
      }
      final candidate =
          chars.take(caret).join() + text + chars.skip(caret).join();
      final count = candidate.characters.length - (synthetic >= 0 ? 1 : 0);
      final commands = {'/help', '/cancel', ...extraCommands};
      final commandPrefix =
          !paste &&
          linear &&
          (exemptCommandsFromLimit ||
              extraCommands.isNotEmpty ||
              effectiveCommandPrefixes) &&
          commands.any(
            (command) =>
                command.startsWith(candidate) ||
                (r'\' + command).startsWith(candidate),
          );
      if (maxLength != null && count > maxLength! && !commandPrefix) {
        validation =
            'Insertion rejected: character limit is $maxLength graphemes.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(caret, added);
      if (synthetic >= caret) synthetic += added.length;
      provenance.insertAll(caret, List<bool>.filled(added.length, paste));
      caret += added.length;

      // Input arrives in code-point fragments, while editing is defined over
      // grapheme clusters. Re-split the whole draft after insertion so a
      // modifier or combining mark joins the cluster it completes; preserve
      // the logical caret, synthetic command quote and paste provenance
      // across that resegmentation.
      final caretOffset = chars.take(caret).join().length;
      final syntheticOffset = synthetic < 0
          ? -1
          : chars.take(synthetic).join().length;
      final flags = <bool>[];
      for (var index = 0; index < chars.length; index++) {
        flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      caret = 0;
      synthetic = -1;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) caret = index + 1;
        if (syntheticOffset >= offset && syntheticOffset < end) {
          synthetic = index;
        }
        offset = end;
      }
      validation = null;
    }

    void clearEntry() {
      chars.clear();
      provenance.clear();
      caret = 0;
      synthetic = -1;
    }

    ProjectionLineEditResult finish(
      ProjectionLineEditAction action, [
      String value = '',
      bool literal = false,
      String? customAction,
    ]) => ProjectionLineEditResult._(
      action,
      value,
      isLiteral: literal,
      containsPaste: provenance.contains(true),
      customAction: customAction,
    );

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) {
        return finish(ProjectionLineEditAction.inputEnded);
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return finish(ProjectionLineEditAction.interrupt);
      }

      if (!helpVisible && intercept != null) {
        final interception = intercept!(event, chars.join());
        if (interception != null) {
          final action = interception.customAction;
          if (action == null) {
            loopBottom = true;
            emit();
            continue;
          }
          return finish(
            ProjectionLineEditAction.custom,
            chars.join(),
            false,
            action,
          );
        }
      }

      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          final controlPasteRejected =
              event.paste &&
              event.text.runes.any((rune) => rune < 32 || rune == 127);
          insert(event.text, event.paste);
          // The control paste rejection left the legacy loop before the
          // change callback; every other text event reached its bottom.
          loopBottom = !controlPasteRejected;
          emit();
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        loopBottom = true;
        emit();
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return finish(ProjectionLineEditAction.cancel);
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
        var literal =
            synthetic >= 0 ||
            provenance.contains(true) ||
            (linear &&
                (text.startsWith(r'\\') ||
                    (text.startsWith(r'\') &&
                        {
                          '/cancel',
                          '/help',
                          ...extraCommands,
                        }.contains(text.substring(1)))));
        if (synthetic >= 0) {
          final answer = chars.toList();
          answer[synthetic] = answer[synthetic].substring(1);
          text = answer.join();
        } else if (linear && !provenance.contains(true)) {
          if (text == '/help') {
            validation = null;
            if (effectiveClearHelp || extraCommands.isNotEmpty) clearEntry();
            helpTranscriptPending = true;
            emit(null, true);
            emit();
            continue;
          }
          if (text == '/cancel') {
            emit(null, true);
            return finish(ProjectionLineEditAction.cancel);
          }
          if (extraCommands.contains(text)) {
            emit(null, true);
            return finish(ProjectionLineEditAction.command, text, false, text);
          }
          if (text.startsWith(r'\\') ||
              (text.startsWith(r'\') &&
                  ({
                    '/cancel',
                    '/help',
                    ...extraCommands,
                  }).contains(text.substring(1)))) {
            text = text.substring(1);
          }
        }
        if (maxLength != null && text.characters.length > maxLength!) {
          validation =
              'Value rejected: character limit is $maxLength graphemes.';
          helpVisible = false;
          emit(null, true);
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
          loopBottom = true;
          emit(submission, true);
          continue;
        }
        emit(submission, true);
        return finish(ProjectionLineEditAction.submit, text, literal);
      }

      if (key == PromptSurfaceKey.arrowLeft) {
        if (caret > 0) caret--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (caret < chars.length) caret++;
      } else if (key == PromptSurfaceKey.home) {
        caret = 0;
      } else if (key == PromptSurfaceKey.end) {
        caret = chars.length;
      } else if (key == PromptSurfaceKey.backspace ||
          key == PromptSurfaceKey.backspaceDelete) {
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
          provenance.removeAt(caret);
          if (caret == synthetic) {
            synthetic = -1;
          } else if (caret < synthetic) {
            synthetic--;
          }
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (caret < chars.length) {
          chars.removeAt(caret);
          provenance.removeAt(caret);
          if (caret == synthetic) {
            synthetic = -1;
          } else if (caret < synthetic) {
            synthetic--;
          }
        }
      } else {
        // Keys this component does not use — vertical navigation, paging,
        // tab, insert, the multiline finish chord — are ignored input: they
        // neither edit the draft nor clear a validation message. They still
        // reached the bottom of the pre-migration editing loop.
        loopBottom = true;
        emit();
        continue;
      }
      validation = null;
      loopBottom = true;
      emit();
    }
  }
}
