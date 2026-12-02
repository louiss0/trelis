/// Environment-agnostic feedback behavior for the output-only projection
/// surface.
///
/// These behaviors are the projection-model counterparts of the legacy
/// feedback components. They consume no prompt input and observe no terminal
/// ownership facts: the only presentation seam is the output-only
/// [FeedbackSurface] supplied at start. Cadence policy that depends on the
/// period's interaction direction arrives as immutable construction
/// configuration selected by theme-owned machinery; the behavior itself never
/// detects capability, environment, geometry, glyphs, colour, acquisition,
/// restoration, ownership identity, or stream cleanup.
library;

import 'dart:async';

import 'feedback_clock.dart';
import 'feedback_surface.dart';
import 'presentation.dart' show DisplayText;

/// The repaint cadence of a live spinner on a repaintable screen.
const Duration projectionSpinnerFrameTick = Duration(milliseconds: 125);

/// Literal, feedback-only text as a one-shot projection submission.
final class ProjectionFeedbackText {
  ProjectionFeedbackText(this.content, {this.kind = TextKind.ordinary});

  final String content;
  final TextKind kind;

  /// Submits the message and completes the surface exactly once.
  void present(FeedbackSurface surface) {
    surface.present(FeedbackMessageProjection(message: content, kind: kind));
    surface.complete();
  }
}

/// Caller-owned progress behavior submitting semantic projections.
///
/// Construction does not produce output. When [immediateReports] is selected
/// by theme-owned machinery for a repainting period, every distinct count is
/// reported as it arrives; otherwise milestone and interval throttling decide
/// which counts become occurrences, exactly as the legacy cadence contract
/// requires.
final class ProjectionProgress {
  ProjectionProgress(
    this.label, {
    int? total,
    this.interval = const Duration(seconds: 5),
    this.milestone = 10,
    this.immediateReports = false,
    FeedbackClock? clock,
    this.onClosed,
  }) : _total = total,
       _clock = clock ?? SystemFeedbackClock() {
    if (interval.isNegative || milestone <= 0 || milestone > 100) {
      throw ArgumentError('Invalid progress cadence');
    }
    if (total != null && total <= 0) throw ArgumentError.value(total, 'total');
  }

  final String label;
  final Duration interval;
  final int milestone;

  /// Whether every distinct count is reported without throttling.
  ///
  /// This is construction configuration chosen by theme-owned rendering for
  /// the active period, never a fact the behavior detects itself.
  final bool immediateReports;
  final FeedbackClock _clock;
  Duration? _lastUpdate;
  FeedbackTimer? _timer;
  int _shownPercent = 0;
  int? _pending;
  String? _phase;
  int? _total;
  int? get total => _total;
  int _value = 0;
  FeedbackSurface? _surface;
  bool _finished = false;

  /// Runs once when the progress reaches a terminal state.
  ///
  /// Theme plumbing wires this to release session participation. It fires
  /// exactly once, on [finish] or [dispose], after the final projection is
  /// submitted.
  final FutureOr<void> Function()? onClosed;

  void start(FeedbackSurface surface) {
    if (_surface != null) {
      throw StateError('Already started');
    }
    _surface = surface;
    _show();
  }

  FeedbackSurface get _started {
    final surface = _surface;
    if (surface == null) throw StateError('Not started');
    return surface;
  }

  void _show() {
    final total = _total;
    _started.present(
      total == null
          ? FeedbackProgressProjection.indeterminate(label: label)
          : FeedbackProgressProjection.running(
              label: label,
              completed: _value,
              total: total,
            ),
    );
  }

