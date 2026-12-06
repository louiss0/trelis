/// Environment-agnostic Password/secret-entry behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable disclosure-safe projections. It does not know how input was
/// acquired, how output is written, or which terminal capabilities were
/// detected. The raw secret, its undisclosed length and caret, and its paste
/// provenance never cross the projection boundary.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable secret-entry configuration; each invocation creates its own
/// runtime state.
final class ProjectionSecretInput {
  ProjectionSecretInput(
    this.label, {
    this.initialValue = '',
    this.mask = false,
    this.required = false,
    this.validate,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError('Invalid secret prefill.');
    }
  }

  final String label;
  final String initialValue;
  final bool mask;
  final bool required;
  final String? Function(String)? validate;

  /// Application-supplied supplementary guidance. The secret contract keeps
  /// its fixed safe help text: supplementary lines are retained as immutable
  /// configuration for contract compatibility and are intentionally not
  /// presented, exactly as the pre-migration component never presented them
  /// for secret entry.
  final List<String> supplementaryHelp;

  static final _entryHelp = const HelpMenu(
    title: 'Password — Entry',
    warnings: [
      'Secret input stays hidden.',
      'Typed /help and /cancel are treated as secret text; use F1 for help.',
    ],
    shortcuts: [
      HelpEntry('Enter', 'Open Password actions (submit, clear, help, cancel)'),
      HelpEntry('Left/Right', 'Move caret'),
      HelpEntry('Home/End', 'Jump to line start / end'),
      HelpEntry('Backspace/Delete', 'Erase character'),
      HelpEntry('F1', 'Open help'),
      HelpEntry('Escape', 'Dismiss help or cancel'),
      HelpEntry('Ctrl+C', 'Interrupt'),
    ],
  ).render();
  static final _actionHelp = const HelpMenu(
    title: 'Password — Actions',
    warnings: ['Secret input stays hidden.'],
    commandsHeading: 'Actions',
    commands: [
      HelpEntry('submit', 'Validate and accept'),
      HelpEntry('clear', 'Clear secret and start empty'),
      HelpEntry('help', 'Show action guidance'),
      HelpEntry('cancel', 'End the prompt'),
    ],
    shortcuts: [
      HelpEntry('Escape', 'Dismiss help or reopen the secret'),
      HelpEntry('F1', 'Open help'),
      HelpEntry('Ctrl+C', 'Interrupt'),
    ],
  ).render();
  static const _actionGuidance =
      'Submit validates; clear starts empty; cancel ends the prompt; Escape reopens the secret.';
  static const _validationFailure =
      'Secret does not satisfy the requirements. Press Escape to correct it or clear to start empty.';
  static const _actionWarning = 'Choose one of the listed actions.';

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    // The secret draft. Editing is defined over grapheme clusters; the caret
    // is a cluster index. Neither value nor caret ever enters a projection.
    var chars = initialValue.characters.toList();
    var caret = chars.length;
    // The action-route draft, edited with the same hidden semantics.
    var actionChars = <String>[];
    var actionCaret = 0;
    var phase = SecretInputPhase.entry;
    var helpVisible = false;

    void emit({
      bool echoSecret = false,
      bool actionPrompt = false,
      SecretInputNotice? notice,
      SecretInputSubmission? submission,
    }) {
      surface.present(
        SecretInputProjection(
          label: DisplayText.from(label),
          phase: phase,
          echoSecret: echoSecret,
          maskedLength: mask && phase == SecretInputPhase.entry
              ? chars.length
              : null,
          actionPrompt: actionPrompt,
          notice: notice,
          help: helpVisible
              ? [
                  for (final line
                      in (phase == SecretInputPhase.entry
                              ? _entryHelp
                              : _actionHelp)
                          .split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          submission: submission,
        ),
      );
    }

    /// Inserts [text] into the active draft, resegmenting grapheme clusters
    /// so fragmented input joins the cluster it completes. Returns the notice
    /// a rejection produces, or null when the insertion happened.
    SecretInputNotice? insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        return SecretInputNotice(
          SecretInputNoticeKind.editorWarning,
          DisplayText.from('Paste rejected: single-line printable text only.'),
        );
      }
      final entry = phase == SecretInputPhase.entry;
      final draft = entry ? chars : actionChars;
      final position = entry ? caret : actionCaret;
      final added = text.characters.toList();
      draft.insertAll(position, added);
      final caretOffset = draft.take(position + added.length).join().length;
      final joined = draft.join().characters.toList();
      var offset = 0;
      var newCaret = 0;
      for (var index = 0; index < joined.length; index++) {
        final end = offset + joined[index].length;
        if (offset < caretOffset) newCaret = index + 1;
        offset = end;
      }
      if (entry) {
        chars = joined;
        caret = newCaret;
      } else {
        actionChars = joined;
        actionCaret = newCaret;
      }
      return null;
    }

