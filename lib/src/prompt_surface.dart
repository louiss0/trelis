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

  /// The F2 function key: color entry uses it to cycle free-text, RGB-cell
  /// and HSL-cell modes. Components that do not act on it ignore it safely.
  f2,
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

/// The logical focus of a rich slider workflow.
enum SliderControlFocus { slider, edit, submit }

/// The logical focus of a rich range-slider workflow.
enum RangeSliderControlFocus { lower, upper, editLower, editUpper, submit }

/// Which endpoint or confirmation stage a slider-family editor is entering.
enum SliderEditorEndpoint { value, lower, upper, review }

/// The current editable state owned by slider-family behavior.
///
/// This is task state only: it contains no glyph, width, colour, geometry or
/// terminal-measurement facts.
final class SliderEditorProjection {
  const SliderEditorProjection({
    required this.endpoint,
    required this.editable,
    required this.caret,
    required this.length,
    this.help,
    this.helpActive = false,
  });

  final SliderEditorEndpoint endpoint;
  final TextInputEditableRegion editable;
  final int caret;
  final int length;
  final List<DisplayText>? help;
  final bool helpActive;
}

/// The current logical state of one exact decimal slider.
final class SliderProjection extends PresentationProjection {
  const SliderProjection({
    required this.label,
    required this.minimum,
    required this.maximum,
    required this.step,
    required this.value,
    required this.focus,
    this.precision,
    this.units,
    this.editor,
    this.validation,
    this.message,
    this.messageIsWarning = false,
    this.help,
    this.helpActive = false,
  });

  final DisplayText label;
  final String minimum;
  final String maximum;
  final String step;
  final String value;
  final SliderControlFocus focus;
  final int? precision;
  final String? units;
  final SliderEditorProjection? editor;
  final DisplayText? validation;
  final DisplayText? message;
  final bool messageIsWarning;
  final List<DisplayText>? help;
  final bool helpActive;
}

/// The current logical state of one exact decimal range slider.
final class RangeSliderProjection extends PresentationProjection {
  const RangeSliderProjection({
    required this.label,
    required this.minimum,
    required this.maximum,
    required this.step,
    required this.minimumGap,
    required this.lower,
    required this.upper,
    required this.focus,
    this.precision,
    this.units,
    this.editor,
    this.validation,
    this.message,
    this.messageIsWarning = false,
    this.help,
    this.helpActive = false,
  });

  final DisplayText label;
  final String minimum;
  final String maximum;
  final String step;
  final String minimumGap;
  final String lower;
  final String upper;
  final RangeSliderControlFocus focus;
  final int? precision;
  final String? units;
  final SliderEditorProjection? editor;
  final DisplayText? validation;
  final DisplayText? message;
  final bool messageIsWarning;
  final List<DisplayText>? help;
  final bool helpActive;
}

/// The linear workflow stage a multiline editing session is presenting.
///
/// Rich interaction edits one multi-line draft directly and stays in
/// [MultilineEditStage.line]. Linear interaction enters lines one at a time
/// and may prompt for a line number, a removal confirmation or replacement
/// line content as part of its command workflow.
enum MultilineEditStage { line, lineNumber, removeConfirmation, lineEdit }

/// One ordered presentation occurrence a multiline projection carries.
///
/// These are semantic workflow facts — a command prompt, a refusal, a
/// validation notice or a listed line — never rendering instructions. How
/// they are written (or whether they are written at all) belongs to the
/// interpreting session adapter and differs between rich and linear
/// interaction.
sealed class MultilinePresentationEvent {
  const MultilinePresentationEvent();
}

/// One line of the accumulated answer reported by the `/list` command.
final class MultilineListEntryEvent extends MultilinePresentationEvent {
  const MultilineListEntryEvent(this.index, this.text, {this.closes = false});

  /// The one-based line number within the accumulated answer.
  final int index;
  final String text;

  /// Whether this is the final listed line.
  final bool closes;
}

/// The command workflow asks which line to edit, insert before or remove.
final class MultilineLineNumberPromptEvent extends MultilinePresentationEvent {
  const MultilineLineNumberPromptEvent();
}

