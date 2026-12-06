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

import 'color_names.dart';

/// One element of a mask template.
sealed class MaskElement {}

/// An editable grapheme and its caller-declared rule.
final class MaskSlot extends MaskElement {
  MaskSlot(this.description, this.accepts, {this.required = true});
  final String description;
  final bool Function(String) accepts;
  final bool required;
}

/// Literal presentation, not editable data.
final class MaskLiteral extends MaskElement {
  MaskLiteral(this.text);
  final String text;
}

/// A named finite arrangement of editable slots and literals.
final class MaskTemplate {
  MaskTemplate(this.name, List<MaskElement> elements)
    : elements = List.unmodifiable(elements) {
    if (name.trim().isEmpty ||
        name.runes.any((c) => c < 32 || c == 127) ||
        elements.whereType<MaskSlot>().isEmpty) {
      throw ArgumentError('Invalid template.');
    }
  }
  final String name;
  final List<MaskElement> elements;
}

/// Declares whether external text is raw slot data or formatted text.
enum MaskInterpretation { automatic, raw, formatted }

/// The selected template, raw slot data, and formatted representation.
final class MaskedValue {
  MaskedValue(
    this.template,
    List<String> slots,
    this.formatted, {
    this.interpretation = MaskInterpretation.automatic,
  }) : slots = List.unmodifiable(slots);
  final String template;
  final List<String> slots;
  final String formatted;
  final MaskInterpretation interpretation;
  String get raw => slots.join();
}

/// Canonical tag casing style.
enum TagStyle { kebabCase, snakeCase }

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

/// An sRGB color and the original validated expression.
sealed class ColorValue {
  ColorValue._(
    this.source,
    this.red,
    this.green,
    this.blue,
    this.alpha, [
    this.hue,
  ]);
  final String source;
  final double red;
  final double green;
  final double blue;
  final double alpha;

  /// HSL hue normalized to degrees in [0, 360), when entered as HSL.
  final double? hue;
}

/// A color entered through the `rgb()` or `rgba()` CSS function.
final class RgbColorValue extends ColorValue {
  RgbColorValue._(
    super.source,
    super.red,
    super.green,
    super.blue,
    super.alpha,
    this.r,
    this.g,
    this.b,
  ) : super._();

  /// Red channel in 0-255.
  final double r;

  /// Green channel in 0-255.
  final double g;

  /// Blue channel in 0-255.
  final double b;
}

/// A color entered through the `hsl()` or `hsla()` CSS function.
final class HslColorValue extends ColorValue {
  HslColorValue._(
    super.source,
    super.red,
    super.green,
    super.blue,
    super.alpha,
    super.hue,
    this.saturation,
    this.lightness,
  ) : super._();

  /// Hue normalized to degrees in [0, 360); always present for HSL entry.
  @override
  double get hue => super.hue!;

  /// Saturation in 0-100.
  final double saturation;

  /// Lightness in 0-100.
  final double lightness;
}

/// A color entered as a hex `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA` token.
final class HexColorValue extends ColorValue {
  HexColorValue._(super.source, super.red, super.green, super.blue, super.alpha)
    : super._();
}

/// A color entered as a static CSS color name, including `transparent`.
final class NamedColorValue extends ColorValue {
  NamedColorValue._(
    super.source,
    super.red,
    super.green,
    super.blue,
    super.alpha,
  ) : super._();
}

