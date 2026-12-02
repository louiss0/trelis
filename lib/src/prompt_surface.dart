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

  /// The gesture was spelled out as a declaration rather than captured from
  /// input. Transport decoding never produces this provenance; only capture
  /// behavior assembling a declaration carries it in a projection.
  declared,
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

/// One logical gesture in a key-capture review state, with the provenance
/// the capture or declaration established.
final class KeyCaptureGestureFact {
  const KeyCaptureGestureFact(
    this.key, {
    this.modifiers = const {},
    required this.provenance,
  });

  final String key;
  final Set<PromptKeyModifier> modifiers;
  final PromptGestureProvenance provenance;
}

/// What one key-capture interaction step just did, carried on the projection
/// submitted immediately after it happened.
///
/// Capture workflows are eventful: arming a capture, cancelling it, capturing
/// or rejecting a gesture, editing the review and refusing a submission each
/// produce distinct presentation output. The occurrence records the semantic
/// step so session rendering can present it without guessing from state
/// diffs; the workflow state itself is carried alongside it.
sealed class KeyCaptureOccurrence {
  const KeyCaptureOccurrence();
}

/// Capture was armed for exactly one candidate gesture.
final class KeyCaptureArmedOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureArmedOccurrence();
}

/// An armed capture was cancelled and the review kept its state.
final class KeyCaptureCancelledOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureCancelledOccurrence();
}

/// A candidate gesture was captured into the review. [ambiguous] records
/// whether the capture stream could not identify all modifiers.
final class KeyCaptureCapturedOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureCapturedOccurrence({this.ambiguous = false});

  final bool ambiguous;
}

/// A candidate input could not be represented as a logical gesture.
final class KeyCaptureUnavailableOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureUnavailableOccurrence();
}

/// The reviewed gestures were edited without a new capture (remove/clear).
final class KeyCaptureReviewEditedOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureReviewEditedOccurrence();
}

/// Declaration entry opened; the declaration editing round follows.
final class KeyCaptureDeclarationPromptOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureDeclarationPromptOccurrence();
}

/// Declaration entry finished. [error] is the rejection reason when the
/// declaration could not be accepted; null means the declaration entered
/// the review.
final class KeyCaptureDeclarationResolvedOccurrence
    extends KeyCaptureOccurrence {
  const KeyCaptureDeclarationResolvedOccurrence(this.error);

  final String? error;
}

/// Declaration entry backed out without changing the review.
final class KeyCaptureDeclarationCancelledOccurrence
    extends KeyCaptureOccurrence {
  const KeyCaptureDeclarationCancelledOccurrence();
}

/// Submission was refused because the review is empty.
final class KeyCaptureSubmitEmptyOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureSubmitEmptyOccurrence();
}

/// Submission was refused because observation is required and at least one
/// reviewed gesture is not observed.
final class KeyCaptureSubmitObservationOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureSubmitObservationOccurrence();
}

/// Linear input submitted text that is not an action command.
final class KeyCaptureNotACommandOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureNotACommandOccurrence();
}

/// The current editable state of one linear command or declaration entry
/// inside a capture workflow. Null when no editing round is active.
final class KeyCaptureEditorState {
  const KeyCaptureEditorState({
    required this.beforeCaret,
    required this.afterCaret,
    required this.caret,
    required this.length,
    this.containsPaste = false,
  });

  final DisplayText beforeCaret;
  final DisplayText afterCaret;
  final int caret;
  final int length;
  final bool containsPaste;
}

/// The current state of a keypress capture workflow.
final class KeyCaptureProjection extends PresentationProjection {
  const KeyCaptureProjection({
    required this.label,
    required this.gestures,
    this.armed = false,
    this.editor,
    this.help,
    this.helpActive = false,
    this.occurrence,
  });

  final DisplayText label;

  /// The reviewed gestures in order. Keypress keeps at most one.
  final List<KeyCaptureGestureFact> gestures;

  /// Whether exactly one raw capture is armed.
  final bool armed;

  /// The active linear editing round's state, when one is open.
  final KeyCaptureEditorState? editor;

  final List<DisplayText>? help;
  final bool helpActive;

  /// What the step that produced this projection did, when presentation
  /// output depends on the step rather than only the state.
  final KeyCaptureOccurrence? occurrence;
}

/// One edge-triggered keybind notice: a refusal or rejection written below
/// the editable region before the region repaints.
final class KeybindNotice {
  const KeybindNotice(this.message);

  final String message;
}

/// The current state of a keybind symbol-cell workflow.
final class KeybindProjection extends PresentationProjection {
  const KeybindProjection({
    required this.label,
    required this.cells,
    required this.focus,
    required this.modifierCells,
    this.help,
    this.helpActive = false,
    this.notice,
  });

  final DisplayText label;

  /// The ordered cell selections; null marks an unset cell.
  final List<String?> cells;

  /// The focused cell index.
  final int focus;

  /// The size of the leading modifier-cell region.
  final int modifierCells;

  final List<DisplayText>? help;
  final bool helpActive;

  /// The notice this step produced, when presentation output depends on the
  /// step rather than only the state.
  final KeybindNotice? notice;
}

/// Editor-round `/help` output: exact command-aware component help printed
/// inline while the round keeps editing.
final class KeyCaptureEditorHelpOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureEditorHelpOccurrence(this.text);

  final String text;
}

/// One editing-round notice such as a paste rejection.
final class KeyCaptureEditorNoticeOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureEditorNoticeOccurrence(this.message);

  final String message;
}

/// Modal help in the rich action stage was dismissed.
final class KeyCaptureHelpDismissedOccurrence extends KeyCaptureOccurrence {
  const KeyCaptureHelpDismissedOccurrence();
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

/// The narrow surface available to component behavior for one active period.
abstract interface class PromptSurface {
  PromptSurfaceInteraction get interaction;

  Future<PromptInputEvent> nextEvent();

  void present(PresentationProjection projection);
}
