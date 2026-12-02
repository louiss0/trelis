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

/// Submission-attempt evidence carried with a duration-input projection.
final class DurationInputSubmission {
  const DurationInputSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable state of a duration input.
///
/// The interpretation of the current draft is a behavioral fact: the same
/// interpretation is available to rich, linear and screen-reader
/// presentations. How it is presented — live rows withdrawn and redrawn in
/// rich interaction, committed transcript lines in linear interaction — is
/// rendering machinery's concern.
final class DurationInputProjection extends PresentationProjection {
  const DurationInputProjection({
    required this.label,
    required this.editable,
    required this.caret,
    required this.length,
    required this.interpretation,
    required this.interpretationUnavailable,
    required this.interpretationInTranscript,
    this.validation,
    this.notice,
    this.help,
    this.helpActive = false,
    this.containsPaste = false,
    this.submission,
  });

  final DisplayText label;
  final TextInputEditableRegion editable;
  final int caret;
  final int length;

  /// The textual interpretation of the current draft.
  final String interpretation;

  /// Whether the draft currently has no valid interpretation.
  final bool interpretationUnavailable;

  /// Whether this cycle commits the interpretation to a linear transcript.
  ///
  /// Editing cycles commit the interpretation before the editable report;
  /// paste-rejection, help and dismissal-continuation cycles do not. Rich
  /// interaction ignores this fact: the interpretation is live state of the
  /// rewritten region instead.
  final bool interpretationInTranscript;

  /// A submission validation failure, rendered as validation evidence.
  final DisplayText? validation;

  /// An editing-time refusal such as a paste or insertion rejection,
  /// rendered as a compact warning event rather than validation.
  final DisplayText? notice;
  final List<DisplayText>? help;
  final bool helpActive;
  final bool containsPaste;
  final DurationInputSubmission? submission;
}

/// What one time-input projection cycle stages.
///
/// The cycle is a behavioral fact about what happened since the previous
/// projection: how the editable line, stage presentation and notices are
/// ordered into output is rendering machinery's concern, but which cycle
/// occurred is component semantics.
enum TimeInputCycle {
  /// A keystroke edited or repainted the active field without staging.
  fieldEdit,

  /// The editable line ended, then the stage re-presented: focus movement,
  /// adjustment, submission failure or a completed entry advance.
  stageTransition,

  /// An editing-time notice wrote inside the active edit without ending the
  /// editable line, such as a paste-scope rejection.
  inEditNotice,

  /// The editor refused input with its own notice: the editable line ends,
  /// the refusal writes as a compact warning, and editing continues.
  editRefusal,

  /// The stage re-presented without ending the editable line first: the
  /// formatted-time edit was abandoned with Escape.
  stageContinuation,
}

/// Submission-attempt evidence carried with a time-input projection.
final class TimeInputSubmission {
  const TimeInputSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable state of a time input.
final class TimeInputProjection extends PresentationProjection {
  const TimeInputProjection({
    required this.label,
    required this.formatDescription,
    required this.cycle,
    required this.draftText,
    required this.focusLabel,
    required this.editable,
    required this.caret,
    required this.length,
    this.preStageNotice,
    this.postStageNotice,
    this.validation,
    this.review,
    this.help,
    this.helpActive = false,
    this.containsPaste = false,
    this.submission,
  });

  final DisplayText label;

  /// The accepted-format description used in stage presentations.
  final String formatDescription;
  final TimeInputCycle cycle;

  /// The whole current time draft as the workflow composes it.
  final String draftText;

  /// The focused control label for stage presentations.
  final String focusLabel;
  final TextInputEditableRegion editable;
  final int caret;
  final int length;

  /// A stage message written before the stage re-presentation, such as an
  /// adjustment or submission rejection.
  final DisplayText? preStageNotice;

  /// A stage message written after the stage re-presentation, such as the
  /// formatted-time editing cue.
  final DisplayText? postStageNotice;

  /// A linear submission validation failure with the retained draft.
  final DisplayText? validation;

  /// A linear accepted-review message written before acceptance completes.
  final DisplayText? review;
  final List<DisplayText>? help;
  final bool helpActive;
  final bool containsPaste;
  final TimeInputSubmission? submission;
}

/// The narrow surface available to component behavior for one active period.
abstract interface class PromptSurface {
  PromptSurfaceInteraction get interaction;

  Future<PromptInputEvent> nextEvent();

  void present(PresentationProjection projection);
}
