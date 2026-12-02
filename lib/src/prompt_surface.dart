/// Internal active-period seam between component behavior and presentation.
///
/// This library deliberately does not import terminal ownership, session,
/// environment, or stream-acquisition types. Component behavior consumes
/// decoded input events and submits immutable display-safe projections here.
library;

import 'presentation.dart';

/// The interaction semantics a component may use to shape its workflow.
enum PromptSurfaceInteraction { rich, linear, screenReader }

/// One decoded input occurrence delivered through a prompt surface.
sealed class PromptInputEvent {
  const PromptInputEvent();
}

/// Printable text input. A paste is intentionally distinguished from typing.
final class PromptTextEvent extends PromptInputEvent {
  const PromptTextEvent(this.text, {this.paste = false});

  final String text;
  final bool paste;
}

/// Logical keys understood by the prompt-surface implementation.
///
/// These are the semantically meaningful keys ordinary components may
/// receive. They carry no terminal byte-sequence meaning: how a transport
/// encodes them is decoding machinery's concern, never behavior's.
enum PromptSurfaceKey {
  enter,
  escape,
  interrupt,
  help,
  arrowLeft,
  arrowRight,
  arrowUp,
  arrowDown,
  home,
  end,
  pageUp,
  pageDown,
  backspace,
  delete,
  insert,
  tab,
  backtab,

  /// The multiline finish chord: Ctrl+J on POSIX byte streams and Ctrl+Enter
  /// on the Windows console path. Distinct from [enter], which multiline
  /// editing treats as newline insertion.
  finish,
}

/// One decoded logical key input.
final class PromptKeyEvent extends PromptInputEvent {
  const PromptKeyEvent(this.key);

  final PromptSurfaceKey key;
}

/// A modifier carried by a decoded logical gesture.
enum PromptKeyModifier { control, alt, shift, meta }

/// How certainly the transport identified a gesture's key and modifiers.
enum PromptGestureProvenance {
  /// The transport positively identified the key and every modifier, as the
  /// native console capture path does.
  observed,

  /// Legacy byte-stream input cannot identify all modifiers: control bytes
  /// conflate shift states and terminals differ in what they encode.
  ambiguous,
}

/// One decoded logical gesture: a key plus the modifiers held with it.
///
/// Key-capture components receive these events instead of terminal-specific
/// escape sequences, so capture behavior never parses bytes. Ordinary
/// components receive only [PromptSurfaceKey] keys, text, paste and lifecycle
/// events; gesture chords reach them only when their decoding profile opts in,
/// and always in this decoded form.
final class PromptGestureEvent extends PromptInputEvent {
  const PromptGestureEvent(
    this.key, {
    this.modifiers = const {},
    this.provenance = PromptGestureProvenance.ambiguous,
  });

  /// The logical key name: a printable character, or a named key such as
  /// `ArrowUp`, `Enter`, `Tab` or `F1`. Never a raw terminal byte sequence.
  final String key;

  final Set<PromptKeyModifier> modifiers;
  final PromptGestureProvenance provenance;
}

/// Input ended before the component accepted an answer.
final class PromptInputEndedEvent extends PromptInputEvent {
  const PromptInputEndedEvent();
}

/// Decoded input that has no meaning for the receiving component.
final class PromptIgnoredInputEvent extends PromptInputEvent {
  const PromptIgnoredInputEvent();
}

/// Input arrived through a protected channel but was rejected before editing.
final class PromptRejectedInputEvent extends PromptInputEvent {
  const PromptRejectedInputEvent(this.reason);

  final String reason;
}