/// Parses one CSS sRGB color expression. Internal formatted input behavior
/// and the legacy component share this seam; it is deliberately not exported
/// publicly.
ColorValue? parseSRGBColor(String value) {
  if (value.runes.any((c) => c < 32 || c > 126)) return null;
  if (value.toLowerCase() == 'transparent') {
    return NamedColorValue._(value, 0, 0, 0, 0);
  }
  final named = cssColorNames[value.toLowerCase()];
  if (named != null) {
    return NamedColorValue._(
      value,
      ((named >> 16) & 255) / 255,
      ((named >> 8) & 255) / 255,
      (named & 255) / 255,
      1,
    );
  }
  final hsl = RegExp(
    r'^hsla?\((.*)\)$',
    caseSensitive: false,
  ).firstMatch(value);
  if (hsl != null) {
    final body = hsl[1]!;
    final legacy = body.contains(',');
    final List<String> parts;
    if (legacy) {
      if (body.contains('/')) return null;
      parts = body.split(',').map((x) => x.trim()).toList();
    } else {
      final slash = body.split('/');
      if (slash.length > 2) return null;
      parts = slash[0].trim().split(RegExp(r'\s+'));
      if (slash.length == 2) parts.add(slash[1].trim());
    }
    if (parts.length != 3 && parts.length != 4) return null;
    final hueMatch = RegExp(
      r'^([+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))(deg|grad|rad|turn)?$',
      caseSensitive: false,
    ).firstMatch(parts[0]);
    if (hueMatch == null) return null;
    final hueNumber = _colorNumberInternal(hueMatch[1]!);
    if (hueNumber == null) return null;
    final unit = hueMatch[2]?.toLowerCase();
    final hue =
        (hueNumber *
            (unit == 'grad'
                ? .9
                : unit == 'turn'
                ? 360
                : unit == 'rad'
                ? 180 / 3.141592653589793
                : 1)) %
        360;
    if (!parts[1].endsWith('%') || !parts[2].endsWith('%')) return null;
    final saturation = _colorNumberInternal(
      parts[1].substring(0, parts[1].length - 1),
    );
    final lightness = _colorNumberInternal(
      parts[2].substring(0, parts[2].length - 1),
    );
    if (saturation == null ||
        lightness == null ||
        saturation < 0 ||
        saturation > 100 ||
        lightness < 0 ||
        lightness > 100) {
      return null;
    }
    var alpha = 1.0;
    if (parts.length == 4) {
      final isPercent = parts[3].endsWith('%');
      final n = _colorNumberInternal(
        isPercent ? parts[3].substring(0, parts[3].length - 1) : parts[3],
      );
      final max = isPercent ? 100 : 1;
      if (n == null || n < 0 || n > max) return null;
      alpha = n / max;
    }
    final s = saturation / 100;
    final l = lightness / 100;
    final a = s * (l < 1 - l ? l : 1 - l);
    double channel(int n) {
      final k = (n + hue / 30) % 12;
      final t = [k - 3, 9 - k, 1.0].reduce((x, y) => x < y ? x : y);
      return l - a * (t > -1 ? t : -1);
    }

    return HslColorValue._(
      value,
      channel(0),
      channel(8),
      channel(4),
      alpha,
      hue,
      saturation,
      lightness,
    );
  }
  final function = RegExp(
    r'^rgba?\((.*)\)$',
    caseSensitive: false,
  ).firstMatch(value);
  if (function != null) {
    final body = function[1]!;
    final legacy = body.contains(',');
    final List<String> parts;
    if (legacy) {
      if (body.contains('/')) return null;
      parts = body.split(',').map((x) => x.trim()).toList();
    } else {
      final slash = body.split('/');
      if (slash.length > 2) return null;
      parts = slash[0].trim().split(RegExp(r'\s+'));
      if (slash.length == 2) parts.add(slash[1].trim());
    }
    if (parts.length != 3 && parts.length != 4) return null;
    if (legacy &&
        parts.take(3).map((x) => x.endsWith('%')).toSet().length != 1) {
      return null;
    }
    final channels = <double>[];
    for (var i = 0; i < parts.length; i++) {
      final token = parts[i];
      final percent = token.endsWith('%');
      final number = percent ? token.substring(0, token.length - 1) : token;
      if (!RegExp(r'^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$')
              .hasMatch(number) ||
          number.replaceAll(RegExp(r'[^0-9]'), '').length > 12) {
        return null;
      }
      final n = double.tryParse(number);
      final max = percent ? 100 : (i == 3 ? 1 : 255);
      if (n == null || !n.isFinite || n < 0 || n > max) return null;
      channels.add(n / max);
    }
    return RgbColorValue._(
      value,
      channels[0],
      channels[1],
      channels[2],
      channels.length == 4 ? channels[3] : 1,
      channels[0] * 255,
      channels[1] * 255,
      channels[2] * 255,
    );
  }
  if (!RegExp(r'^#(?:[a-fA-F0-9]{3,4}|[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$')
      .hasMatch(value)) {
    return null;
  }
  var h = value.substring(1);
  if (h.length <= 4) h = h.split('').map((c) => '$c$c').join();
  if (h.length == 6) h += 'ff';
  return HexColorValue._(
    value,
    int.parse(h.substring(0, 2), radix: 16) / 255,
    int.parse(h.substring(2, 4), radix: 16) / 255,
    int.parse(h.substring(4, 6), radix: 16) / 255,
    int.parse(h.substring(6, 8), radix: 16) / 255,
  );
}

double? _colorNumberInternal(String text) {
  if (!RegExp(r'^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$').hasMatch(text) ||
      text.replaceAll(RegExp(r'[^0-9]'), '').length > 12) {
    return null;
  }
  final n = double.tryParse(text);
  return n != null && n.isFinite ? n : null;
}
