/// Environment-agnostic key-capture behavior and value types.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, or which terminal capabilities were detected. The public
/// [KeyGesture] result vocabulary lives here because capture behavior
/// assembles it without terminal ownership facts.
library;

import 'package:characters/characters.dart';

import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// A modifier held with a logical key.
enum KeyModifier { control, alt, shift, meta }

/// How certainly a gesture's key and modifiers were established.
enum KeyGestureProvenance { observed, declared, ambiguous }

/// A logical key and modifiers, not a physical keyboard position.
final class KeyGesture {
  KeyGesture._(this.key, Set<KeyModifier> modifiers, this.provenance)
    : modifiers = Set.unmodifiable(modifiers);

  /// The key spelling supplied by the source, without case normalization.
  ///
  /// Declarations retain their spelling, legacy letter input retains the
  /// received character, and Windows observations use uppercase virtual-key
  /// letters regardless of Shift.
  final String key;
  final Set<KeyModifier> modifiers;
  final KeyGestureProvenance provenance;

  /// Limitations and reserved-key warnings that apply to this gesture.
  List<String> get warnings => [
    if (provenance == KeyGestureProvenance.declared) 'Declaration is unverified and does not establish delivery or conflict freedom.',
    if (provenance == KeyGestureProvenance.ambiguous)
      'Legacy input does not identify all modifiers.',
    if (key == 'Escape' ||
        (key.toUpperCase() == 'C' && modifiers.contains(KeyModifier.control)))
      'This gesture is reserved for cancellation or interruption.',
  ];
}

/// Assembles one logical gesture. Package-internal construction path shared
/// by capture behavior and the legacy compatibility implementation; the
/// public surface only ever receives gestures from capture prompts.
KeyGesture assembleKeyGesture(
  String key,
  Set<KeyModifier> modifiers,
  KeyGestureProvenance provenance,
) => KeyGesture._(key, modifiers, provenance);

/// Parses a `Ctrl+Shift+A`-style declaration into a declared-provenance
/// gesture, or returns null when the spelling is not a valid declaration.
KeyGesture? parseDeclaredKeyGesture(String declaration) {
  final parts = declaration.split('+');
  final modifiers = <KeyModifier>{};
  for (final part in parts.take(parts.length - 1)) {
    final modifier = switch (part) {
      'Ctrl' => KeyModifier.control,
      'Alt' => KeyModifier.alt,
      'Shift' => KeyModifier.shift,
      'Meta' => KeyModifier.meta,
      _ => null,
    };
    if (modifier == null || !modifiers.add(modifier)) return null;
  }
  final key = parts.last;
  if (!RegExp(
    r'^(?:[A-Za-z0-9]|F(?:[1-9]|1[0-2])|Enter|Tab|Escape|Space|Backspace|Delete|Insert|Home|End|PageUp|PageDown|ArrowUp|ArrowDown|ArrowLeft|ArrowRight)$',
  ).hasMatch(key)) {
    return null;
  }
  return KeyGesture._(key, modifiers, KeyGestureProvenance.declared);
}

/// The capture-candidate keys a byte-stream transport could always identify:
/// a single ASCII letter or digit, `Space`, or a named navigation key. Any
/// other ambiguous input is an unavailable gesture rather than an invented
/// one, preserving the capture contract the byte-stream era established.
bool legacyCapturableKey(String key) =>
    RegExp(r'^[A-Za-z0-9]$').hasMatch(key) ||
    const {
      'Space',
      'ArrowUp',
      'ArrowDown',
      'ArrowLeft',
      'ArrowRight',
      'Home',
      'End',
      'Insert',
      'Delete',
      'PageUp',
      'PageDown',
    }.contains(key);

/// Maps prompt-surface modifiers to the result vocabulary.
Set<KeyModifier> keyCaptureModifiers(Set<PromptKeyModifier> modifiers) => {
  for (final modifier in modifiers)
    switch (modifier) {
      PromptKeyModifier.control => KeyModifier.control,
      PromptKeyModifier.alt => KeyModifier.alt,
      PromptKeyModifier.shift => KeyModifier.shift,
      PromptKeyModifier.meta => KeyModifier.meta,
    },
};

