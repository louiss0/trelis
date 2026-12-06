/// Environment-agnostic Confirm, Checkbox and Toggle behavior.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable boolean-family projections. It does not know how input was
/// acquired, how output is written, or which terminal capabilities were
/// detected. Rich interaction toggles the draft with direct keys; linear and
/// screen-reader interaction edit an entry line whose submitted text parses
/// to the answer. Both forms are one behavioral state machine.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable boolean-family configuration; each invocation creates its own
/// runtime state.
final class ProjectionBoolean {
  ProjectionBoolean(
    this.label, {
    required this.kind,
    this.initialValue = false,
  }) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
  }

  final String label;
  final BooleanProjectionKind kind;
  final bool initialValue;

  String _state(bool value) => switch (kind) {
    BooleanProjectionKind.confirm => value ? 'Yes' : 'No',
    BooleanProjectionKind.checkbox => value ? 'checked' : 'unchecked',
    BooleanProjectionKind.toggle => value ? 'on' : 'off',
  };

  String get _kindName => switch (kind) {
    BooleanProjectionKind.confirm => 'Confirm',
    BooleanProjectionKind.checkbox => 'Checkbox',
    BooleanProjectionKind.toggle => 'Toggle',
  };

  String get _defaultMeaning =>
      'The displayed default is ${_state(initialValue)}; the current draft changes only when you use a control.';

  /// The boolean-family help presented for linear `/help` and `F1`.
  String get linearCommandHelp => HelpMenu(
    title: _kindName,
    restrictions: [
      _defaultMeaning,
      'An empty line submits the displayed default.',
    ],
    commands: standardLinearCommands,
    commandNote: shortCommandQuotingNote,
    format: ['$_kindName accepts yes/y or no/n.'],
  ).render();

  /// The boolean-family help presented for the rich help gesture.
  String get richHelp => HelpMenu(
    title: _kindName,
    restrictions: [_defaultMeaning],
    shortcuts: [
      if (kind == BooleanProjectionKind.confirm)
        const HelpEntry('Y / N', 'Change draft to Yes / No')
      else
        const HelpEntry('Space', 'Toggle draft'),
      const HelpEntry('Enter', 'Submit'),
      const HelpEntry('F1', 'Open help'),
      const HelpEntry('Escape', 'Dismiss help or cancel'),
      const HelpEntry('Ctrl+C', 'Interrupt'),
    ],
  ).render();

  /// Linear gesture help matches the component's structured linear help.
  String get linearGestureHelp => linearCommandHelp;

  bool? _parse(String value) => switch (value.toLowerCase()) {
    'yes' || 'y' => true,
    'no' || 'n' => false,
    _ => null,
  };

  Future<PromptResult<bool>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    var draft = initialValue;
    var helpVisible = false;

    // Linear entry editing state. The synthetic index marks a backslash that
    // protects retained command-spelled text from command treatment, exactly
    // as re-entering the shared line editor with such an answer always did.
    var chars = <String>[];
    var pos = 0;
    var provenance = <bool>[];
    var synthetic = -1;

    // One-shot presentation facts: validation and transcript help describe
    // the emission that carries them rather than persistent state.
    String? validation;
    var validationIsNotice = false;
    String? transcriptHelp;

    void emit({BooleanSubmission? submission}) {
      surface.present(
        BooleanProjection(
          label: DisplayText.from(label),
          kind: kind,
          defaultValue: initialValue,
          draft: draft,
          entry: linear
              ? TextInputEditableRegion(
                  beforeCaret: DisplayText.from(chars.take(pos).join()),
                  afterCaret: DisplayText.from(chars.skip(pos).join()),
                )
              : null,
          caret: pos,
          entryLength: chars.length,
          containsPaste: provenance.contains(true),
          validation: validation == null ? null : DisplayText.from(validation!),
          validationIsNotice: validationIsNotice,
          help: helpVisible
              ? [
                  for (final line
                      in (linear ? linearGestureHelp : richHelp).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          transcriptHelp: transcriptHelp == null
              ? null
              : [
                  for (final line in transcriptHelp!.split('\n'))
                    DisplayText.from(line),
                ],
          submission: submission,
        ),
      );
      validation = null;
      validationIsNotice = false;
      transcriptHelp = null;
    }

    void insert(String data, bool isPaste) {
      if (isPaste && data.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
        validationIsNotice = true;
        return;
      }
      final added = data.characters.toList();
      chars.insertAll(pos, added);
      if (synthetic >= pos) synthetic += added.length;
      provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
      pos += added.length;

      // Input arrives in code-point fragments, while editing is defined over
      // grapheme clusters. Re-split the whole entry after insertion so a
      // modifier or combining mark joins the cluster it completes; preserve
      // the logical caret, paste provenance and synthetic protection across
      // that resegmentation.
      final caretOffset = chars.take(pos).join().length;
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
      pos = 0;
      synthetic = -1;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = index + 1;
        if (syntheticOffset >= offset && syntheticOffset < end) {
          synthetic = index;
        }
        offset = end;
      }
    }

    void erase(bool backward) {
      if (backward) {
        if (pos <= 0) return;
        pos--;
      } else if (pos >= chars.length) {
        return;
      }
      chars.removeAt(pos);
      provenance.removeAt(pos);
      if (pos == synthetic) {
        synthetic = -1;
      } else if (pos < synthetic) {
        synthetic--;
      }
    }

    /// Resets the entry to a retained invalid answer, protecting exact
    /// command spellings and leading backslashes with a synthetic backslash
    /// exactly as re-entering the line editor with that answer always did.
    void retain(String text) {
      chars = text.characters.toList();
      provenance = List<bool>.filled(chars.length, false, growable: true);
      pos = chars.length;
      synthetic = -1;
      if (text == '/cancel' || text == '/help' || text.startsWith(r'\')) {
        chars.insert(0, r'\');
        provenance.insert(0, false);
        pos++;
        synthetic = 0;
      }
    }

    if (linear) emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<bool>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<bool>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled<bool>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;

      if (!linear) {
        // Rich interaction: affirmative and negative entry keys change the
        // draft directly; everything else is meaningless input.
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          emit(
            submission: BooleanSubmission(
              value: draft,
              entry: '',
              isLiteral: false,
              containsPaste: false,
              accepted: true,
            ),
          );
          return Accepted<bool>(draft);
        }
        if (event is PromptTextEvent &&
            !event.paste &&
            event.text.length == 1) {
          final key = event.text;
          if (kind == BooleanProjectionKind.confirm &&
              (key == 'y' || key == 'Y' || key == 'n' || key == 'N')) {
            draft = key.toLowerCase() == 'y';
            emit();
          } else if (kind != BooleanProjectionKind.confirm && key == ' ') {
            draft = !draft;
            emit();
          }
        }
        continue;
      }

      // Linear and screen-reader interaction: entry line editing.
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        validationIsNotice = true;
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        insert(event.text, event.paste);
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        var text = chars.join();
        final literal =
            synthetic >= 0 ||
            provenance.contains(true) ||
            text.startsWith(r'\\') ||
            (text.startsWith(r'\') &&
                {'/cancel', '/help'}.contains(text.substring(1)));
        if (synthetic >= 0) {
          final answer = chars.toList();
          answer[synthetic] = answer[synthetic].substring(1);
          text = answer.join();
        } else if (!provenance.contains(true)) {
          if (text == '/help') {
            transcriptHelp = linearCommandHelp;
            chars = <String>[];
            provenance = <bool>[];
            pos = 0;
            synthetic = -1;
            emit();
            continue;
          }
          if (text == '/cancel') return Cancelled<bool>();
          if (text.startsWith(r'\\') ||
              (text.startsWith(r'\') &&
                  {'/cancel', '/help'}.contains(text.substring(1)))) {
            text = text.substring(1);
          }
        }
        final answer = text.isEmpty ? draft : _parse(text);
        final submission = BooleanSubmission(
          value: answer,
          entry: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
          accepted: answer != null,
        );
        if (answer == null) {
          validation = 'Enter yes/y or no/n, or erase the line and submit the displayed default.';
          // The retained answer restarts entry editing with the caret at its
          // end and no remembered paste provenance, exactly as re-entering
          // the line editor with the invalid answer always did.
          retain(text);
          emit(submission: submission);
          continue;
        }
        draft = answer;
        emit(submission: submission);
        return Accepted<bool>(answer);
      }
      if (event is PromptKeyEvent) {
        switch (event.key) {
          case PromptSurfaceKey.arrowLeft:
            if (pos > 0) pos--;
          case PromptSurfaceKey.arrowRight:
            if (pos < chars.length) pos++;
          case PromptSurfaceKey.home:
            pos = 0;
          case PromptSurfaceKey.end:
            pos = chars.length;
          case PromptSurfaceKey.backspace:
            erase(true);
          case PromptSurfaceKey.delete:
            erase(false);
          default:
            // Keys this entry does not use — vertical navigation, paging,
            // tab, insert, the multiline finish chord — are meaningless
            // input: the entry is unchanged but the current view is still
            // reported again, exactly as the line editor redrew it.
            break;
        }
      }
      // Ignored input and meaningless keys alike leave the entry unchanged;
      // linear presentation still reports the current view for every key.
      emit();
    }
  }
}
