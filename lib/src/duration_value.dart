/// Environment-agnostic duration values and parsing.
///
/// This library is the single source of truth for duration-entry domain
/// semantics. It deliberately imports nothing: component behavior across the
/// prompt-surface seam and legacy compatibility components both use it.
library;

/// Whether a duration answer is a fixed elapsed span or an unapplied
/// calendar period.
enum DurationInputMode { elapsed, calendarRelative }

/// A fixed elapsed span or an unapplied calendar period.
final class DurationValue {
  DurationValue._(this.draft, this.mode, this.microseconds, this.components);
  final String draft;
  final DurationInputMode mode;

  /// The elapsed total in elapsed mode; sub-day elapsed total in calendar mode.
  final BigInt microseconds;

  /// Signed whole calendar components, empty in elapsed mode.
  final Map<String, BigInt> components;
}

final _limit = BigInt.parse('9223372036854775807');
const _units = <String, int>{
  'w': 604800000000,
  'd': 86400000000,
  'h': 3600000000,
  'm': 60000000,
  's': 1000000,
  'ms': 1000,
  'us': 1,
};

/// Parses a duration draft under the given component constraints.
///
/// Returns null when the draft has no valid interpretation: malformed token
/// grammar, repeated units, inexact fractions, out-of-range magnitudes,
/// forbidden signs or zero, or a violated elapsed minimum.
DurationValue? parseDurationValue(
  String text, {
  required DurationInputMode durationMode,
  required bool signed,
  required bool allowZero,
  int? minimumMicroseconds,
}) {
  if (text.length > 1024 || text.isEmpty) return null;
  var body = text;
  var sign = BigInt.one;
  if (body.startsWith('-') || body.startsWith('+')) {
    if (!signed) return null;
    if (body.startsWith('-')) sign = -sign;
    body = body.substring(1);
  }
  final pattern = RegExp(r'([0-9]+(?:\.[0-9]+)?)(ms|us|mo|[ywdhms])');
  var at = 0;
  final seen = <String>{};
  final components = <String, BigInt>{};
  var total = BigInt.zero;
  while (at < body.length) {
    final match = pattern.matchAsPrefix(body, at);
    if (match == null) return null;
    final number = match[1]!;
    final unit = match[2]!;
    if (!seen.add(unit)) return null;
    final calendar =
        durationMode == DurationInputMode.calendarRelative &&
        {'y', 'mo', 'w', 'd'}.contains(unit);
    if (calendar) {
      if (number.contains('.')) return null;
      final n = BigInt.parse(number);
      if (n > _limit) return null;
      components[unit] = n * sign;
    } else {
      final factor = _units[unit];
      if (factor == null) return null;
      final parts = number.split('.');
      final numerator = BigInt.parse(parts.join()) * BigInt.from(factor);
      final denominator = BigInt.from(10)
          .pow(parts.length == 2 ? parts[1].length : 0);
      if (numerator % denominator != BigInt.zero) return null;
      total += numerator ~/ denominator;
      if (total > _limit) return null;
    }
    at = match.end;
    if (at < body.length) {
      if (body[at] != ' ') return null;
      while (at < body.length && body[at] == ' ') {
        at++;
      }
      if (at == body.length) return null;
    }
  }
  if (seen.isEmpty) return null;
  if (!allowZero &&
      total == BigInt.zero &&
      components.values.every((n) => n == BigInt.zero)) {
    return null;
  }
  total *= sign;
  if (durationMode == DurationInputMode.elapsed &&
      minimumMicroseconds != null &&
      total < BigInt.from(minimumMicroseconds)) {
    return null;
  }
  return DurationValue._(
    text,
    durationMode,
    total,
    Map.unmodifiable(components),
  );
}

/// The interpretation of a duration draft, and whether it is available.
///
/// The content is the same in every interaction form: the elapsed total in
/// microseconds, the unapplied calendar components with their sub-day elapsed
/// total, or the reason the draft has no interpretation.
({String text, bool unavailable}) durationInterpretation(
  String draft, {
  required DurationInputMode durationMode,
  required bool signed,
  required bool allowZero,
  int? minimumMicroseconds,
}) {
  final value = parseDurationValue(
    draft,
    durationMode: durationMode,
    signed: signed,
    allowZero: allowZero,
    minimumMicroseconds: minimumMicroseconds,
  );
  if (value == null) {
    return (
      text: 'Interpretation unavailable: enter a valid duration.',
      unavailable: true,
    );
  }
  return (
    text: durationMode == DurationInputMode.elapsed
        ? 'Elapsed interpretation: ${value.microseconds} microseconds.'
        : 'Unapplied calendar components: ${value.components}; elapsed sub-day: ${value.microseconds} microseconds.',
    unavailable: false,
  );
}