String _keyCaptureScope() => 'Keypress captures one logical gesture';

String _keyCaptureObservation(bool requireObservation) => requireObservation
    ? 'Observation is required: declared and ambiguous gestures cannot be accepted.'
    : 'Observation is not required: declared and ambiguous gestures are accepted with their provenance retained.';

String _keyCaptureProvenance() =>
    'Legacy byte-stream captures report ambiguous provenance, and an empty modifier set does not prove that no modifier was held; native console observations report virtual-key letters and modifier state.';

String _keyCaptureReserved() =>
    'Escape cancels and Ctrl+C interrupts, so neither reserved gesture can be captured live.';

/// Component help for the keypress workflow.
String keyCaptureHelpText({
  required bool linear,
  required bool requireObservation,
  List<String> supplementaryHelp = const [],
}) {
  final scope = _keyCaptureScope();
  final observation = _keyCaptureObservation(requireObservation);
  final reserved = _keyCaptureReserved();
  final provenance = _keyCaptureProvenance();
  final base = !linear
      ? 'Help: $scope. c arms exactly one raw capture; the captured gesture is reviewed and never submitted automatically. Escape backs out of capture and returns to the reviewed gestures. While capture is armed every key is a candidate, so F1 opens this help only before or after a capture. A new capture or declaration replaces the reviewed gesture; r and x remove it. d declares one logical gesture such as Ctrl+Shift+A from the modifiers Ctrl, Alt, Shift and Meta; declarations are unverified and do not prove delivery or freedom from conflicts. $reserved $provenance $observation Enter submits the reviewed state.'
      : 'Help: $scope. /capture arms exactly one raw capture and always returns to review; typing Escape during capture leaves capture and keeps the reviewed gestures. /declare enters one logical gesture such as Ctrl+Shift+A and Escape cancels declaration entry; declarations are unverified and do not prove delivery or freedom from conflicts. /remove clears the reviewed gesture. /done submits the reviewed state; /cancel cancels; Ctrl+C interrupts. Exact /capture, /declare, /remove, /clear, /done, /help and /cancel are commands; quote a command with a backslash and double a leading backslash. Identified paste is literal and is not captured as a gesture. $reserved $provenance $observation';
  return supplementaryHelp.isEmpty
      ? base
      : '$base\n${supplementaryHelp.join('\n')}';
}

/// Component help for the declaration editing round.
String keyCaptureDeclarationHelpText({
  required bool requireObservation,
  List<String> supplementaryHelp = const [],
}) {
  final base =
      'Help: A declaration joins the modifiers Ctrl, Alt, Shift and Meta, each at most once, with + to one key: an ASCII letter or digit, F1 to F12, Enter, Tab, Escape, Space, Backspace, Delete, Insert, Home, End, PageUp, PageDown, ArrowUp, ArrowDown, ArrowLeft or ArrowRight. Enter submits the declaration for review; Escape cancels declaration entry and keeps the reviewed gestures; Ctrl+C interrupts. Declarations are unverified and do not prove delivery or freedom from conflicts. ${_keyCaptureObservation(requireObservation)}';
  return supplementaryHelp.isEmpty
      ? base
      : '$base\n${supplementaryHelp.join('\n')}';
}

/// The generic editing help an explicit help gesture prints inside one
/// command or declaration round. Exact `/help` prints the component
/// command-aware help instead; the two routes are deliberately distinct.
const keyCaptureEditingRoundHelp =
    'Help: Left/Right move; Home/End go to boundaries; Backspace/Delete '
    'erase; Enter submits. Escape dismisses help or cancels; Ctrl+C '
    'interrupts. Validation: An empty value is allowed.';

