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

/// The narrow surface available to component behavior for one active period.
abstract interface class PromptSurface {
  PromptSurfaceInteraction get interaction;

  Future<PromptInputEvent> nextEvent();

  void present(PresentationProjection projection);
}
