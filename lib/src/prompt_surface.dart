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

/// A decoded event carrying renderer-owned transport-arbitration evidence.
///
/// Input may already have been emitted by the transport before a component
/// enters a temporary input-owning layer such as a cron preview. Because
/// asynchronous queues can deliver that older input only after ownership
/// begins, delivery time alone cannot decide ownership. The surface therefore
/// stamps the decoded event with whether the underlying transport emission
/// occurred while the ownership layer was active. Behavior unwraps the event
/// for ordinary editing; ownership-aware loops may inspect the stamp before
/// unwrapping.
final class PromptInputOwnershipEvent extends PromptInputEvent {
  const PromptInputOwnershipEvent(
    this.event, {
    required this.emittedDuringInputOwnership,
  });

  final PromptInputEvent event;
  final bool emittedDuringInputOwnership;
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

/// The workflow stage one cron projection belongs to.
enum CronProjectionStage { entry, review }

/// The semantic kind of one cron notice occurrence.
enum CronNoticeKind {
  /// Guidance or stage information: review openings, preview reports and
  /// action announcements.
  hint,

  /// A validation failure or an input rejection.
  warning,
}

/// The presentation facts of one cron field cell the renderer needs.
///
/// Behavior owns the schema semantics; this immutable shape carries only
/// what presentation must announce. Measurement, glyphs, width and caret
/// placement never appear here: they belong to theme-owned rendering.
final class CronCellPresentation {
  const CronCellPresentation({
    required this.name,
    required this.position,
    required this.total,
    required this.rangeCue,
    required this.optional,
  });

  final String name;
  final int position;
  final int total;
  final String rangeCue;
  final bool optional;
}

/// Submission-attempt evidence carried with the current cron projection.
final class CronSubmission {
  const CronSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable and workflow state of a cron input.
///
/// Exactly one shape covers the whole workflow because the stages share the
/// session frame: the rich field-cell entry carries [cells], [carets],
/// [focus] and [cellSchema]; line editing (linear entry, review entry in
/// either interaction, and the non-preview shared text contract) carries
/// [lineText], [lineCaret] and [lineLength]. One-shot occurrences — opening
/// guidance, notices, transcript help and preview reports — ride the
/// projection they precede so presentation order is preserved exactly.
final class CronProjection extends PresentationProjection {
  const CronProjection({
    required this.label,
    required this.stage,
    this.reviewDraft,
    this.cells,
    this.carets,
    this.focus = 0,
    this.cellSchema,
    this.lineText,
    this.lineCaret = 0,
    this.lineLength = 0,
    this.lineContainsPaste = false,
    this.notice,
    this.noticeKind,
    this.helpTranscript,
    this.help,
    this.helpActive = false,
    this.validation,
    this.submission,
    this.openingNotices,
    this.reportInstants,
    this.textContract = false,
    this.previewRunning,
  });

  final DisplayText label;
  final CronProjectionStage stage;

  /// The retained expression while the review stage is open.
  final String? reviewDraft;

  /// Rich field-cell entry state: cell drafts, per-cell caret grapheme
  /// offsets and the focused cell index.
  final List<String>? cells;
  final List<int>? carets;
  final int focus;
  final List<CronCellPresentation>? cellSchema;

  /// Line-editing state. A null [lineText] means this projection carries no
  /// editable echo, so stage hints and reports never echo a stale draft.
  final String? lineText;
  final int lineCaret;
  final int lineLength;
  final bool lineContainsPaste;

  /// A one-shot notice occurrence preceding this projection's editable
  /// rendering, with its semantic kind.
  final String? notice;
  final CronNoticeKind? noticeKind;

  /// A one-shot transcript help occurrence (the linear `/help` command).
  final String? helpTranscript;

  /// Modal help content and whether modal help currently owns painting.
  final List<DisplayText>? help;
  final bool helpActive;

  /// The current validation message of the shared-text-contract entry.
  final DisplayText? validation;

  /// Submission-attempt evidence for transcript recording.
  final CronSubmission? submission;

  /// Opening guidance notices emitted when a workflow opens.
  final List<String>? openingNotices;

  /// Matching-preview instant rows reported as data.
  final List<String>? reportInstants;

  /// Whether this projection belongs to the non-preview shared single-line
  /// text contract rather than the cron workflow.
  final bool textContract;

  /// Whether a matching preview is currently consuming input. Null carries
  /// no change; behavior sets it only when preview input ownership starts
  /// or ends. Input during a preview follows the preview contract rather
  /// than editing semantics, so presentation must not end editable lines
  /// for it.
  final bool? previewRunning;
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