/// One editing-round outcome: the action the round ended with and the text
/// it carried. Mirrors the shared linear editing contract without any
/// terminal facts.
typedef KeyCaptureEditResult = ({String action, String value});

/// Immutable keypress configuration; each invocation creates its own state.
final class ProjectionKeypress {
  ProjectionKeypress(
    this.label, {
    this.requireObservation = false,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
  }

  final String label;
  final bool requireObservation;
  final List<String> supplementaryHelp;

  /// Runs the capture workflow over decoded surface events.
  Future<PromptResult<KeyGesture>> prompt(PromptSurface surface) async {
    final result = await _KeypressWorkflow(
      surface,
      label,
      requireObservation,
      supplementaryHelp,
    ).run();
    return switch (result) {
      Accepted<List<KeyGesture>>(:final value) => Accepted(value.single),
      Cancelled<List<KeyGesture>>() => Cancelled(),
      Interrupted<List<KeyGesture>>() => Interrupted(),
      InputEnded<List<KeyGesture>>() => InputEnded(),
      Unavailable<List<KeyGesture>>(:final reason) => Unavailable(reason),
    };
  }
}

/// The keypress capture state machine. One instance per invocation.
final class _KeypressWorkflow {
  _KeypressWorkflow(
    this.surface,
    this.label,
    this.requireObservation,
    this.supplementaryHelp,
  );

  final PromptSurface surface;
  final String label;
  final bool requireObservation;
  final List<String> supplementaryHelp;

  final gestures = <KeyCaptureGestureFact>[];
  var armed = false;
  var helpActive = false;

  bool get linear => surface.interaction != PromptSurfaceInteraction.rich;

  void emit({
    KeyCaptureOccurrence? occurrence,
    KeyCaptureEditorState? editor,
    bool clearHelp = false,
  }) {
    surface.present(
      KeyCaptureProjection(
        label: DisplayText.from(label),
        gestures: List.unmodifiable(gestures),
        armed: armed,
        editor: editor,
        help: helpActive
            ? [
                for (final line in keyCaptureHelpText(
                  linear: linear,
                  requireObservation: requireObservation,
                  supplementaryHelp: supplementaryHelp,
                ).split('\n'))
                  DisplayText.from(line),
              ]
            : null,
        helpActive: helpActive,
        occurrence: occurrence,
      ),
    );
  }

  /// Interprets one input event arriving while capture is armed as a capture
  /// candidate. Returns the captured fact, or null when the input cannot be
  /// represented as a logical gesture.
  KeyCaptureGestureFact? captureCandidate(PromptInputEvent event) {
    if (event is PromptGestureEvent) {
      if (event.provenance == PromptGestureProvenance.observed) {
        return KeyCaptureGestureFact(
          event.key,
          modifiers: event.modifiers,
          provenance: PromptGestureProvenance.observed,
        );
      }
      if (event.modifiers.isEmpty && legacyCapturableKey(event.key)) {
        return KeyCaptureGestureFact(
          event.key,
          provenance: PromptGestureProvenance.ambiguous,
        );
      }
      return null;
    }
    if (event is PromptKeyEvent) {
      final name = switch (event.key) {
        PromptSurfaceKey.arrowUp => 'ArrowUp',
        PromptSurfaceKey.arrowDown => 'ArrowDown',
        PromptSurfaceKey.arrowLeft => 'ArrowLeft',
        PromptSurfaceKey.arrowRight => 'ArrowRight',
        PromptSurfaceKey.home => 'Home',
        PromptSurfaceKey.end => 'End',
        PromptSurfaceKey.insert => 'Insert',
        PromptSurfaceKey.delete => 'Delete',
        PromptSurfaceKey.pageUp => 'PageUp',
        PromptSurfaceKey.pageDown => 'PageDown',
        _ => '',
      };
      if (name.isNotEmpty) {
        return KeyCaptureGestureFact(
          name,
          provenance: PromptGestureProvenance.ambiguous,
        );
      }
      return null;
    }
    if (event is PromptTextEvent && !event.paste) {
      final text = event.text;
      if (text == ' ') {
        return KeyCaptureGestureFact(
          'Space',
          provenance: PromptGestureProvenance.ambiguous,
        );
      }
      if (RegExp(r'^[A-Za-z0-9]$').hasMatch(text)) {
        return KeyCaptureGestureFact(
          text,
          provenance: PromptGestureProvenance.ambiguous,
        );
      }
    }
    return null;
  }