/// Input observation failed while a component was waiting for it.
final class PromptInputFailureEvent extends PromptInputEvent {
  const PromptInputFailureEvent(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

/// A display-safe presentation projection submitted by component behavior.
sealed class PresentationProjection {
  const PresentationProjection();
}

/// Submission-attempt evidence carried with the current text-input projection.
final class TextInputSubmission {
  const TextInputSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable state of a text input.
final class TextInputProjection extends PresentationProjection {
  const TextInputProjection({
    required this.label,
    required this.editable,
    required this.caret,
    required this.length,
    this.validation,
    this.help,
    this.helpActive = false,
    this.containsPaste = false,
    this.submission,
  });

  final DisplayText label;
  final TextInputEditableRegion editable;
  final int caret;
  final int length;
  final DisplayText? validation;
  final List<DisplayText>? help;
  final bool helpActive;
  final bool containsPaste;
  final TextInputSubmission? submission;
}

/// Which boolean family component a projection describes.
enum BooleanProjectionKind { confirm, checkbox, toggle }

/// Submission-attempt evidence carried with a boolean projection.
///
/// Linear entry submits entered text that parses to a boolean or is rejected;
/// rich interaction submits the current draft directly. [value] is the parsed
/// outcome when one exists, [entry] the submitted text after command quoting
/// was resolved, and [accepted] whether the attempt completes the prompt.
final class BooleanSubmission {
  const BooleanSubmission({
    required this.value,
    required this.entry,
    required this.isLiteral,
    required this.containsPaste,
    required this.accepted,
  });

  final bool? value;
  final String entry;
  final bool isLiteral;
  final bool containsPaste;
  final bool accepted;
}

/// The current state of a boolean family prompt.
///
/// Rich interaction derives its draft announcements from [draft]; linear and
/// screen-reader interaction additionally edit [entry] as a text line whose
/// submitted text parses to the answer. One behavioral state drives every
/// interaction form; interpretation is rendering machinery's concern.
final class BooleanProjection extends PresentationProjection {
  const BooleanProjection({
    required this.label,
    required this.kind,
    required this.defaultValue,
    required this.draft,
    this.entry,
    this.caret = 0,
    this.entryLength = 0,
    this.containsPaste = false,
    this.validation,
    this.validationIsNotice = false,
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
  });

  final DisplayText label;
  final BooleanProjectionKind kind;
  final bool defaultValue;
  final bool draft;

  /// The linear editable entry, present only in linear and screen-reader
  /// interaction. Rich interaction has no text entry.
  final TextInputEditableRegion? entry;
  final int caret;
  final int entryLength;
  final bool containsPaste;

  /// A validation or refusal message for the current state.
  final DisplayText? validation;

  /// Whether [validation] is a transient editing notice rather than a
  /// submission warning. Rendering uses this to choose the notice or the
  /// warning presentation owned by the theme.
  final bool validationIsNotice;

  /// Modal help lines while [helpActive]; rendering owns their presentation.
  final List<DisplayText>? help;
  final bool helpActive;

  /// One-shot transcript help lines for the exact `/help` linear command.
  final List<DisplayText>? transcriptHelp;

  final BooleanSubmission? submission;
}

/// Which choice family component a projection describes.
enum ChoiceProjectionKind { select, radio, multiSelect }

/// Which editing stage choice behavior currently occupies.
enum ChoiceProjectionStage { choices, filter }

/// One immutable choice declaration visible to choice behavior.
///
/// The reference of a choice is its one-based position in the source list;
/// identity stability is behavioral semantics, while glyphs, measurement and
/// placement remain renderer concerns.
final class ChoiceProjectionOption<T> {
  const ChoiceProjectionOption({
    required this.value,
    required this.label,
    this.disabledReason,
  });

  final T value;
  final DisplayText label;
  final DisplayText? disabledReason;
}

/// Submission-attempt evidence carried with a choice projection.
final class ChoiceSubmission<T> {
  const ChoiceSubmission({
    required this.entry,
    required this.references,
    required this.values,
    required this.isLiteral,
    required this.containsPaste,
    required this.accepted,
  });

  /// The submitted entry text for command-style interaction, or empty for a
  /// direct rich acceptance/submission gesture.
  final String entry;

  /// One-based source-stable references in source order.
  final List<int> references;
  final List<T> values;
  final bool isLiteral;
  final bool containsPaste;
  final bool accepted;
}

/// A selection-state change owned by multi-choice behavior.
final class ChoiceProjectionStateChange {
  const ChoiceProjectionStateChange({
    required this.reference,
    required this.label,
    required this.checked,
  });

  final int reference;
  final DisplayText label;
  final bool checked;
}

/// The current behavior state of a Select, Radio or MultiSelect prompt.
///
/// This projection deliberately carries semantic choice facts — source-stable
/// references, focus, filtering, paging, selection, editing state, validation,
/// help and submission evidence — and no geometry, glyph, colour or terminal
/// placement facts. Rendering machinery derives every interaction form from
/// those facts.
final class ChoiceProjection<T> extends PresentationProjection {
  const ChoiceProjection({
    required this.label,
    required this.kind,
    required this.options,
    required this.visibleReferences,
    required this.focusReference,
    required this.defaultReferences,
    required this.selectedReferences,
    required this.page,
    required this.pageSize,
    required this.filter,
    required this.stage,
    this.entry,
    this.entryVisible = true,
    this.caret = 0,
    this.entryLength = 0,
    this.containsPaste = false,
    this.redrawFrame = false,
    this.validation,
    this.validationIsNotice = false,
    this.validationIsPlain = false,
    this.stateChange,
    this.reviewRequested = false,
    this.filterPrompt = false,
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
  });

  final DisplayText label;
  final ChoiceProjectionKind kind;
  final List<ChoiceProjectionOption<T>> options;

  /// Source-stable one-based references passing the current filter.
  final List<int> visibleReferences;

  /// The focused source-stable reference, or zero when no choice has focus.
  final int focusReference;
  final Set<int> defaultReferences;
  final Set<int> selectedReferences;
  final int page;
  final int pageSize;
  final String filter;
  final ChoiceProjectionStage stage;

  /// The editable command/filter entry in interaction forms that have one.
  final TextInputEditableRegion? entry;

  /// Whether this emission should paint the entry view. Terminal submissions
  /// still carry their final editable state as evidence without repainting it.
  final bool entryVisible;
  final int caret;
  final int entryLength;
  final bool containsPaste;

  /// Whether the visible choice frame changed and should be painted again.
  final bool redrawFrame;

  /// A validation, refusal or transient editing notice for this emission.
  final DisplayText? validation;
  final bool validationIsNotice;

  /// Whether linear rendering uses the legacy plain invalid-reference line.
  final bool validationIsPlain;

  final ChoiceProjectionStateChange? stateChange;
  final bool reviewRequested;
  final bool filterPrompt;

  /// Modal help lines while [helpActive]; rendering owns their presentation.
  final List<DisplayText>? help;
  final bool helpActive;

  /// One-shot transcript help lines for the exact `/help` linear command.
  final List<DisplayText>? transcriptHelp;

  final ChoiceSubmission<T>? submission;
}

/// The narrow surface available to component behavior for one active period.
abstract interface class PromptSurface {
  PromptSurfaceInteraction get interaction;

  Future<PromptInputEvent> nextEvent();

  void present(PresentationProjection projection);
}