  void update(int completed) {
    if (_finished) return;
    final total = _total;
    _started;
    if (total == null || completed < 0 || completed > total) {
      throw ArgumentError.value(completed, 'completed');
    }
    if (immediateReports) {
      if (completed == _value) return;
      _value = completed;
      _show();
      return;
    }
    _value = completed;
    final percent = completed * 100 ~/ total;
    if (percent == _shownPercent) {
      _timer?.cancel();
      _timer = null;
      _pending = null;
      return;
    }
    if (percent ~/ milestone <= _shownPercent ~/ milestone &&
        _pending == null) {
      return;
    }
    _pending = completed;
    final elapsed = _lastUpdate == null
        ? interval
        : _clock.elapsed - _lastUpdate!;
    if (elapsed >= interval) {
      _flush();
    } else {
      _timer ??= _clock.schedule(interval - elapsed, _flush);
    }
  }

  /// Reports a meaningful phase without waiting for numeric throttling.
  void phase(String description) {
    if (_finished) return;
    _started;
    if (_phase == description) return;
    _phase = description;
    _surface!.present(
      FeedbackProgressProjection.phase(label: label, phase: description),
    );
  }

  /// Changes the work estimate, explicitly identifying the recalculation.
  void setTotal(int? total, {int completed = 0}) {
    if (_finished) return;
    _started;
    if ((total != null && (total <= 0 || completed < 0 || completed > total)) ||
        (total == null && completed != 0)) {
      throw ArgumentError('Invalid total or completed count');
    }
    if (total == _total && completed == _value) return;
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _total = total;
    _value = completed;
    _shownPercent = total == null ? 0 : completed * 100 ~/ total;
    _surface!.present(
      FeedbackProgressProjection.recalculated(
        label: label,
        total: total,
        completed: completed,
      ),
    );
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (_pending == null || _finished) return;
    _value = _pending!;
    _pending = null;
    _shownPercent = _value * 100 ~/ _total!;
    _lastUpdate = _clock.elapsed;
    _show();
  }