  /// Runs one linear editing round over surface events, mirroring the shared
  /// editing contract: command-aware entry, backslash quoting, literal paste,
  /// caret editing and end-of-input rules. [commands] are the additional
  /// exact commands the round returns as `command`; [helpText] is the
  /// component help exact `/help` prints; [clearHelpCommand] and a non-empty
  /// command set clear the draft after help prints.
  Future<KeyCaptureEditResult> editRound({
    Set<String> commands = const {},
    required String helpText,
  }) async {
    var chars = <String>[];
    var pos = 0;
    var provenance = <bool>[];
    var roundHelp = false;

    KeyCaptureEditorState editorState() => KeyCaptureEditorState(
      beforeCaret: DisplayText.from(chars.take(pos).join()),
      afterCaret: DisplayText.from(chars.skip(pos).join()),
      caret: pos,
      length: chars.length,
      containsPaste: provenance.contains(true),
    );

    void display({KeyCaptureOccurrence? occurrence}) {
      surface.present(
        KeyCaptureProjection(
          label: DisplayText.from(label),
          gestures: List.unmodifiable(gestures),
          armed: armed,
          editor: editorState(),
          help: roundHelp
              ? [
                  for (final line in keyCaptureEditingRoundHelp.split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: roundHelp,
          occurrence: occurrence,
        ),
      );
    }

    void insert(String data, bool isPaste) {
      final added = data.characters.toList();
      chars.insertAll(pos, added);
      provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final flags = <bool>[];
      for (var i = 0; i < chars.length; i++) {
        flags.addAll(List<bool>.filled(chars[i].length, provenance[i]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      for (var i = 0; i < chars.length; i++) {
        final end = offset + chars[i].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = i + 1;
        offset = end;
      }
    }

    display();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return (action: 'eof', value: '');
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return (action: 'interrupt', value: '');
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (!roundHelp) return (action: 'cancel', value: '');
        roundHelp = false;
        display();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (roundHelp) continue;
        roundHelp = true;
        display();
        continue;
      }
      if (roundHelp) continue;
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final text = chars.join();
        if (!provenance.contains(true)) {
          if (text == '/help') {
            roundHelp = false;
            // A command round drops the consumed command draft before the
            // post-help state renders, exactly as the shared editor does;
            // the occurrence carries the editor state so no separate
            // redisplay follows.
            if (commands.isNotEmpty) {
              chars = [];
              provenance = [];
              pos = 0;
            }
            // Component command-aware help prints inline; the round keeps
            // editing afterwards. The exact command spellings are appended
            // when the round carries its own commands.
            surface.present(
              KeyCaptureProjection(
                label: DisplayText.from(label),
                gestures: List.unmodifiable(gestures),
                armed: armed,
                editor: editorState(),
                occurrence: KeyCaptureEditorHelpOccurrence(
                  commands.isEmpty
                      ? helpText
                      : '$helpText Exact commands: ${commands.join(', ')}, /help and /cancel. Quote a command with a backslash; double a leading backslash.',
                ),
              ),
            );
            continue;
          }
          if (text == '/cancel') return (action: 'cancel', value: '');
          if (commands.contains(text)) {
            return (action: 'command', value: text);
          }
          if (text.startsWith(r'\\') ||
              (text.startsWith(r'\') &&
                  ({
                    '/cancel',
                    '/help',
                    ...commands,
                  }).contains(text.substring(1)))) {
            return (action: 'submit', value: text.substring(1));
          }
        }
        return (action: 'submit', value: text);
      }
      if (event is PromptRejectedInputEvent) {
        display(occurrence: KeyCaptureEditorNoticeOccurrence(event.reason));
        continue;
      }
      if (event is PromptTextEvent) {
        if (event.paste && event.text.runes.any((r) => r < 32 || r == 127)) {
          display(
            occurrence: const KeyCaptureEditorNoticeOccurrence(
              'Paste rejected: single-line printable text only.',
            ),
          );
          continue;
        }
        insert(event.text, event.paste);
        display();
        continue;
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
            if (pos > 0) {
              pos--;
              chars.removeAt(pos);
              provenance.removeAt(pos);
            }
          case PromptSurfaceKey.delete:
            if (pos < chars.length) {
              chars.removeAt(pos);
              provenance.removeAt(pos);
            }
          default:
            display();
            continue;
        }
        display();
        continue;
      }
      // Ignored input and stray gestures inside an editing round still
      // redisplay the round state, exactly as the shared editor repaints.
      display();
    }
  }

  /// Captures the next event as one gesture candidate while capture is armed.
  /// Returns null when the workflow ended (EOF/interrupt) — the caller
  /// consults [ended].
  Future<void> captureOnce() async {
    final event = await surface.nextEvent();
    if (event is PromptInputFailureEvent) {
      Error.throwWithStackTrace(event.error, event.stackTrace);
    }
    if (event is PromptInputEndedEvent) {
      throw const _KeypressEnded._eof();
    }
    if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
      throw const _KeypressEnded._interrupt();
    }
    armed = false;
    if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
      emit(occurrence: const KeyCaptureCancelledOccurrence());
      return;
    }
    final candidate = captureCandidate(event);
    if (candidate != null) {
      gestures
        ..clear()
        ..add(candidate);
      emit(
        occurrence: KeyCaptureCapturedOccurrence(
          ambiguous: candidate.provenance == PromptGestureProvenance.ambiguous,
        ),
      );
    } else {
      emit(occurrence: const KeyCaptureUnavailableOccurrence());
    }
  }

