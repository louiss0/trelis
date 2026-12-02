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

  /// The DEL byte specifically, when a legacy family must distinguish it from
  /// Ctrl+H while still treating both as Backspace editing gestures.
  backspaceDelete,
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

/// A live textual preview of the current draft, as the rows it is read as.
///
/// Previews are component-owned interpretations of the draft: the parsed
/// value or the reason no preview is available. Rendering owns their
/// measurement, colour and placement.
final class TextInputPreview {
  const TextInputPreview({required this.rows, required this.unavailable});

  final List<DisplayText> rows;

  /// Whether the preview withdraws interpretation rather than offering one.
  final bool unavailable;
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
    this.preview,
    this.previewFresh = false,
    this.entryEnd = false,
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

  /// The live preview of the current draft, when the component contract
  /// includes one. Rich interaction rewrites preview rows inside the live
  /// region on every repaint; linear interaction appends them only when
  /// [previewFresh] reports a draft change.
  final TextInputPreview? preview;

  /// Whether the draft changed in the event this projection answers. Linear
  /// preview output is a transcript event tied to change, never to caret
  /// movement or key echo.
  final bool previewFresh;

  /// Whether the key this projection answers ended the editable row before
  /// the behavior resolved the entry. Rendering owns the line ending because
  /// command and interception semantics decide whether Enter is editor input
  /// at all; transport decoding never writes it as a side effect.
  final bool entryEnd;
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

/// The workflow phase of secret entry.
///
/// Secret entry first collects the hidden draft and then routes through the
/// action stage (submit, edit, clear, help, cancel). The phase is presentation
/// structure rather than private data: it never carries the secret itself.
enum SecretInputPhase { entry, action }

/// The semantic kind of one secret-entry presentation notice.
///
/// Behavior reports what happened in task language; rendering owns how the
/// kind is styled, coloured and sequenced. None of these kinds ever carry
/// private draft content.
enum SecretInputNoticeKind {
  /// A protected-channel rejection before editing, such as an unpasteable
  /// frame or an oversized paste.
  editorWarning,

  /// Submission requirements were not satisfied; editing may recover.
  validationFailure,

  /// The action entry did not name one of the listed actions.
  actionWarning,

  /// The action-route help response.
  actionGuidance,
}

/// Submission-attempt evidence for secret entry.
///
/// Intentionally carries no value, no length, no caret and no paste
/// provenance: secret submission evidence records that an attempt happened in
/// a phase, never the secret or its undisclosed metadata.
final class SecretInputSubmission {
  const SecretInputSubmission(this.phase);

  final SecretInputPhase phase;
}

/// One secret-entry presentation notice submitted with a projection.
final class SecretInputNotice {
  const SecretInputNotice(this.kind, this.text);

  final SecretInputNoticeKind kind;
  final DisplayText text;
}

/// The current presentation state of secret entry.
///
/// Secret projections are disclosure-safe by construction: they never carry
/// the draft, its length, its caret or its paste provenance. The only draft
/// fact a projection may carry is [maskedLength], the asterisk count the
/// masking contract intentionally discloses.
final class SecretInputProjection extends PresentationProjection {
  const SecretInputProjection({
    required this.label,
    required this.phase,
    this.echoSecret = false,
    this.maskedLength,
    this.actionPrompt = false,
    this.notice,
    this.help,
    this.helpActive = false,
    this.submission,
  });

  final DisplayText label;

  /// The workflow phase this projection presents.
  final SecretInputPhase phase;

  /// Whether this presentation is a draft echo point. Hidden entry echoes no
  /// content; the fact matters only when the masking contract discloses
  /// length, and to transcript evidence of the current view.
  final bool echoSecret;

  /// The disclosed asterisk count when the masking contract is enabled;
  /// null whenever masking is off. Never the draft itself.
  final int? maskedLength;

  /// Whether the action-route prompt is presented with this projection.
  final bool actionPrompt;

  /// A one-shot presentation notice produced by the event this projection
  /// answers, such as a paste rejection or a validation failure.
  final SecretInputNotice? notice;

  final List<DisplayText>? help;
  final bool helpActive;
  final SecretInputSubmission? submission;
}

/// The semantic kind of one protected-URL-entry presentation notice.
///
/// Behavior reports what happened in task language; rendering owns how the
/// kind is styled, coloured and sequenced. Neither kind ever carries draft
/// content.
enum URLInputNoticeKind {
  /// A protected-channel rejection before editing, such as an unpasteable
  /// frame.
  editorWarning,

  /// Submission validation failed; editing may recover with the draft
  /// retained.
  validationFailure,
}

/// Submission-attempt evidence for protected URL entry.
///
/// Intentionally carries no value, no length, no caret and no paste
/// provenance: the draft is protected to avoid disclosing embedded
/// credentials, so submission evidence records only that an attempt happened.
final class URLInputSubmission {
  const URLInputSubmission();
}

/// One protected-URL presentation notice submitted with a projection.
final class URLInputNotice {
  const URLInputNotice(this.kind, this.text);

  final URLInputNoticeKind kind;
  final DisplayText text;
}

/// The current presentation state of protected URL entry.
///
/// URL projections are disclosure-safe by construction: they never carry the
/// draft, its length, its caret or its paste provenance, because the draft
/// may embed credentials.
final class URLInputProjection extends PresentationProjection {
  const URLInputProjection({
    required this.label,
    this.echoEntry = false,
    this.notice,
    this.help,
    this.helpActive = false,
    this.submission,
  });