/// The entered line number was not a valid target for the command.
final class MultilineInvalidLineNumberEvent extends MultilinePresentationEvent {
  const MultilineInvalidLineNumberEvent();
}

/// The command workflow asks for removal confirmation of [line].
final class MultilineRemoveConfirmationEvent
    extends MultilinePresentationEvent {
  const MultilineRemoveConfirmationEvent(this.line);

  /// The one-based line number whose removal is being confirmed.
  final int line;
}

/// The command workflow asks for replacement line content.
final class MultilineEditLinePromptEvent extends MultilinePresentationEvent {
  const MultilineEditLinePromptEvent();
}

/// A command was entered where line content was expected.
final class MultilineQuoteCommandsEvent extends MultilinePresentationEvent {
  const MultilineQuoteCommandsEvent();
}

/// Validation refused the finished answer; the draft survives.
final class MultilineValidationEvent extends MultilinePresentationEvent {
  const MultilineValidationEvent(this.message);

  final String message;
}

/// A submitted line exceeded the length budget; the draft survives.
final class MultilineValueRejectionEvent extends MultilinePresentationEvent {
  const MultilineValueRejectionEvent(this.message);

  final String message;
}

/// Insertion would have exceeded the length budget.
final class MultilineInsertionRejectionEvent
    extends MultilinePresentationEvent {
  const MultilineInsertionRejectionEvent(this.message);

  final String message;
}

/// Pasted data was rejected before editing.
final class MultilinePasteRejectionEvent extends MultilinePresentationEvent {
  const MultilinePasteRejectionEvent(this.message);

  final String message;
}

/// Linear `/help` output presented as one committed stage event rather than
/// modal help.
final class MultilineLinearHelpEvent extends MultilinePresentationEvent {
  const MultilineLinearHelpEvent(this.text);

  final String text;
}

/// Submission-attempt evidence carried with the current multiline projection.
final class MultilineSubmission {
  const MultilineSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable state of a multiline input.
///
/// In rich interaction [draft] is the whole multi-line answer. In linear
/// interaction it is the current line or command-stage entry, while the
/// accumulated lines remain component workflow state. The projection carries
/// no geometry, ownership or terminal facts.
final class MultilineProjection extends PresentationProjection {
  const MultilineProjection({
    required this.label,
    required this.draft,
    required this.caret,
    required this.length,
    this.stage = MultilineEditStage.line,
    this.events = const [],
    this.validation,
    this.help,
    this.helpActive = false,
    this.action = 0,
    this.announceAction = false,
    this.presentsView = true,
    this.containsPaste = false,
    this.submission,
  });

  final DisplayText label;

  /// The current draft text. Newlines are draft data in rich interaction,
  /// so this is the raw draft rather than a display-safe single line: the
  /// interpreting renderer performs line splitting and display escaping.
  final String draft;

  /// Caret position within the draft, in grapheme clusters.
  final int caret;

  /// Draft length in grapheme clusters.
  final int length;

  /// The linear workflow stage this view belongs to.
  final MultilineEditStage stage;

  /// Ordered presentation occurrences to commit before this view.
  final List<MultilinePresentationEvent> events;

  /// Caller validation or constraint text currently presented, if any.
  final DisplayText? validation;

  /// Help content currently presented, if any.
  final List<DisplayText>? help;
  final bool helpActive;

  /// The rich tab-selected action: 0 edit, 1 finish, 2 insert tab.
  final int action;

  /// Whether this emission announces the current action selection.
  final bool announceAction;

  /// Whether this emission re-presents the editable view. Validation-only
  /// emissions commit their events without repainting the draft.
  final bool presentsView;
  final bool containsPaste;
  final MultilineSubmission? submission;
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

/// The entry mode of one color input projection.
enum ColorInputMode {
  /// Free-text CSS color entry.
  text,

  /// RGB field-cell entry (red, green, blue, optional alpha).
  rgb,

