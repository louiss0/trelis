/// Time and delayed-callback ownership for feedback cadence.
///
/// This library is deliberately free of terminal, session, environment and
/// presentation types so feedback behavior can own cadence without observing
/// output ownership facts. It is not a public authoring surface of its own;
/// the public barrel reaches these types through `feedback.dart`.
library;

import 'dart:async';

/// A cancellable feedback cadence callback.
abstract interface class FeedbackTimer {
  /// Prevents the scheduled callback from running.
  void cancel();
}

/// Time and delayed-callback ownership for feedback cadence.
///
/// Applications normally use the default system clock. Supplying a clock makes
/// Progress and MultiSpinner cadence deterministic without making rendering
/// responsible for advancing time.
abstract interface class FeedbackClock {
  /// The elapsed time used to decide whether a pending update may be shown.
  Duration get elapsed;

  /// Schedules [callback] after [delay].
  FeedbackTimer schedule(Duration delay, void Function() callback);
}

/// The default clock backed by the system stopwatch and timers.
final class SystemFeedbackClock implements FeedbackClock {
  final Stopwatch _stopwatch = Stopwatch()..start();

  @override
  Duration get elapsed => _stopwatch.elapsed;

  @override
  FeedbackTimer schedule(Duration delay, void Function() callback) =>
      _SystemFeedbackTimer(Timer(delay, callback));
}

final class _SystemFeedbackTimer implements FeedbackTimer {
  _SystemFeedbackTimer(this._timer);

  final Timer _timer;

  @override
  void cancel() => _timer.cancel();
}
