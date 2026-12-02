/// Internal output-only seam between feedback behavior and presentation.
///
/// This library deliberately does not import prompt input, terminal ownership,
/// session, environment, stream-acquisition, geometry, or colour types.
/// Feedback behavior submits immutable semantic projections here; theme-owned
/// rendering decides how those projections are framed, coloured, measured,
/// painted, deferred, or committed.
library;

import 'presentation.dart' show DisplayText;

/// Semantic meaning that remains readable without color.
enum TextKind { ordinary, hint, success, warning, error }

/// The semantic state of one feedback occurrence before presentation.
///
/// These values describe what happened, not which glyph or colour renders it;
/// the theme renderer chooses display-safe indicators from the owned period.
enum FeedbackState {
  information,
  hint,
  running,
  progress,
  success,
  warning,
  failure,
}

/// The operation's reported outcome; reaching a value never implies one.
enum FeedbackOutcome { completed, failed, skipped, cancelled, interrupted }

/// A task's nonterminal activity, reported by the application.
enum TaskActivity { waiting, running }

/// Semantic frame value for a task that has not started working.
const int feedbackFrameWaiting = -2;

/// Maps one-shot text semantics to their feedback status.
FeedbackState feedbackTextState(TextKind kind) => switch (kind) {
  TextKind.ordinary => FeedbackState.information,
  TextKind.hint => FeedbackState.hint,
  TextKind.success => FeedbackState.success,
  TextKind.warning => FeedbackState.warning,
  TextKind.error => FeedbackState.failure,
};

/// Maps an operation outcome to its feedback status.
FeedbackState feedbackOutcomeState(FeedbackOutcome outcome) =>
    switch (outcome) {
      FeedbackOutcome.completed => FeedbackState.success,
      FeedbackOutcome.failed => FeedbackState.failure,
      FeedbackOutcome.skipped ||
      FeedbackOutcome.cancelled ||
      FeedbackOutcome.interrupted => FeedbackState.warning,
    };

/// The output-only surface available to feedback behavior for one active
/// period.
///
/// Implementations preserve the occurrence order of [present] calls. There is
/// intentionally no input-reading operation, interaction-selection fact,
/// environment fact, output-profile fact, acquisition hook, restoration hook,
/// ownership identity, or stream-cleanup control on this interface.
abstract interface class FeedbackSurface {
  /// Submits one immutable feedback occurrence for theme-owned rendering.
  void present(FeedbackProjection projection);

  /// Completes this behavior's participation in output.
  ///
  /// A surface is completed at most once. Completion never acquires, restores,
  /// closes, or otherwise controls terminal ownership; it only ends the
  /// behavior's output lifecycle.
  void complete();
}

/// A semantic feedback occurrence submitted for theme-owned rendering.
sealed class FeedbackProjection {
  const FeedbackProjection();
}

/// One literal feedback message and its semantic kind.
final class FeedbackMessageProjection extends FeedbackProjection {
  FeedbackMessageProjection({required String message, required this.kind})
    : message = DisplayText.from(message);

  final DisplayText message;
  final TextKind kind;
}

/// The kind of progress occurrence being reported.
enum FeedbackProgressKind { running, phase, recalculated, outcome }

/// Structured progress state without pre-rendered text or terminal facts.
final class FeedbackProgressProjection extends FeedbackProjection {
  FeedbackProgressProjection._({
    required String label,
    required this.kind,
    this.completed,
    this.total,
    String? phase,
    this.outcome,
    String? detail,
  }) : label = DisplayText.from(label),
       phase = phase == null ? null : DisplayText.from(phase),
       detail = detail == null ? null : DisplayText.from(detail);

  /// Reports determinate progress.
  factory FeedbackProgressProjection.running({
    required String label,
    required int completed,
    required int total,
  }) {
    if (total <= 0 || completed < 0 || completed > total) {
      throw ArgumentError('Invalid progress counts');
    }
    return FeedbackProgressProjection._(
      label: label,
      kind: FeedbackProgressKind.running,
      completed: completed,
      total: total,
    );
  }

  /// Reports activity whose total work is unknown.
  factory FeedbackProgressProjection.indeterminate({required String label}) =>
      FeedbackProgressProjection._(
        label: label,
        kind: FeedbackProgressKind.running,
      );

  /// Reports a meaningful phase independent of numeric throttling.
  factory FeedbackProgressProjection.phase({
    required String label,
    required String phase,
  }) => FeedbackProgressProjection._(
    label: label,
    kind: FeedbackProgressKind.phase,
    phase: phase,
  );

  /// Reports a changed work estimate.
  factory FeedbackProgressProjection.recalculated({
    required String label,
    int? total,
    int completed = 0,
  }) {
    if ((total != null && (total <= 0 || completed < 0 || completed > total)) ||
        (total == null && completed != 0)) {
      throw ArgumentError('Invalid progress counts');
    }
    return FeedbackProgressProjection._(
      label: label,
      kind: FeedbackProgressKind.recalculated,
      completed: completed,
      total: total,
    );
  }

  /// Reports the terminal outcome of the progress behavior.
  factory FeedbackProgressProjection.finished({
    required String label,
    required FeedbackOutcome outcome,
    String? detail,
  }) => FeedbackProgressProjection._(
    label: label,
    kind: FeedbackProgressKind.outcome,
    outcome: outcome,
    detail: detail,
  );

