/// Internal transport framing for operating-system-command input.
///
/// This library is deliberately absent from the public export barrel. It owns
/// only frame boundary recognition; OSC 11 colour interpretation remains in
/// `background_query.dart`.
library;

/// The two-byte introducer for one OSC input frame.
const String oscIntroducer = '\x1b]';

/// The maximum number of UTF-16 code units retained for one unterminated OSC
/// frame.
///
/// The longest valid OSC 11 colour reply is 25 ASCII bytes (and therefore 25
/// code units) including a string terminator. Thirty-two code units is a small
/// recovery bound above that maximum: transport fragments may be reassembled
/// without timing assumptions, while a malformed frame cannot hold the input
/// stream hostage forever.
const int oscFrameLengthLimit = 32;

/// Returns the recovery boundary for an overlong unterminated OSC frame.
///
/// The boundary can move one UTF-16 code unit beyond the length limit so a
/// malformed non-ASCII payload is not corrupted by splitting a surrogate pair.
int oscFrameRecoveryEnd(String value) {
  if (value.length <= oscFrameLengthLimit) return value.length;
  final end = oscFrameLengthLimit;
  final high = value.codeUnitAt(end - 1);
  final low = value.codeUnitAt(end);
  final splitsPair =
      high >= 0xd800 && high <= 0xdbff && low >= 0xdc00 && low <= 0xdfff;
  return splitsPair ? end + 1 : end;
}

const int _bel = 0x07;
const int _escape = 0x1b;
const int _backslash = 0x5c;

/// Returns the end index of the first OSC terminator in [value], if present.
///
/// Both BEL and the two-byte string terminator are accepted. The search starts
/// after `ESC ]` so an escape byte inside a payload cannot terminate it early.
int? oscTerminatorEnd(String value) {
  for (var index = 2; index < value.length; index++) {
    final unit = value.codeUnitAt(index);
    if (unit == _bel) return index + 1;
    if (unit == _escape &&
        index + 1 < value.length &&
        value.codeUnitAt(index + 1) == _backslash) {
      return index + 2;
    }
  }
  return null;
}