  final DisplayText label;

  /// Whether this presentation is an entry echo point. Hidden entry echoes
  /// no content; the fact matters only to transcript evidence of the current
  /// view.
  final bool echoEntry;

  /// A one-shot presentation notice produced by the event this projection
  /// answers, such as a paste rejection or a validation failure.
  final URLInputNotice? notice;

  final List<DisplayText>? help;
  final bool helpActive;
  final URLInputSubmission? submission;
}

/// The kind of one immutable tag-input presentation fact.
enum TagInputProjectionKind {
  /// The stage opening: task title plus interaction guidance.
  opening,

  /// A semantic collection or workflow notice.
  notice,

  /// One numbered accepted-tag listing row.
  listEntry,
}

/// The semantic kind of a tag-input notice. Rendering owns placement,
/// structure, colour and width; behavior reports only what happened.
enum TagInputNoticeKind {
  finishFocused,
  finishBlocked,
  focused,
  editing,
  removed,
  draftDiscarded,
  invalidSelection,
  emptyTag,
  unsupportedPunctuation,
  invalidCombiningMark,
  tooLong,
  validationFailure,
  duplicate,
  added,
  selectionPrompt,
}

/// One tag-input notice submitted with a projection.
final class TagInputNotice {
  const TagInputNotice(this.kind, this.text);

  final TagInputNoticeKind kind;
  final DisplayText text;
}

/// The current collection state and one presentation fact of tag input.
///
/// The mutable draft itself is presented by the composed line editor's
/// [TextInputProjection]; this projection carries the accepted-tag collection
/// and the semantic row produced by the current behavior step. It is immutable
/// and contains no geometry, colour, glyph or terminal ownership facts.
final class TagInputProjection extends PresentationProjection {
  TagInputProjection({
    required this.label,
    required this.kind,
    required List<String> tags,
    this.title,
    this.guidance,
    this.notice,
    this.tagIndex,
  }) : tags = List.unmodifiable(tags);

  final DisplayText label;
  final TagInputProjectionKind kind;
  final List<String> tags;

  /// Opening title and guidance when [kind] is
  /// [TagInputProjectionKind.opening].
  final DisplayText? title;
  final DisplayText? guidance;

  /// The semantic notice when [kind] is [TagInputProjectionKind.notice].
  final TagInputNotice? notice;

  /// The zero-based accepted tag index when [kind] is
  /// [TagInputProjectionKind.listEntry].
  final int? tagIndex;
}

/// The kind of one immutable masked-input presentation fact.
enum MaskedInputProjectionKind {
  /// A stage opening with a title and body.
  opening,

  /// A stage heading.
  heading,

  /// Compact interaction guidance.
  hint,

  /// A warning or validation notice.
  warning,

  /// An ordinary transcript row.
  line,

  /// The current template-constrained draft view.
  draft,

  /// The fixed-template opening, compact hint and first draft view as one
  /// presentation fact so rendering can apply the structure-dependent order.
  fixedOpening,
}

/// The semantic category of a masked-input row.
enum MaskedInputNoticeKind {
  workflowGuidance,
  state,
  selection,
  invalidMask,
  ambiguousValue,
  invalidChoice,
  invalidSlot,
  requiredIncomplete,
  pasteRejected,
  pasteResolution,
  ambiguityReopened,
  workLimit,
}

/// One width-independent piece of the masked draft.
final class MaskedInputDraftPiece {
  const MaskedInputDraftPiece.literal(this.text)
    : slotIndex = null,
      slotValue = null,
      slotDescription = null,
      focused = false;

  const MaskedInputDraftPiece.slot({
    required this.text,
    required this.slotIndex,
    required this.slotValue,
    required this.slotDescription,
    required this.focused,
  });

  /// The inline text of this piece; a focused slot includes its brackets.
  final String text;

  /// Null for literal formatting; otherwise the zero-based slot index.
  final int? slotIndex;
  final String? slotValue;
  final String? slotDescription;
  final bool focused;

  bool get isLiteral => slotIndex == null;
}

/// The immutable draft facts needed to render a masked value at any width.
final class MaskedInputDraftView {
  MaskedInputDraftView({
    required this.templateName,
    required List<MaskedInputDraftPiece> pieces,
    required this.slotCount,
    required this.focus,
    required this.focusCue,
  }) : pieces = List.unmodifiable(pieces);

  final String templateName;
  final List<MaskedInputDraftPiece> pieces;
  final int slotCount;
  final int focus;
  final String focusCue;

  bool get caretAtEnd => focus >= slotCount;
}

/// One masked-input presentation fact.
///
/// Behavior supplies semantic rows and immutable draft facts. Rendering owns
/// structure, colour, width-dependent wrapping and terminal output ownership.
final class MaskedInputProjection extends PresentationProjection {
  const MaskedInputProjection({
    required this.label,
    required this.kind,
    this.noticeKind = MaskedInputNoticeKind.state,
    this.text,
    this.title,
    this.body,
    this.draft,
  });

  final DisplayText label;
  final MaskedInputProjectionKind kind;
  final MaskedInputNoticeKind noticeKind;
  final DisplayText? text;
  final DisplayText? title;
  final DisplayText? body;
  final MaskedInputDraftView? draft;
}

/// The narrow surface available to component behavior for one active period.
abstract interface class PromptSurface {
  PromptSurfaceInteraction get interaction;

  Future<PromptInputEvent> nextEvent();

  void present(PresentationProjection projection);
}