  /// Runs the declaration entry flow: prompt, editing round, resolution.
  Future<void> declare() async {
    emit(occurrence: const KeyCaptureDeclarationPromptOccurrence());
    final result = await editRound(
      helpText: keyCaptureDeclarationHelpText(
        requireObservation: requireObservation,
        supplementaryHelp: supplementaryHelp,
      ),
    );
    if (result.action == 'interrupt') throw const _KeypressEnded._interrupt();
    if (result.action == 'cancel') {
      emit(occurrence: const KeyCaptureDeclarationCancelledOccurrence());
      return;
    }
    if (result.action != 'submit') throw const _KeypressEnded._eof();
    final declaration = result.value;
    if (requireObservation) {
      emit(
        occurrence: const KeyCaptureDeclarationResolvedOccurrence(
          'A declared gesture does not satisfy the observation requirement.',
        ),
      );
      return;
    }
    final gesture = parseDeclaredKeyGesture(declaration);
    if (gesture == null) {
      emit(
        occurrence: const KeyCaptureDeclarationResolvedOccurrence(
          'Invalid logical gesture declaration.',
        ),
      );
      return;
    }
    gestures
      ..clear()
      ..add(
        KeyCaptureGestureFact(
          gesture.key,
          modifiers: {
            for (final modifier in gesture.modifiers)
              switch (modifier) {
                KeyModifier.control => PromptKeyModifier.control,
                KeyModifier.alt => PromptKeyModifier.alt,
                KeyModifier.shift => PromptKeyModifier.shift,
                KeyModifier.meta => PromptKeyModifier.meta,
              },
          },
          provenance: PromptGestureProvenance.declared,
        ),
      );
    emit(occurrence: const KeyCaptureDeclarationResolvedOccurrence(null));
  }