  final DisplayText label;
  final FeedbackProgressKind kind;
  final int? completed;
  final int? total;
  final DisplayText? phase;
  final FeedbackOutcome? outcome;
  final DisplayText? detail;
}

/// The kind of spinner occurrence being reported.
enum FeedbackSpinnerKind { running, outcome }

/// Structured spinner state, including its semantic animation frame.
final class FeedbackSpinnerProjection extends FeedbackProjection {
  FeedbackSpinnerProjection._({
    required String label,
    required this.kind,
    String? activity,
    this.frame = -1,
    this.outcome,
    String? detail,
  }) : label = DisplayText.from(label),
       activity = activity == null ? null : DisplayText.from(activity),
       detail = detail == null ? null : DisplayText.from(detail);

  /// Reports nonterminal activity at one spinner frame.
  factory FeedbackSpinnerProjection.running({
    required String label,
    required String activity,
    required int frame,
  }) {
    if (frame < 0) throw ArgumentError.value(frame, 'frame');
    return FeedbackSpinnerProjection._(
      label: label,
      kind: FeedbackSpinnerKind.running,
      activity: activity,
      frame: frame,
    );
  }

  /// Reports the terminal outcome of the spinner behavior.
  factory FeedbackSpinnerProjection.finished({
    required String label,
    required FeedbackOutcome outcome,
    String? detail,
  }) => FeedbackSpinnerProjection._(
    label: label,
    kind: FeedbackSpinnerKind.outcome,
    outcome: outcome,
    detail: detail,
  );

  final DisplayText label;
  final FeedbackSpinnerKind kind;
  final DisplayText? activity;
  final int frame;
  final FeedbackOutcome? outcome;
  final DisplayText? detail;
}

/// Semantic state for one task in a stable feedback group.
final class FeedbackTaskState {
  FeedbackTaskState._({
    required String name,
    this.activity,
    String? phase,
    this.outcome,
    String? detail,
    required this.frame,
  }) : name = DisplayText.from(name),
       phase = phase == null ? null : DisplayText.from(phase),
       detail = detail == null ? null : DisplayText.from(detail) {
    if (this.name.value.isEmpty) {
      throw ArgumentError('Task names must be nonempty');
    }
  }

  /// A task waiting for work.
  factory FeedbackTaskState.waiting({required String name, String? phase}) =>
      FeedbackTaskState._(
        name: name,
        activity: TaskActivity.waiting,
        phase: phase,
        frame: feedbackFrameWaiting,
      );

  /// A running task at one semantic spinner frame.
  factory FeedbackTaskState.running({
    required String name,
    String? phase,
    required int frame,
  }) {
    if (frame < 0) throw ArgumentError.value(frame, 'frame');
    return FeedbackTaskState._(
      name: name,
      activity: TaskActivity.running,
      phase: phase,
      frame: frame,
    );
  }

  /// A task that reached an outcome.
  factory FeedbackTaskState.finished({
    required String name,
    required FeedbackOutcome outcome,
    String? detail,
  }) => FeedbackTaskState._(
    name: name,
    outcome: outcome,
    detail: detail,
    frame: -1,
  );

  final DisplayText name;
  final TaskActivity? activity;
  final DisplayText? phase;
  final FeedbackOutcome? outcome;
  final DisplayText? detail;
  final int frame;

  bool get isComplete => outcome != null;
}

/// A live snapshot of the nonterminal tasks in one feedback group.
final class FeedbackTaskGroupProjection extends FeedbackProjection {
  FeedbackTaskGroupProjection(
    Iterable<FeedbackTaskState> tasks, {
    this.repaintOnly = false,
  }) : tasks = List.unmodifiable(tasks) {
    if (this.tasks.isEmpty) {
      throw ArgumentError('At least one task is required');
    }
    _validateVisuallyUniqueTasks(this.tasks);
  }

  final List<FeedbackTaskState> tasks;

  /// Whether this snapshot only repaints current live state.
  ///
  /// Repaint snapshots are not transcript occurrences. Theme-owned rendering
  /// may use them where a live region can repaint, and must suppress them
  /// where output is linear, deferred, screen-reader speech, or otherwise
  /// unable to repaint; committing them would make animation cadence look
  /// like new semantic feedback. Update and batch snapshots keep the default
  /// `false` because they are real cadence occurrences even without a live
  /// region.
  final bool repaintOnly;
}

/// One committed task outcome in a feedback group.
final class FeedbackTaskOutcomeProjection extends FeedbackProjection {
  FeedbackTaskOutcomeProjection(this.task) {
    if (!task.isComplete) {
      throw ArgumentError('A task outcome projection requires an outcome');
    }
  }

  final FeedbackTaskState task;
}

/// A reviewable summary of task states after a feedback group closes.
final class FeedbackSummaryProjection extends FeedbackProjection {
  FeedbackSummaryProjection(Iterable<FeedbackTaskState> tasks)
    : tasks = List.unmodifiable(tasks) {
    _validateVisuallyUniqueTasks(this.tasks);
  }

  final List<FeedbackTaskState> tasks;
}

void _validateVisuallyUniqueTasks(List<FeedbackTaskState> tasks) {
  final names = <String>{};
  for (final task in tasks) {
    if (!names.add(task.name.value)) {
      throw ArgumentError('Task names must be visually distinct');
    }
  }
}
