/// Pure formatted-value types shared by legacy components and migrated
/// projection behaviors.
///
/// This library deliberately does not import terminal ownership, session,
/// environment, or output-profile machinery. It carries the immutable value,
/// convention and parsing types formatted text-like component behavior owns
/// as task semantics. `dart:io` appears only for the [InternetAddress] value
/// type carried by [IPAddressValue]; nothing here performs detection,
/// acquisition or output.
library;

import 'dart:io' show InternetAddress;

/// Supported noncurrency negative number layouts.
enum NumericNegativePattern {
  leading,
  trailing,
  leadingSpace,
  trailingSpace,
  parentheses,
}

/// An explicitly selected numeric entry convention.
final class NumericConvention {
  NumericConvention({
    required this.decimalSeparator,
    required this.groupingSeparator,
    required List<int> grouping,
    required this.nativeDigits,
    this.negativeSign = '-',
    this.negativePattern = NumericNegativePattern.leading,
  }) : grouping = List.unmodifiable(grouping) {
    final digits = nativeDigits.runes.toList();
    const supportedDigitZeros = [
      0x30,
      0x660,
      0x6f0,
      0x966,
      0x9e6,
      0xa66,
      0xae6,
      0xb66,
      0xbe6,
      0xc66,
      0xce6,
      0xd66,
      0xe50,
      0xed0,
      0xf20,
      0xff10,
    ];
    bool unsafeSeparator(String separator) => separator.runes.any(
      (r) => r < 32 || r == 127 || (r >= 48 && r <= 57) || r == 45 || r == 43,
    );
    if (negativeSign.runes.length != 1 ||
        negativeSign.runes.single < 33 ||
        negativeSign == decimalSeparator ||
        negativeSign == groupingSeparator ||
        RegExp(r'^[0-9()]$').hasMatch(negativeSign) ||
        digits.contains(negativeSign.runes.single) ||
        decimalSeparator.runes.length != 1 ||
        (grouping.isEmpty
            ? groupingSeparator.isNotEmpty
            : groupingSeparator.runes.length != 1) ||
        unsafeSeparator(decimalSeparator) ||
        unsafeSeparator(groupingSeparator) ||
        !supportedDigitZeros.any(
          (zero) =>
              digits.length == 10 &&
              List.generate(
                10,
                (i) => zero + i,
              ).asMap().entries.every((e) => digits[e.key] == e.value),
        ) ||
        decimalSeparator == groupingSeparator ||
        digits.length != 10 ||
        digits.toSet().length != 10 ||
        grouping.any((n) => n < 1 || n > 9) ||
        digits.any(
          (r) =>
              decimalSeparator.runes.contains(r) ||
              groupingSeparator.runes.contains(r),
        )) {
      throw ArgumentError('Unsupported numeric convention.');
    }
  }
  NumericConvention.ascii()
    : this(
        decimalSeparator: '.',
        groupingSeparator: ',',
        grouping: [3],
        nativeDigits: '0123456789',
      );
  final String decimalSeparator;
  final String groupingSeparator;
  final List<int> grouping;
  final String nativeDigits;
  final String negativeSign;
  final NumericNegativePattern negativePattern;

  String? canonical(String value, bool decimal) {
    final native = nativeDigits.runes.toList();
    final result = StringBuffer();
    var script = 0;
    for (final rune in value.runes) {
      final ascii = rune >= 48 && rune <= 57;
      final index = native.indexOf(rune);
      if (ascii || index >= 0) {
        final next = ascii ? 1 : 2;
        if (script != 0 && script != next) return null;
        script = next;
        result.write(ascii ? String.fromCharCode(rune) : index.toString());
      } else {
        result.writeCharCode(rune);
      }
    }
    var text = result.toString();
    var sign = '';
    final (prefix, suffix) = switch (negativePattern) {
      NumericNegativePattern.leading => (negativeSign, ''),
      NumericNegativePattern.trailing => ('', negativeSign),
      NumericNegativePattern.leadingSpace => ('$negativeSign ', ''),
      NumericNegativePattern.trailingSpace => ('', ' $negativeSign'),
      NumericNegativePattern.parentheses => ('(', ')'),
    };
    if ((prefix.isNotEmpty &&
            text.startsWith(prefix) &&
            text.endsWith(suffix)) ||
        (suffix.isNotEmpty &&
            text.endsWith(suffix) &&
            text.startsWith(prefix))) {
      sign = '-';
      text = text.substring(prefix.length, text.length - suffix.length);
    }
    final parts = text.split(decimalSeparator);
    if (parts.length > (decimal ? 2 : 1)) return null;
    if (parts.length == 2 && !RegExp(r'^[0-9]+$').hasMatch(parts[1])) {
      return null;
    }
    final groups = grouping.isEmpty
        ? [parts[0]]
        : parts[0].split(groupingSeparator);
    if (groups.any((g) => !RegExp(r'^[0-9]+$').hasMatch(g))) return null;
    if (groups.length > 1) {
      for (var i = groups.length - 1; i >= 0; i--) {
        final distance = groups.length - 1 - i;
        final size =
            grouping[distance < grouping.length
                ? distance
                : grouping.length - 1];
        if (i == 0 ? groups[i].length > size : groups[i].length != size) {
          return null;
        }
      }
    }
    return '$sign${groups.join()}${parts.length == 2 ? '.${parts[1]}' : ''}';
  }
}

/// An entered spelling and its exact base-ten coefficient and scale.
final class NumericAnswer {
  NumericAnswer._(this.spelling, this.coefficient, this.scale);
  final String spelling;
  final BigInt coefficient;
  final int scale;
}

/// Constructs one numeric answer from validated parts. Internal formatted
/// input behavior uses this seam; the type itself remains immutable task
/// data. This function is deliberately not exported publicly.
NumericAnswer composeNumericAnswer(
  String spelling,
  BigInt coefficient,
  int scale,
) => NumericAnswer._(spelling, coefficient, scale);

/// An address, its original spelling, and separately labeled prefix and zone.
final class IPAddressValue {
  IPAddressValue._(this.spelling, this.address, this.prefixLength, this.zone);
  final String spelling;
  final InternetAddress address;
  final int? prefixLength;
  final String? zone;
}

/// Constructs one address value from validated parts. Internal formatted
/// input behavior uses this seam; the type itself remains immutable task
/// data. This function is deliberately not exported publicly.
IPAddressValue composeIPAddressValue(
  String spelling,
  InternetAddress address,
  int? prefixLength,
  String? zone,
) => IPAddressValue._(spelling, address, prefixLength, zone);

/// Exact decimal parsing shared by numeric validation. Returns the
/// coefficient and scale of a base-ten spelling, or null when the spelling
/// is not a plain decimal.
(BigInt, int)? parseExactDecimal(String text) {
  if (!RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return (BigInt.parse(parts.join()), parts.length == 2 ? parts[1].length : 0);
}

/// Compares two exact decimals independent of scale.
int compareExactDecimals((BigInt, int) a, (BigInt, int) b) {
  final scale = a.$2 > b.$2 ? a.$2 : b.$2;
  return (a.$1 * BigInt.from(10).pow(scale - a.$2)).compareTo(
    b.$1 * BigInt.from(10).pow(scale - b.$2),
  );
}