  /// Runs until [work] resolves, then finishes.
  ///
  /// [work] receives [update] as its reporter. When [work] throws the
  /// progress finishes failed with the error as its detail before the error
  /// propagates.
  Future<T> run<T>(
    FutureOr<T> Function(void Function(int completed) report) work, {
    String? detail,
  }) async {
    try {
      final value = await work(update);
      finish(FeedbackOutcome.completed, detail: detail);
      return value;
    } catch (error) {
      finish(FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  /// Runs until [counts] closes, applying each event with [update].
  Future<void> follow(Stream<int> counts, {String? detail}) async {
    try {
      await for (final count in counts) {
        if (_finished) break;
        update(count);
      }
      finish(FeedbackOutcome.completed, detail: detail);
    } catch (error) {
      finish(FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  /// Releases output participation without inventing an outcome.
  void dispose() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    _pending = null;
    _surface?.complete();
    onClosed?.call();
  }

  void finish(FeedbackOutcome outcome, {String? detail}) {
    if (_finished) return;
    _started;
    _finished = true;
    _timer?.cancel();
    _pending = null;
    _surface!.present(
      FeedbackProgressProjection.finished(
        label: label,
        outcome: outcome,
        detail: detail,
      ),
    );
    _surface!.complete();
    onClosed?.call();
  }
}

/// Feedback behavior for activity whose total work is unknown.
final class ProjectionSpinner {
  ProjectionSpinner(
    this.label, {
    this.animateFrames = false,
    this.onClosed,
    FeedbackClock? clock,
  }) : _clock = clock ?? SystemFeedbackClock();

  final String label;

  /// Whether semantic animation frames advance on the frame cadence.
  ///
  /// Theme-owned machinery selects this for periods whose interaction can
  /// repaint a live region; the behavior never observes that fact itself.
  /// Frame submissions are repaint state only: the output-only surface
  /// suppresses them whenever no live repaint can show them.
  final bool animateFrames;
  final FeedbackClock _clock;
  final FutureOr<void> Function()? onClosed;
  FeedbackSurface? _surface;
  FeedbackTimer? _frameTimer;
  String _state = 'running';
  int _frame = 0;
  bool _finished = false;

  void start(FeedbackSurface surface) {
    if (_surface != null) {
      throw StateError('Already started');
    }
    _surface = surface;
    _emit(_state);
    if (animateFrames) {
      _scheduleFrameTick();
    }
  }

  FeedbackSurface get _started {
    final surface = _surface;
    if (surface == null) throw StateError('Not started');
    return surface;
  }

  void update(String state) {
    if (_finished) return;
    _started;
    if (state == _state) return;
    _state = state;
    _emit(state);
  }

  /// Spins until [work] resolves, then finishes.
  Future<T> run<T>(
    FutureOr<T> Function() work, {
    String? active,
    String? detail,
  }) async {
    if (active != null) update(active);
    try {
      final value = await work();
      finish(FeedbackOutcome.completed, detail: detail);
      return value;
    } catch (error) {
      finish(FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  /// Spins until [labels] closes, showing each event as the middle word.
  Future<void> follow(Stream<String> labels, {String? detail}) async {
    try {
      await for (final label in labels) {
        if (_finished) break;
        update(label);
      }
      finish(FeedbackOutcome.completed, detail: detail);
    } catch (error) {
      finish(FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  void _scheduleFrameTick() {
    if (_finished) return;
    _frameTimer = _clock.schedule(projectionSpinnerFrameTick, _onFrameTick);
  }

  /// Advances the spinner family, leaving visibility to the surface.
  ///
  /// The behavior keeps cadence without knowing whether the frame can paint;
  /// the output-only surface owns repaint-versus-suppression because live
  /// regions, modal deferral and linear output are rendering facts.
  void _onFrameTick() {
    _frameTimer = null;
    if (_finished) return;
    _emit(_state);
    _scheduleFrameTick();
  }

  void _emit(String activity) {
    _started.present(
      FeedbackSpinnerProjection.running(
        label: label,
        activity: activity,
        frame: _frame++,
      ),
    );
  }

  /// Releases output participation without inventing an outcome.
  void dispose() {
    if (_finished) return;
    _finished = true;
    _frameTimer?.cancel();
    _frameTimer = null;
    _surface?.complete();
    onClosed?.call();
  }

  void finish(FeedbackOutcome outcome, {String? detail}) {
    if (_finished) return;
    _started;
    _finished = true;
    _frameTimer?.cancel();
    _frameTimer = null;
    _surface!.present(
      FeedbackSpinnerProjection.finished(
        label: label,
        outcome: outcome,
        detail: detail,
      ),
    );
    _surface!.complete();
    onClosed?.call();
  }
}

final class _ProjectionGroupTask {
  TaskActivity activity = TaskActivity.waiting;
  String? phase;
  FeedbackOutcome? outcome;
  String? detail;
  String? shown;
}

/// Feedback behavior for a stable group of uniquely named tasks.
final class ProjectionMultiSpinner {
  ProjectionMultiSpinner(
    Iterable<String> tasks, {
    this.interval = const Duration(seconds: 5),
    this.animateFrames = false,
    FeedbackClock? clock,
    this.onClosed,
  }) : _clock = clock ?? SystemFeedbackClock() {
    if (interval.isNegative) throw ArgumentError.value(interval, 'interval');
    final displayNames = <String>{};
    for (final task in tasks) {
      if (task.isEmpty || !displayNames.add(_displaySafeName(task))) {
        throw ArgumentError.value(
          task,
          'tasks',
          'Names must be nonempty and visually distinct',
        );
      }
      _tasks[task] = _ProjectionGroupTask();
    }
    if (_tasks.isEmpty) throw ArgumentError('At least one task is required');
  }

  final Duration interval;

  /// Whether semantic animation frames advance on the frame cadence; see
  /// [ProjectionSpinner.animateFrames].
  final bool animateFrames;
  final Map<String, _ProjectionGroupTask> _tasks = {};
  final Set<String> _pending = {};
  final FeedbackClock _clock;
  Duration? _lastBatch;
  FeedbackTimer? _timer;
  FeedbackTimer? _frameTimer;
  int _frame = 0;
  FeedbackSurface? _surface;
  bool _closed = false;

  /// Whether the group has reached a terminal state — every task finished
  /// or [dispose] called.
  bool get isClosed => _closed;

  /// Runs once when the group reaches a terminal state.
  final FutureOr<void> Function()? onClosed;

  void start(FeedbackSurface surface) {
    if (_surface != null || _closed) {
      throw StateError('Already started or disposed');
    }
    _surface = surface;
    _emitLiveTasks();
    if (animateFrames) {
      _scheduleFrameTick();
    }
  }

  FeedbackSurface get _started {
    final surface = _surface;
    if (surface == null) throw StateError('Not started');
    return surface;
  }

  Iterable<MapEntry<String, _ProjectionGroupTask>> get _liveTasks =>
      _tasks.entries.where((entry) => entry.value.outcome == null);

  FeedbackTaskState _taskState(MapEntry<String, _ProjectionGroupTask> entry) {
    final state = entry.value;
    final outcome = state.outcome;
    if (outcome != null) {
      return FeedbackTaskState.finished(
        name: entry.key,
        outcome: outcome,
        detail: state.detail,
      );
    }
    if (state.activity == TaskActivity.running) {
      // Frames are animation state. When frame animation is selected the
      // counter advances for every running task so a repainting screen keeps
      // cycling; otherwise it advances only for rows whose semantic content
      // changed, because unchanged rows can never become visible — the
      // surface suppresses them — and a hidden increment would shift the
      // glyph cycle of later committed rows away from the legacy cadence.
      final changed = _description(state) != state.shown;
      final frame = (animateFrames || changed) ? _frame++ : _frame;
      return FeedbackTaskState.running(
        name: entry.key,
        phase: state.phase,
        frame: frame,
      );
    }
    return FeedbackTaskState.waiting(name: entry.key, phase: state.phase);
  }

  String _description(_ProjectionGroupTask state) => state.outcome == null
      ? '${state.activity.name}${state.phase == null ? '' : ', ${state.phase}'}'
      : '${state.outcome!.name}${state.detail == null ? '' : ': ${state.detail}'}';

  /// Submits the current live tasks as one semantic group snapshot.
  ///
  /// The surface owns the repaint-versus-transcript decision and suppresses
  /// unchanged rows, so the behavior does not need to know whether the frame
  /// can paint. Repaint-only snapshots do not advance the committed `shown`
  /// baseline: when no live region can use them they never happened as batch
  /// cadence, and an update that returns to the previously committed state
  /// must still coalesce away.
  void _emitLiveTasks({bool repaintOnly = false}) {
    final live = _liveTasks.toList();
    if (live.isEmpty) return;
    _started.present(
      FeedbackTaskGroupProjection(
        live.map(_taskState).toList(),
        repaintOnly: repaintOnly,
      ),
    );
    if (repaintOnly) return;
    for (final entry in _tasks.entries) {
      entry.value.shown = _description(entry.value);
    }
  }

  void _scheduleFrameTick() {
    if (_closed || !_tasks.values.any((task) => task.outcome == null)) return;
    _frameTimer = _clock.schedule(projectionSpinnerFrameTick, _onFrameTick);
  }

  void _onFrameTick() {
    _frameTimer = null;
    if (_closed) return;
    if (_tasks.values.any(
      (task) => task.activity == TaskActivity.running && task.outcome == null,
    )) {
      _emitLiveTasks(repaintOnly: true);
    }
    _scheduleFrameTick();
  }

  _ProjectionGroupTask _task(String task) {
    _started;
    return _tasks[task] ??
        (throw ArgumentError.value(task, 'task', 'Unknown task'));
  }

  void update(String task, TaskActivity activity, {String? phase}) {
    if (_closed) return;
    final state = _task(task);
    if (state.outcome != null) return;
    state.activity = activity;
    state.phase = phase;
    if (_description(state) == state.shown) {
      _pending.remove(task);
      return;
    }
    _pending.add(task);
    final elapsed = _lastBatch == null
        ? interval
        : _clock.elapsed - _lastBatch!;
    if (elapsed >= interval) {
      _flush();
    } else {
      _timer ??= _clock.schedule(interval - elapsed, _flush);
    }
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (_closed || _pending.isEmpty) return;
    _emitLiveTasks();
    _pending.clear();
    _lastBatch = _clock.elapsed;
  }

  /// Runs [task] until [work] resolves, then finishes it.
  Future<T> run<T>(
    String task,
    FutureOr<T> Function() work, {
    String? phase,
    String? detail,
  }) async {
    update(task, TaskActivity.running, phase: phase);
    try {
      final value = await work();
      finishTask(task, FeedbackOutcome.completed, detail: detail);
      return value;
    } catch (error) {
      finishTask(task, FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  /// Runs every task in [work] until its own future resolves.
  Future<Map<String, Object?>> runAll(
    Map<String, FutureOr<Object?> Function()> work,
  ) async {
    final entries = work.entries.toList();
    final results = await Future.wait([
      for (final entry in entries) run(entry.key, entry.value),
    ], eagerError: false);
    return {
      for (var i = 0; i < entries.length; i++) entries[i].key: results[i],
    };
  }

  /// Runs [task] until its label stream closes.
  Future<void> follow(
    String task,
    Stream<String> labels, {
    String? detail,
  }) async {
    update(task, TaskActivity.running);
    try {
      await for (final label in labels) {
        update(task, TaskActivity.running, phase: label);
      }
      finishTask(task, FeedbackOutcome.completed, detail: detail);
    } catch (error) {
      finishTask(task, FeedbackOutcome.failed, detail: error.toString());
      rethrow;
    }
  }

  /// Runs every task until its own label stream closes.
  Future<void> followAll(Map<String, Stream<String>> feeds) async {
    await Future.wait([
      for (final entry in feeds.entries) follow(entry.key, entry.value),
    ], eagerError: false);
  }

  void finishTask(String task, FeedbackOutcome outcome, {String? detail}) {
    if (_closed) return;
    final state = _task(task);
    if (state.outcome != null) return;
    state.outcome = outcome;
    state.detail = detail;
    _pending.remove(task);
    final surface = _started;
    surface.present(
      FeedbackTaskOutcomeProjection(
        FeedbackTaskState.finished(
          name: task,
          outcome: outcome,
          detail: detail,
        ),
      ),
    );
    if (_liveTasks.isNotEmpty) {
      // The committed outcome row ends the live block; the tasks still
      // running repaint beneath it wherever the surface can repaint. This is
      // not a new transcript batch when no live region exists.
      _emitLiveTasks(repaintOnly: true);
    }
    if (_tasks.values.every((value) => value.outcome != null)) {
      _summary();
      _close();
    }
  }

  void _summary() {
    _started.present(
      FeedbackSummaryProjection(
        _tasks.entries.map((entry) {
          final state = entry.value;
          final outcome = state.outcome;
          if (outcome == null) {
            return state.activity == TaskActivity.running
                ? FeedbackTaskState.running(
                    name: entry.key,
                    phase: state.phase,
                    frame: _frame++,
                  )
                : FeedbackTaskState.waiting(
                    name: entry.key,
                    phase: state.phase,
                  );
          }
          return FeedbackTaskState.finished(
            name: entry.key,
            outcome: outcome,
            detail: state.detail,
          );
        }).toList(),
      ),
    );
  }

  void _close() {
    _closed = true;
    _timer?.cancel();
    _frameTimer?.cancel();
    _frameTimer = null;
    _pending.clear();
    _surface?.complete();
    onClosed?.call();
  }

  /// Stops presentation without assigning outcomes to unfinished tasks.
  void dispose() {
    if (_closed) return;
    if (_surface != null) _summary();
    _close();
  }
}

/// Display-safe escaping shared with the legacy group validation contract.
///
/// Rendering owns display safety of projection content through [DisplayText],
/// but the visually-distinct-names invariant must compare the same escaped
/// form the legacy behavior compared.
String _displaySafeName(String value) => DisplayText.from(value).value;