  /// Acts on one resolved action command or direct rich action.
  /// Returns the accepted result when the workflow submits.
  Future<PromptResult<List<KeyGesture>>?> act(String action) async {
    switch (action) {
      case '/capture':
        armed = true;
        emit(occurrence: const KeyCaptureArmedOccurrence());
        await captureOnce();
      case '/remove':
        if (gestures.isNotEmpty) gestures.removeLast();
        emit(occurrence: const KeyCaptureReviewEditedOccurrence());
      case '/clear':
        gestures.clear();
        emit(occurrence: const KeyCaptureReviewEditedOccurrence());
      case '/declare':
        await declare();
      case '/done':
        if (gestures.isEmpty) {
          emit(occurrence: const KeyCaptureSubmitEmptyOccurrence());
        } else if (requireObservation &&
            gestures.any(
              (g) => g.provenance != PromptGestureProvenance.observed,
            )) {
          emit(occurrence: const KeyCaptureSubmitObservationOccurrence());
        } else {
          return Accepted(
            List.unmodifiable(
              gestures.map((g) {
                return assembleKeyGesture(
                  g.key,
                  keyCaptureModifiers(g.modifiers),
                  switch (g.provenance) {
                    PromptGestureProvenance.observed =>
                      KeyGestureProvenance.observed,
                    PromptGestureProvenance.declared =>
                      KeyGestureProvenance.declared,
                    PromptGestureProvenance.ambiguous =>
                      KeyGestureProvenance.ambiguous,
                  },
                );
              }),
            ),
          );
        }
    }
    return null;
  }

  Future<PromptResult<List<KeyGesture>>> run() async {
    try {
      while (true) {
        if (linear) {
          final result = await editRound(
            commands: const {
              '/capture',
              '/declare',
              '/remove',
              '/clear',
              '/done',
            },
            helpText: keyCaptureHelpText(
              linear: true,
              requireObservation: requireObservation,
              supplementaryHelp: supplementaryHelp,
            ),
          );
          if (result.action == 'interrupt') return Interrupted();
          if (result.action == 'cancel') return Cancelled();
          if (result.action != 'command') {
            if (result.action != 'submit') return InputEnded();
            emit(occurrence: const KeyCaptureNotACommandOccurrence());
            continue;
          }
          final accepted = await act(result.value);
          if (accepted != null) return accepted;
        } else {
          final event = await surface.nextEvent();
          if (event is PromptInputFailureEvent) {
            Error.throwWithStackTrace(event.error, event.stackTrace);
          }
          if (event is PromptInputEndedEvent) return InputEnded();
          if (event is PromptKeyEvent &&
              event.key == PromptSurfaceKey.interrupt) {
            return Interrupted();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
            if (helpActive) continue;
            helpActive = true;
            emit();
            continue;
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
            if (!helpActive) return Cancelled();
            helpActive = false;
            emit(occurrence: const KeyCaptureHelpDismissedOccurrence());
            continue;
          }
          if (helpActive) continue;
          String letter = '';
          if (event is PromptGestureEvent && event.modifiers.isEmpty) {
            letter = event.key;
          } else if (event is PromptTextEvent && !event.paste) {
            letter = event.text;
          }
          final action = switch (letter) {
            'c' => '/capture',
            'd' => '/declare',
            'r' => '/remove',
            'x' => '/clear',
            _ =>
              event is PromptKeyEvent && event.key == PromptSurfaceKey.enter
                  ? '/done'
                  : '',
          };
          if (action.isEmpty) continue;
          final accepted = await act(action);
          if (accepted != null) return accepted;
        }
      }
    } on _KeypressEnded catch (ended) {
      return switch (ended.kind) {
        _KeypressEndKind.eof => InputEnded(),
        _KeypressEndKind.interrupt => Interrupted(),
      };
    }
  }
}

enum _KeypressEndKind { eof, interrupt }

final class _KeypressEnded implements Exception {
  const _KeypressEnded._eof() : kind = _KeypressEndKind.eof;
  const _KeypressEnded._interrupt() : kind = _KeypressEndKind.interrupt;

  final _KeypressEndKind kind;
}