    /// Whether submission requirements reject [value]. A throwing validator
    /// never discloses its error or the secret: the failure is unavailable.
    bool validationFails(String value) {
      try {
        return validate?.call(value) != null;
      } catch (_) {
        throw const _SecretValidationFailure();
      }
    }

    emit(echoSecret: true);
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptRejectedInputEvent) {
        emit(
          echoSecret: true,
          notice: SecretInputNotice(
            SecretInputNoticeKind.editorWarning,
            DisplayText.from(event.reason),
          ),
        );
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          final rejection = insert(event.text, event.paste);
          emit(echoSecret: true, notice: rejection);
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit(echoSecret: true);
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
        // Escape is the way back: in the action route it reopens the secret
        // with the draft retained; in the entry phase it cancels.
        if (phase == SecretInputPhase.action) {
          phase = SecretInputPhase.entry;
          actionChars = <String>[];
          actionCaret = 0;
          emit(
            submission: const SecretInputSubmission(SecretInputPhase.entry),
            echoSecret: true,
          );
          continue;
        }
        return Cancelled<String>();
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
        if (phase == SecretInputPhase.entry) {
          // The entry draft is retained across the action route; entering the
          // route never clears or reveals it.
          phase = SecretInputPhase.action;
          actionChars = <String>[];
          actionCaret = 0;
          emit(
            submission: const SecretInputSubmission(SecretInputPhase.entry),
            actionPrompt: true,
          );
          continue;
        }
        final action = actionChars.join();
        // Each action entry starts empty: a submitted action never carries
        // into the next route prompt.
        actionChars = <String>[];
        actionCaret = 0;
        final submission = const SecretInputSubmission(SecretInputPhase.action);
        switch (action) {
          case 'submit':
            final value = chars.join();
            bool failed;
            try {
              failed = (required && value.isEmpty) || validationFails(value);
            } on _SecretValidationFailure {
              return Unavailable<String>('Secret validation failed.');
            }
            if (failed) {
              emit(
                submission: submission,
                notice: SecretInputNotice(
                  SecretInputNoticeKind.validationFailure,
                  DisplayText.from(_validationFailure),
                ),
                actionPrompt: true,
              );
              continue;
            }
            emit(submission: submission);
            return Accepted<String>(value);
          case 'clear':
            chars = <String>[];
            caret = 0;
            phase = SecretInputPhase.entry;
            emit(submission: submission, echoSecret: true);
            continue;
          case 'cancel':
          case '/cancel':
            emit(submission: submission);
            return Cancelled<String>();
          case 'help':
          case '/help':
            emit(
              submission: submission,
              notice: SecretInputNotice(
                SecretInputNoticeKind.actionGuidance,
                DisplayText.from(_actionGuidance),
              ),
              actionPrompt: true,
            );
            continue;
          default:
            emit(
              submission: submission,
              notice: SecretInputNotice(
                SecretInputNoticeKind.actionWarning,
                DisplayText.from(_actionWarning),
              ),
              actionPrompt: true,
            );
            continue;
        }
      }

      final entry = phase == SecretInputPhase.entry;
      if (key == PromptSurfaceKey.arrowLeft) {
        if (entry) {
          if (caret > 0) caret--;
        } else if (actionCaret > 0) {
          actionCaret--;
        }
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (entry) {
          if (caret < chars.length) caret++;
        } else if (actionCaret < actionChars.length) {
          actionCaret++;
        }
      } else if (key == PromptSurfaceKey.home) {
        if (entry) {
          caret = 0;
        } else {
          actionCaret = 0;
        }
      } else if (key == PromptSurfaceKey.end) {
        if (entry) {
          caret = chars.length;
        } else {
          actionCaret = actionChars.length;
        }
      } else if (key == PromptSurfaceKey.backspace) {
        if (entry) {
          if (caret > 0) {
            caret--;
            chars.removeAt(caret);
          }
        } else if (actionCaret > 0) {
          actionCaret--;
          actionChars.removeAt(actionCaret);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (entry) {
          if (caret < chars.length) chars.removeAt(caret);
        } else if (actionCaret < actionChars.length) {
          actionChars.removeAt(actionCaret);
        }
      }
      // Keys this component does not use — vertical navigation, paging, tab,
      // insert, the multiline finish chord — are ignored input: they neither
      // edit the draft nor suppress the echo point every key produces.
      emit(echoSecret: true);
    }
  }
}

/// Internal marker for a throwing validator. The public outcome is the
/// generic unavailable result; the error and the secret never surface.
final class _SecretValidationFailure implements Exception {
  const _SecretValidationFailure();
}