  /// HSL field-cell entry (hue, saturation, lightness, optional alpha).
  hsl,
}

/// The presentation facts of one color field cell the renderer needs.
///
/// Behavior owns the schema semantics; this immutable shape carries only
/// what presentation must announce. Measurement, glyphs, width and caret
/// placement never appear here: they belong to theme-owned rendering.
final class ColorCellPresentation {
  const ColorCellPresentation({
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

/// Submission-attempt evidence carried with the current color projection.
final class ColorInputSubmission {
  const ColorInputSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable and workflow state of a color input.
///
/// One shape covers both entry modes because they share the session frame:
/// free-text entry carries [lineText], [lineCaret] and [lineLength]; RGB/HSL
/// field-cell entry carries [cells], [carets], [focus] and [cellSchema]. The
/// live preview rows, validation, notices, modal help and one-shot opening
/// or transcript occurrences ride the same projection so presentation order
/// is preserved exactly.
final class ColorInputProjection extends PresentationProjection {
  const ColorInputProjection({
    required this.label,
    required this.mode,
    this.lineText,
    this.lineCaret = 0,
    this.lineLength = 0,
    this.lineContainsPaste = false,
    this.cells,
    this.carets,
    this.focus = 0,
    this.cellSchema,
    this.previewRows,
    this.previewUnavailable = false,
    this.validation,
    this.notice,
    this.helpTranscript,
    this.help,
    this.helpActive = false,
    this.submission,
    this.openingNotices,
    this.entryEnd = false,
  });

  final DisplayText label;
  final ColorInputMode mode;

  /// Free-text line-editing state. A null [lineText] means this projection
  /// carries no editable echo.
  final String? lineText;
  final int lineCaret;
  final int lineLength;
  final bool lineContainsPaste;

  /// RGB/HSL field-cell entry state: cell drafts, per-cell caret grapheme
  /// offsets and the focused cell index.
  final List<String>? cells;
  final List<int>? carets;
  final int focus;
  final List<ColorCellPresentation>? cellSchema;

  /// The live color preview rows and whether the preview withdraws
  /// interpretation rather than offering one.
  final List<DisplayText>? previewRows;
  final bool previewUnavailable;

  /// The current validation message.
  final DisplayText? validation;

  /// A one-shot notice occurrence preceding this projection's editable
  /// rendering.
  final String? notice;

  /// A one-shot transcript help occurrence (the linear `/help` command).
  final String? helpTranscript;

  /// Modal help content and whether modal help currently owns painting.
  final List<DisplayText>? help;
  final bool helpActive;

  /// Submission-attempt evidence for transcript recording.
  final ColorInputSubmission? submission;

  /// Opening guidance notices emitted when a workflow opens.
  final List<String>? openingNotices;

  /// Whether this projection ends the editable row after an accepted entry,
  /// as the shared editor's Enter line ending does.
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

/// What one date-input projection cycle stages.
///
/// The cycle is a behavioral fact about what happened since the previous
/// projection. Rendering owns how the editable line, stage presentation and
/// notices are ordered into bytes or transcript rows.
enum DateInputCycle {
  /// A keystroke edited or repainted the active field without staging.
  fieldEdit,

  /// The editable line ended, then the stage re-presented: focus movement,
  /// adjustment, submission failure or a completed entry advance.
  stageTransition,

  /// The stage re-presented without an additional editable-line ending, as
  /// after Enter already ended the line or after a formatted draft reload.
  stageContinuation,

  /// An editing-time message wrote inside the active edit without ending the
  /// editable line, such as a paste-scope or slash refusal.
  inEditNotice,

  /// The editor refused input with its own warning and editing continued.
  editRefusal,

  /// A syntactically valid date entered the explicit review workflow.
  review,
}

/// The workflow stage a date-input projection presents.
enum DateInputStage { entry, review }

/// The explicit calendar system interpreted by date behavior.
enum DateInputCalendarSystem { gregorian, buddhist }

/// The explicit digit repertoire interpreted by date behavior.
enum DateInputDigitRepertoire { ascii, thai, arabicIndic }

/// The explicit field order interpreted by date behavior.
enum DateInputFieldOrderProjection { dayMonthYear, monthDayYear, yearMonthDay }

/// The review action currently focused in rich review interaction.
enum DateInputReviewAction { edit, submit }

/// Typed calendar state carried by a date-input projection.
///
/// The valid-date fields are present once a draft has parsed successfully;
/// before that the projection still carries the active calendar, order and
/// digit repertoire but no false date value.
final class DateInputCalendarState {
  const DateInputCalendarState({
    required this.calendar,
    required this.digits,
    required this.order,
    this.inputYear,
    this.month,
    this.day,
    this.prolepticYear,
    this.isoDate,
  });

  final DateInputCalendarSystem calendar;
  final DateInputDigitRepertoire digits;
  final DateInputFieldOrderProjection order;
  final int? inputYear;
  final int? month;
  final int? day;
  final int? prolepticYear;
  final String? isoDate;
}

/// Submission-attempt evidence carried with a date-input projection.
final class DateInputSubmission {
  const DateInputSubmission({
    required this.value,
    required this.isLiteral,
    required this.containsPaste,
  });

  final String value;
  final bool isLiteral;
  final bool containsPaste;
}

/// The current editable and workflow state of a date input.
final class DateInputProjection extends PresentationProjection {
  const DateInputProjection({
    required this.label,
    required this.formatDescription,
    required this.cycle,
    required this.stage,
    required this.calendarState,
    required this.draftText,
    required this.focusLabel,
    required this.editable,
    required this.caret,
    required this.length,
    this.reviewAction,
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
  final String formatDescription;
  final DateInputCycle cycle;
  final DateInputStage stage;
  final DateInputCalendarState calendarState;

  /// The whole current date draft as the workflow composes it.
  final String draftText;

  /// The focused field or control label for stage presentations.
  final String focusLabel;
  final TextInputEditableRegion editable;
  final int caret;
  final int length;

  /// The focused review action when [stage] is review in rich interaction.
  final DateInputReviewAction? reviewAction;

  /// A stage message written before the stage re-presentation.
  final DisplayText? preStageNotice;

  /// A stage message written after the stage re-presentation.
  final DisplayText? postStageNotice;

  /// A submission validation failure or editing refusal.
  final DisplayText? validation;

  /// A valid-date review message written before review acceptance completes.
  final DisplayText? review;
  final List<DisplayText>? help;
  final bool helpActive;
  final bool containsPaste;
  final DateInputSubmission? submission;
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

/// The semantic tone of one presentation line a tree, ordering or query
/// projection commits.
///
/// Behavior reports what the line is in task language; rendering owns the
/// colour, glyph and placement each tone receives.
enum ProjectionLineTone {
  /// Ordinary body or guidance content.
  body,

  /// Compact state or guidance reporting.
  muted,

  /// A refusal, validation failure or rejection.
  warning,

  /// An acceptance or successful mutation report.
  success,
}

/// The presentation classification of one committed line.
enum ProjectionLineEvent {
  /// Ordinary body content.
  body,

  /// A refusal or validation notice.
  warning,

  /// An outcome line.
  result,

  /// A state report.
  state,
}

/// One ordered presentation line a tree, ordering or query behavior commits
/// before or instead of repainting its frame.
///
/// These are semantic workflow facts — a stage prompt, a refusal, a move
/// report or an acceptance — never rendering instructions. How the line is
/// written belongs to the interpreting session adapter and differs between
/// rich and linear interaction exactly as the legacy implementations differ.
final class ProjectionLineOccurrence {
  const ProjectionLineOccurrence(
    this.text, {
    this.tone = ProjectionLineTone.body,
    this.event = ProjectionLineEvent.body,
    this.closes = false,
    this.compact = false,
  });

  final String text;
  final ProjectionLineTone tone;
  final ProjectionLineEvent event;
  final bool closes;
  final bool compact;
}

/// The expansion facts of one tree row the renderer needs.
enum TreeRowDisclosure { leaf, expanded, collapsed, childrenUnavailable }

/// The presentation facts of one visible tree row.
///
/// The reference is the preorder position assigned once when the behavior
/// opens; it stays stable while branches open and close. Expansion never
/// implies selectability, and every fact stays separate so rendering can
/// choose markers, glyphs and placement.
final class TreeProjectionRow {
  const TreeProjectionRow({
    required this.reference,
    required this.pathLabels,
    required this.disclosure,
    required this.selectable,
    required this.current,
    this.childrenUnavailableReason,
    this.disabledReason,
    this.isDefault = false,
    this.focused = false,
  });

  /// The source-stable preorder reference of this node.
  final int reference;

  /// The node labels from the root to this node, in order.
  final List<DisplayText> pathLabels;

  final TreeRowDisclosure disclosure;
  final bool selectable;

  /// Whether every node in the path still satisfies the currentness check.
  final bool current;
  final DisplayText? childrenUnavailableReason;
  final DisplayText? disabledReason;
  final bool isDefault;
  final bool focused;

  /// The full path rendered as one label.
  String get pathText => pathLabels.map((label) => label.value).join(' / ');
}

/// The workflow stage a tree projection presents.
enum TreeProjectionStage { navigating, referenceEntry }

/// Submission-attempt evidence carried with a tree projection.
final class TreeSubmission<T> {
  const TreeSubmission({
    required this.reference,
    required this.value,
    required this.accepted,
  });

  /// The source-stable reference of the attempted node.
  final int reference;
  final T value;
  final bool accepted;
}

/// The current behavior state of a TreeSelect prompt.
///
/// The projection carries semantic tree facts only — source-stable references,
/// disclosure state, selectability, staleness, the current path, focus, entry
/// editing state, help and submission evidence — and no geometry, glyph,
/// colour or terminal placement facts.
final class TreeProjection<T> extends PresentationProjection {
  const TreeProjection({
    required this.label,
    required this.rows,
    required this.nodeCount,
    required this.focusReference,
    required this.currentPathLabels,
    required this.stage,
    this.defaultReference = 0,
    this.defaultPathLabels = const [],
    this.defaultSelectable = true,
    this.defaultAvailable = true,
    this.defaultCurrent = true,
    this.entry,
    this.caret = 0,
    this.entryLength = 0,
    this.containsPaste = false,
    this.entryVisible = true,
    this.redrawFrame = false,
    this.occurrences = const [],
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
  });

  final DisplayText label;

  /// The rows the current interaction form displays, already scoped: the
  /// expanded visible rows in rich interaction, the current-path rows in
  /// linear interaction.
  final List<TreeProjectionRow> rows;

  /// The total preorder node count, including rows not currently displayed.
  final int nodeCount;

  /// The source-stable reference of the focused node, or zero.
  final int focusReference;

  /// The labels of the current linear path, empty at the root.
  final List<DisplayText> currentPathLabels;

  final TreeProjectionStage stage;

  /// Default-node facts for linear presentation; zero reference means none.
  final int defaultReference;
  final List<DisplayText> defaultPathLabels;
  final bool defaultSelectable;
  final bool defaultAvailable;
  final bool defaultCurrent;

  /// The linear editable entry, present only in interaction forms that edit.
  final TextInputEditableRegion? entry;
  final int caret;
  final int entryLength;
  final bool containsPaste;
  final bool entryVisible;

  /// Whether the frame should be painted again after the occurrences.
  final bool redrawFrame;

  /// Ordered presentation lines to commit for this emission.
  final List<ProjectionLineOccurrence> occurrences;

  final List<DisplayText>? help;
  final bool helpActive;
  final List<DisplayText>? transcriptHelp;
  final TreeSubmission<T>? submission;
}

/// The presentation facts of one ordering row.
///
/// The reference is the source position of the identity and never changes
/// when positions do; [position] is the current one-based ordering position.
final class OrderProjectionRow {
  const OrderProjectionRow({
    required this.reference,
    required this.label,
    required this.position,
    this.lockedReason,
    this.moving = false,
    this.focused = false,
  });

  final int reference;
  final DisplayText label;
  final int position;
  final DisplayText? lockedReason;
  final bool moving;
  final bool focused;
}

/// The workflow stage an ordering projection presents.
enum OrderProjectionStage { ordering, referenceEntry, destinationEntry }

/// Submission-attempt evidence carried with an ordering projection.
final class OrderSubmission<T> {
  const OrderSubmission({required this.values, required this.accepted});

  /// The ordered values the attempt would accept.
  final List<T> values;
  final bool accepted;
}

/// The current behavior state of a SortableSelect prompt.
final class OrderProjection<T> extends PresentationProjection {
  const OrderProjection({
    required this.label,
    required this.rows,
    required this.positionCount,
    required this.focusPosition,
    required this.moving,
    required this.stage,
    this.entry,
    this.caret = 0,
    this.entryLength = 0,
    this.containsPaste = false,
    this.entryVisible = true,
    this.redrawFrame = false,
    this.occurrences = const [],
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
  });

  final DisplayText label;

  /// The rows in current position order.
  final List<OrderProjectionRow> rows;
  final int positionCount;

  /// The focused one-based position.
  final int focusPosition;

  /// Whether the focused identity is currently picked up.
  final bool moving;
  final OrderProjectionStage stage;

  final TextInputEditableRegion? entry;
  final int caret;
  final int entryLength;
  final bool containsPaste;
  final bool entryVisible;
  final bool redrawFrame;
  final List<ProjectionLineOccurrence> occurrences;
  final List<DisplayText>? help;
  final bool helpActive;
  final List<DisplayText>? transcriptHelp;
  final OrderSubmission<T>? submission;
}

/// The result phase of a query/results projection.
enum QueryProjectionPhase { idle, loading, failure, empty, ready }

/// The workflow stage a query projection presents.
enum QueryProjectionStage { query, results }

/// The presentation facts of one result row.
///
/// [reference] is the source-stable choice reference for source-stable
/// components and stays null for response-local candidate lists: a
/// response-local ordinal identifies a position in the current response only
/// and can never be accepted across responses.
final class QueryProjectionRow {
  const QueryProjectionRow({
    required this.label,
    required this.position,
    this.reference,
    this.focused = false,
    this.isDefault = false,
    this.unavailableReason,
  });

  final DisplayText label;

  /// The one-based ordinal inside the current response.
  final int position;

  /// The source-stable reference, or null for response-local candidates.
  final int? reference;
  final bool focused;
  final bool isDefault;
  final DisplayText? unavailableReason;
}

/// Submission-attempt evidence carried with a query projection.
final class QuerySubmission<T> {
  const QuerySubmission({
    required this.entry,
    this.reference,
    this.value,
    required this.isLiteral,
    required this.containsPaste,
    required this.accepted,
  });

  /// The submitted entry text for command-style interaction, or empty for a
  /// direct rich acceptance gesture.
  final String entry;

  /// The source-stable reference the attempt named, when one exists.
  final int? reference;

  /// The value the attempt would accept, when one exists. For free-text
  /// components this is the submitted text itself.
  final T? value;
  final bool isLiteral;
  final bool containsPaste;
  final bool accepted;
}

/// Candidate-acceptance evidence: a response-local or source-stable result
/// was copied into the pending answer, which is not the prompt's outcome.
final class QueryCandidateAcceptance {
  const QueryCandidateAcceptance({required this.text, this.reference});

  final String text;

  /// The source-stable reference when the component has one; null for
  /// response-local candidates.
  final int? reference;
}

/// The current behavior state of a SearchSelect or Autocomplete prompt.
///
/// The projection carries asynchronous query/result state — the phase,
/// source-stable or response-local rows, focus, paging and invalid-focus or
/// invalid-identity evidence — beside the editable query state, occurrences,
/// help and submission evidence. It carries no geometry, glyph, colour or
/// terminal placement facts.
final class QueryProjection<T> extends PresentationProjection {
  const QueryProjection({
    required this.label,
    required this.component,
    required this.query,
    required this.stage,
    required this.phase,
    required this.rows,
    required this.totalResults,
    this.focusReference = 0,
    this.focusPosition = 0,
    this.page = 0,
    this.pageCount,
    this.invalidIdentities = false,
    this.invalidFocus = false,
    this.resultsFocused = false,
    this.actionFocused = false,
    this.suggestionsOpen = true,
    this.entry,
    this.caret = 0,
    this.entryLength = 0,
    this.containsPaste = false,
    this.entryVisible = true,
    this.redrawFrame = false,
    this.paintRows = false,
    this.pendingAnswer,
    this.occurrences = const [],
    this.validation,
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
    this.candidateAcceptance,
    this.rejectionReference,
    this.rejectionText,
    this.rejectionRecorded = false,
    this.resultsRecordable = false,
    this.commitsInput = false,
  });

  final DisplayText label;

  /// The component identity the presentation announces (`SearchSelect`,
  /// `TimezoneSelect` or `Autocomplete`).
  final String component;

  /// The current query text.
  final DisplayText query;
  final QueryProjectionStage stage;
  final QueryProjectionPhase phase;

  /// The rows of the current page or frame.
  final List<QueryProjectionRow> rows;
  final int totalResults;

  /// The focused source-stable reference, or zero when unfocused.
  final int focusReference;

  /// The focused response-local ordinal, or zero when unfocused.
  final int focusPosition;
  final int page;
  final int? pageCount;
  final bool invalidIdentities;
  final bool invalidFocus;

  /// Whether this emission is the transition into the results stage.
  final bool resultsFocused;

  /// Whether the rich Cancel action rather than the results has focus.
  final bool actionFocused;

  /// Whether the rich suggestion list is currently open.
  final bool suggestionsOpen;

  final TextInputEditableRegion? entry;
  final int caret;
  final int entryLength;
  final bool containsPaste;
  final bool entryVisible;
  final bool redrawFrame;

  /// Whether this emission repaints the candidate rows below its notices.
  final bool paintRows;

  /// The pending answer of a free-text component, when it has one.
  final DisplayText? pendingAnswer;
  final List<ProjectionLineOccurrence> occurrences;

  /// A validation or refusal message for this emission.
  final DisplayText? validation;
  final List<DisplayText>? help;
  final bool helpActive;
  final List<DisplayText>? transcriptHelp;
  final QuerySubmission<T>? submission;
  final QueryCandidateAcceptance? candidateAcceptance;

  /// Rejection evidence for transcript recording.
  final int? rejectionReference;
  final String? rejectionText;
  final bool rejectionRecorded;

  /// Whether this emission should record a results presentation event when
  /// its signature differs from the previously recorded one.
  final bool resultsRecordable;

  /// Whether this emission follows an editing keystroke in rich interaction,
  /// so the renderer ends the live editable row before writing any committed
  /// lines exactly as the reference editor's per-keystroke newline did.
  final bool commitsInput;
}

/// Which filesystem-family component a projection describes.
enum FilesystemProjectionKind {
  pathInput,
  filePicker,
  directoryPicker,
  filesPicker,
}

/// The workflow stage a filesystem projection is presenting.
enum FilesystemProjectionStage { entry, browse, review }

/// The semantic presentation kind of one filesystem notice occurrence.
enum FilesystemNoticeKind { body, muted, accent, warning, success }

/// One immutable filesystem entry in a browsing projection.
///
/// References are display-list positions owned by behavior. They are stable
/// only for the listing that produced them; rendering must not infer filesystem
/// identity, ordering policy or target validity beyond these semantic facts.
final class FilesystemBrowsingEntry {
  const FilesystemBrowsingEntry({
    required this.reference,
    required this.path,
    required this.name,
    required this.type,
    required this.hidden,
  });

  final int reference;
  final String path;
  final String name;
  final String type;
  final bool hidden;
}

/// One path or action completion candidate known to filesystem behavior.
///
/// Completion is semantic data only in this migration slice: behavior preserves
/// the existing editing contract and does not use terminal geometry or glyphs
/// to decide how candidates are displayed.
final class FilesystemCompletionCandidate {
  const FilesystemCompletionCandidate({
    required this.text,
    required this.completion,
    required this.kind,
  });

  /// The candidate's display spelling.
  final String text;

  /// The text that would complete the current draft or action entry.
  final String completion;

  /// `path`, `directory`, `file`, `link` or `action`.
  final String kind;
}

/// The current editable state of one filesystem workflow stage.
final class FilesystemEditorProjection {
  const FilesystemEditorProjection({
    required this.editable,
    required this.caret,
    required this.length,
    this.containsPaste = false,
    this.visible = true,
  });

  final TextInputEditableRegion editable;
  final int caret;
  final int length;
  final bool containsPaste;

  /// Whether this emission should paint the editable view. Terminal accepted
  /// submissions still carry final editing evidence without repainting it.
  final bool visible;
}

/// Submission-attempt evidence carried with a filesystem projection.
final class FilesystemSubmission {
  const FilesystemSubmission({
    required this.stage,
    required this.entry,
    this.candidate,
    this.candidates = const [],
    required this.isLiteral,
    required this.containsPaste,
    required this.accepted,
  });

  final FilesystemProjectionStage stage;
  final String entry;
  final String? candidate;

  /// The multi-selection a filesPicker submission covers, in selection order.
  final List<String> candidates;
  final bool isLiteral;
  final bool containsPaste;
  final bool accepted;
}

/// One ordered semantic notice produced by filesystem behavior.
final class FilesystemPresentationNotice {
  const FilesystemPresentationNotice(
    this.text, {
    this.kind = FilesystemNoticeKind.body,
    this.closes = false,
  });

  final String text;
  final FilesystemNoticeKind kind;
  final bool closes;
}

/// The current behavior state of PathInput, FilePicker or DirectoryPicker.
///
/// This projection carries task facts only: path draft, completion candidates,
/// browsing state, validation, help and submission metadata. Row measurement,
/// width, glyphs, colour, geometry, terminal acquisition and restoration are
/// deliberately absent and remain renderer/session concerns.
final class FilesystemProjection extends PresentationProjection {
  const FilesystemProjection({
    required this.label,
    required this.kind,
    required this.stage,
    required this.target,
    required this.base,
    this.currentDirectory,
    this.allowNonexistent = false,
    this.showHidden = false,
    this.entries = const [],
    this.listingError,
    this.redrawBrowsing = false,
    this.focusReference = 0,
    this.selectedPaths = const [],
    this.page = 0,
    this.pageSize = 10,
    this.typeAheadPrefix = '',
    this.editor,
    this.completionCandidates = const [],
    this.notices = const [],
    this.validation,
    this.validationIsNotice = false,
    this.help,
    this.helpActive = false,
    this.transcriptHelp,
    this.submission,
  });

  final DisplayText label;
  final FilesystemProjectionKind kind;
  final FilesystemProjectionStage stage;

  /// `any`, `file` or `directory`; target semantics remain behavior-owned.
  final String target;
  final String base;
  final String? currentDirectory;
  final bool allowNonexistent;
  final bool showHidden;
  final List<FilesystemBrowsingEntry> entries;
  final String? listingError;

  /// Whether the browsing/listing frame changed and must be presented again.
  final bool redrawBrowsing;

  /// The focused listing reference, or 0 when no entry is focused.
  final int focusReference;

  /// The filesPicker multi-selection in selection order.
  final List<String> selectedPaths;

  /// The linear browsing page and page size.
  final int page;
  final int pageSize;

  /// The live type-ahead prefix, when a rich jump sequence is in progress.
  final String typeAheadPrefix;

  final FilesystemEditorProjection? editor;
  final List<FilesystemCompletionCandidate> completionCandidates;
  final List<FilesystemPresentationNotice> notices;

  final DisplayText? validation;
  final bool validationIsNotice;
  final List<DisplayText>? help;
  final bool helpActive;
  final List<DisplayText>? transcriptHelp;
  final FilesystemSubmission? submission;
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
    this.containsPaste = false,
  }) : pieces = List.unmodifiable(pieces);

  final String templateName;
  final List<MaskedInputDraftPiece> pieces;
  final int slotCount;
  final int focus;
  final String focusCue;

  /// Whether the current slot content originated from identified pasted text.
  final bool containsPaste;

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
