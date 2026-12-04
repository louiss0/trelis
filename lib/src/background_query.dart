/// Internal vocabulary for a bounded OSC background query.
///
/// The query is written by the owning session and its reply is parsed inside
/// the session's existing reader. This library performs no terminal I/O and is
/// not exported from the public barrel.
library;

import 'dart:math' as math;

import 'osc_frames.dart';

/// The xterm OSC 11 request for the current text background colour.
const String osc11BackgroundRequest = '\x1b]11;?\x07';

/// The fixed library-selected bound for one background query.
const Duration backgroundQueryTimeout = Duration(milliseconds: 250);

/// The usable observation from one background query.
enum BackgroundQueryResult { light, dark, unavailable }

/// Parses one complete OSC 11 response, returning null when it is not usable.
///
/// Malformed and unsolicited replies stay in the input stream as atomic
/// unknown control frames rather than editable text; only a valid reply to a
/// waiting query may be consumed.
BackgroundQueryResult? parseOsc11BackgroundResponse(String raw) {
  final end = oscTerminatorEnd(raw);
  if (end == null || end != raw.length) return null;
  final terminator = raw.endsWith('\x1b\\') ? 2 : 1;
  final body = raw.substring(2, raw.length - terminator);
  final match = RegExp(
    r'^11;rgb:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})$',
  ).firstMatch(body);
  if (match == null) return null;
  final luminance =
      0.2126 * _channelLuminance(match.group(1)!) +
      0.7152 * _channelLuminance(match.group(2)!) +
      0.0722 * _channelLuminance(match.group(3)!);
  return luminance > 0.5
      ? BackgroundQueryResult.light
      : BackgroundQueryResult.dark;
}

double _channelLuminance(String hex) {
  final maximum = (1 << (hex.length * 4)) - 1;
  final srgb = int.parse(hex, radix: 16) / maximum;
  final linear = srgb <= 0.04045
      ? srgb / 12.92
      : math.pow((srgb + 0.055) / 1.055, 2.4);
  return linear.toDouble();
}
