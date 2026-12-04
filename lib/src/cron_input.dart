part of 'text_input.dart';

/// Delimiter style for the rich field-cell editor's cells.
enum CronCellFrame {
  /// Square brackets: `[ value ]`, `[>value<]` focused.
  square,

  /// Round brackets: `( value )`, `(>value<)` focused.
  circle,
}

/// Fan-out resize observation for the field-cell stage.
///
/// The stage watcher and every `_edit` call each need resize notifications,
/// but a [TerminalResizeObserver] may expose a single-subscription stream.
/// This adapter subscribes once and republishes the hints on a broadcast
/// stream while delegating dimension reads to the source observer.
final class _ForwardedResizeObserver implements TerminalResizeObserver {
  _ForwardedResizeObserver(this.notifications, this._source);

  @override
  final Stream<void> notifications;
  final TerminalResizeObserver _source;

  @override
  ({int columns, int rows})? readDimensions() => _source.readDimensions();

  @override
  Duration get fallbackInterval => _source.fallbackInterval;
}
