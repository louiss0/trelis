/// Environment-agnostic formatted text-like input behaviors.
///
/// These immutable blueprints receive decoded input through a prompt surface
/// and submit immutable projections. They do not know how input was acquired,
/// how output is written, or which terminal capabilities were detected. Each
/// family whose editing contract is a single validated text line composes the
/// proven single-line text editing behavior with its own validation, cue,
/// help and outcome conversion, exactly as the pre-migration components
/// delegated their editing to the legacy text input.
///
/// `dart:io` appears only for the [InternetAddress] value parsing the network
/// families own as task semantics; nothing here performs environment
/// detection, acquisition or output.
library;

import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:characters/characters.dart';

import 'formatted_values.dart';
import 'help_menu.dart';
import 'presentation.dart';
import 'projection_text_input.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';
import 'uts46.dart';

/// Immutable port-entry configuration; each invocation creates its own state.
final class ProjectionPortInput {
  ProjectionPortInput(
    this.label, {
    this.allowZero = false,
    this.initialValue = '',
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue.isNotEmpty && parse(initialValue) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final bool allowZero;
  final String initialValue;
  final List<String> supplementaryHelp;

  /// The single-line editing blueprint this family composes. The cue,
  /// validation message and format help are the exact task contract the
  /// pre-migration component constructed.
  ProjectionTextInput textInput() => ProjectionTextInput(
    '$label (ASCII decimal ${allowZero ? '0-65535' : '1-65535'}).',
    initialValue: initialValue,
    required: true,
    validate: (value) => parse(value) == null
        ? 'Enter an ASCII decimal port from ${allowZero ? 0 : 1} to 65535.'
        : null,
    helpTitle: 'PortInput',
    helpWarnings: const ['Availability and reachability are not checked.'],
    helpFormat: [
      'ASCII decimal ${allowZero ? '0 through 65535; zero requests automatic allocation' : '1 through 65535'}.',
    ],
    supplementaryHelp: supplementaryHelp,
  );

  int? parse(String value) {
    if (!RegExp(r'^[0-9]+$').hasMatch(value)) return null;
    final number = int.tryParse(value);
    return number != null && number >= (allowZero ? 0 : 1) && number <= 65535
        ? number
        : null;
  }

  Future<PromptResult<int>> prompt(PromptSurface surface) async {
    final result = await textInput().prompt(surface);
    if (result is Accepted<String>) return Accepted(parse(result.value)!);
    if (result is Cancelled<String>) return Cancelled();
    if (result is Interrupted<String>) return Interrupted();
    if (result is InputEnded<String>) return InputEnded();
    return Unavailable((result as Unavailable<String>).reason);
  }
}

/// Immutable IP-address entry configuration.
final class ProjectionIPAddressInput {
  ProjectionIPAddressInput(
    this.label, {
    this.cidr = false,
    this.scoped = false,
    this.initialValue = '',
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue.isNotEmpty && parse(initialValue) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final bool cidr;
  final bool scoped;
  final String initialValue;
  final List<String> supplementaryHelp;

  ProjectionTextInput textInput() => ProjectionTextInput(
    '$label (numeric IPv4 or IPv6${cidr ? ' with /prefix' : ''}${scoped ? ' and IPv6 %zone' : ''}).',
    required: true,
    initialValue: initialValue,
    validate: (value) => parse(value) == null
        ? 'Enter a valid numeric IPv4 or IPv6 address${cidr ? ' with a family-specific prefix (0-32 or 0-128)' : ''}${scoped ? ' and optional IPv6 %zone' : ''}; brackets and hostnames are not accepted.'
        : null,
    helpTitle: 'IpAddressInput',
    helpWarnings: const [
      'Reachability and interface existence are not checked.',
    ],
    helpRestrictions: const ['Brackets and hostnames are not accepted.'],
    helpFormat: [
      'Numeric IPv4 or IPv6${cidr ? ' with a required family-specific /prefix; host bits are retained' : ''}${scoped ? '; IPv6 zones use % followed by ASCII letters, digits, underscore, hyphen, or dot (zone identity is environment-dependent)' : ''}.',
    ],
    supplementaryHelp: supplementaryHelp,
  );

  IPAddressValue? parse(String value) {
    final parts = value.split('/');
    if (parts.length != (cidr ? 2 : 1)) return null;
    int? prefix;
    if (cidr) {
      if (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(parts[1])) return null;
      prefix = int.tryParse(parts[1]);
      if (prefix == null) return null;
    }
    final zones = parts[0].split('%');
    if (zones.length > 2 ||
        (zones.length == 2 &&
            (!scoped || !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(zones[1])))) {
      return null;
    }
    final raw = zones[0];
    if (raw.contains('.')) {
      final ipv4 = raw.substring(raw.lastIndexOf(':') + 1).split('.');
      if (ipv4.length != 4 ||
          ipv4.any(
            (octet) =>
                !RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(octet) ||
                int.parse(octet) > 255,
          )) {
        return null;
      }
    }
    if (raw.contains('[') || raw.contains(']')) return null;
    final address = InternetAddress.tryParse(raw);
    if (address == null ||
        (zones.length == 2 && address.type != InternetAddressType.IPv6) ||
        (prefix != null &&
            prefix > (address.type == InternetAddressType.IPv4 ? 32 : 128))) {
      return null;
    }
    return composeIPAddressValue(
      value,
      address,
      prefix,
      zones.length == 2 ? zones[1] : null,
    );
  }

  Future<PromptResult<IPAddressValue>> prompt(PromptSurface surface) async {
    final result = await textInput().prompt(surface);
    if (result is Accepted<String>) return Accepted(parse(result.value)!);
    if (result is Cancelled<String>) return Cancelled();
    if (result is Interrupted<String>) return Interrupted();
    if (result is InputEnded<String>) return InputEnded();
    return Unavailable((result as Unavailable<String>).reason);
  }
}

/// Immutable bare SMTP mailbox entry configuration.
final class ProjectionEmailInput {
  ProjectionEmailInput(
    this.label, {
    this.smtpUtf8 = false,
    this.initialValue = '',
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (initialValue.isNotEmpty && validate(initialValue) != null) {
      throw ArgumentError('Invalid initial email address.');
    }
  }

  final String label;
  final bool smtpUtf8;
  final String initialValue;
  final List<String> supplementaryHelp;

  ProjectionTextInput textInput() => ProjectionTextInput(
    '$label (bare SMTP address${smtpUtf8 ? '; SMTPUTF8 local part allowed' : '; ASCII local part'}).',
    initialValue: initialValue,
    required: true,
    validate: validate,
    helpTitle: 'EmailInput',
    helpWarnings: const [
      'Deliverability and transport availability are not checked.',
    ],
    helpRestrictions: [
      smtpUtf8
          ? 'SMTPUTF8 is required for Unicode local parts.'
          : 'Local parts must be ASCII.',
    ],
    helpFormat: const [
      'One bare SMTP mailbox. IDNA domains and address literals are accepted.',
    ],
    supplementaryHelp: supplementaryHelp,
  );

  String? validate(String value) {
    const error = 'Enter one valid bare SMTP address.';
    final at = value.lastIndexOf('@');
    if (at <= 0 || at == value.length - 1) return error;
    final local = value.substring(0, at);
    final domain = value.substring(at + 1);
    if (utf8encodeLength(local) > 64) return error;
    if (!smtpUtf8 && local.runes.any((r) => r > 127)) return error;
    if (local.startsWith('"')) {
      if (local.length < 2 || !local.endsWith('"')) return error;
      var escape = false;
      for (final r in local.substring(1, local.length - 1).runes) {
        if (r < 32 || r == 127) return error;
        if (escape) {
          escape = false;
          continue;
        }
        if (r == 92) {
          escape = true;
          continue;
        }
        if (r == 34) return error;
      }
      if (escape) return error;
    } else {
      if (local.startsWith('.') ||
          local.endsWith('.') ||
          local.contains('..')) {
        return error;
      }
      for (final r in local.runes) {
        if (r > 127 && smtpUtf8) continue;
        if (!RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]$")
            .hasMatch(String.fromCharCode(r))) {
          return error;
        }
      }
    }
    if (domain.startsWith('[') && domain.endsWith(']')) {
      final raw = domain.substring(1, domain.length - 1);
      final ipv6 =
          raw.length >= 5 && raw.substring(0, 5).toLowerCase() == 'ipv6:';
      final address = InternetAddress.tryParse(ipv6 ? raw.substring(5) : raw);
      if (address == null ||
          address.type !=
              (ipv6 ? InternetAddressType.IPv6 : InternetAddressType.IPv4) ||
          (!ipv6 && !strictIpv4(raw)) ||
          raw.contains('%') ||
          utf8encodeLength(value) > 254) {
        return error;
      }
    } else {
      try {
        final ascii = const Uts46().toAscii(domain);
        if (ascii.endsWith('.') ||
            utf8encodeLength(local) + 1 + ascii.length > 254) {
          return error;
        }
      } on FormatException {
        return error;
      }
    }
    return null;
  }

  /// The post-acceptance domain interpretation line. This is fixed task
  /// content derived from the accepted answer; rendering owns how and where
  /// the line is written.
  static String interpretationOf(String value) {
    final domain = value.substring(value.lastIndexOf('@') + 1);
    if (domain.startsWith('[')) {
      return 'Transport address literal: $domain.';
    }
    const idna = Uts46();
    return 'Domain interpretation -- Unicode: ${idna.toUnicode(domain)}; ASCII: ${idna.toAscii(domain)}.';
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) =>
      textInput().prompt(surface);
}

/// Strict dotted-quad IPv4 spelling check shared by the network families.
bool strictIpv4(String value) {
  final parts = value.split('.');
  return parts.length == 4 &&
      parts.every(
        (p) =>
            RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(p) && int.parse(p) <= 255,
      );
}

/// UTF-8 byte length without exposing encoding machinery to behavior logic.
int utf8encodeLength(String value) {
  var length = 0;
  for (final rune in value.runes) {
    length += rune < 0x80
        ? 1
        : rune < 0x800
        ? 2
        : rune < 0x10000
        ? 3
        : 4;
  }
  return length;
}

/// Immutable base-ten numeric entry configuration.
final class ProjectionNumberInput {
  ProjectionNumberInput(
    this.label, {
    this.convention,
    this.conventionProvider,
    this.decimal = false,
    this.minimum,
    this.maximum,
    this.precision,
    this.required = true,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (precision != null && precision! < 0) {
      throw ArgumentError.value(precision, 'precision');
    }
    for (final bound in [minimum, maximum]) {
      if (bound != null &&
          (parseExactDecimal(bound) == null ||
              (!decimal && bound.contains('.')))) {
        throw ArgumentError.value(bound, 'bound');
      }
    }
    if (minimum != null &&
        maximum != null &&
        compareExactDecimals(
              parseExactDecimal(minimum!)!,
              parseExactDecimal(maximum!)!,
            ) >
            0) {
      throw ArgumentError('Minimum exceeds maximum.');
    }
  }

  final String label;
  final NumericConvention? convention;

  /// The convention source used when [convention] is absent. System locale
  /// detection is an environment concern supplied by the caller; behavior
  /// only invokes the injected provider.
  final NumericConvention? Function()? conventionProvider;
  final bool decimal;
  final String? minimum;
  final String? maximum;
  final int? precision;
  final bool required;
  final List<String> supplementaryHelp;

  String? validateValue(String value, NumericConvention convention) {
    if (value.isEmpty && !required) return null;
    final canonical = convention.canonical(value, decimal);
    if (canonical == null) {
      return 'Enter a complete base-ten number using the stated convention.';
    }
    final number = parseExactDecimal(canonical)!;
    if ((precision != null && number.$2 > precision!) ||
        (minimum != null &&
            compareExactDecimals(number, parseExactDecimal(minimum!)!) < 0) ||
        (maximum != null &&
            compareExactDecimals(number, parseExactDecimal(maximum!)!) > 0)) {
      return 'Value exceeds the declared bounds or precision.';
    }
    return null;
  }

  /// Resolves the active convention exactly once per invocation. System
  /// locale detection, when no explicit convention or provider was supplied,
  /// is an environment concern the composition layer injects as
  /// [conventionProvider]; behavior only invokes the injected closure.
  NumericConvention? resolveConvention() =>
      convention ?? conventionProvider?.call();

  /// The unavailable reason when no convention can be resolved.
  static const unavailableReason =
      'System numeric conventions could not be resolved; supply an explicit supported convention.';

  /// The single-line editing blueprint for one resolved convention. The cue,
  /// validation and format help are the exact task contract the
  /// pre-migration component constructed.
  ProjectionTextInput textInputFor(NumericConvention resolved) {
    const digits = '1234567';
    final plain = '$digits${decimal ? '${resolved.decimalSeparator}89' : ''}';
    String group() {
      if (resolved.grouping.isEmpty) return digits;
      final groups = <String>[];
      var end = digits.length;
      var index = 0;
      while (end > 0) {
        final size =
            resolved.grouping[index < resolved.grouping.length
                ? index
                : resolved.grouping.length - 1];
        final start = end - size < 0 ? 0 : end - size;
        groups.insert(0, digits.substring(start, end));
        end = start;
        index++;
      }
      return groups.join(resolved.groupingSeparator);
    }

    final grouped =
        '${group()}${decimal ? '${resolved.decimalSeparator}89' : ''}';
    final nativeExample = String.fromCharCodes(
      grouped.runes.map(
        (r) => r >= 48 && r <= 57
            ? resolved.nativeDigits.runes.elementAt(r - 48)
            : r,
      ),
    );
    final negativeExample = switch (resolved.negativePattern) {
      NumericNegativePattern.leading => '${resolved.negativeSign}$plain',
      NumericNegativePattern.trailing => '$plain${resolved.negativeSign}',
      NumericNegativePattern.leadingSpace => '${resolved.negativeSign} $plain',
      NumericNegativePattern.trailingSpace => '$plain ${resolved.negativeSign}',
      NumericNegativePattern.parentheses => '($plain)',
    };
    final details =
        '${required ? 'Required' : 'Optional'} ${decimal ? 'decimal' : 'integer'} mode; ${convention == null ? 'system or provided' : 'explicit override'} convention; decimal separator ${resolved.decimalSeparator}; ${resolved.grouping.isEmpty ? 'grouping not supported' : 'grouping separator ${resolved.groupingSeparator}; grouping ${resolved.grouping.join(',')}; grouped example $grouped'}; ungrouped example $plain; positive example $plain; negative example $negativeExample; ASCII digits 0123456789; native digits ${resolved.nativeDigits}; native example $nativeExample${minimum == null ? '' : '; minimum $minimum'}${maximum == null ? '' : '; maximum $maximum'}${precision == null ? '' : '; maximum $precision decimal places'}.';
    final cue =
        '$label (${decimal ? 'decimal' : 'integer'} numeric entry; decimal separator ${resolved.decimalSeparator}${resolved.grouping.isEmpty ? '; no grouping' : '; grouping separator ${resolved.groupingSeparator}'})';
    return ProjectionTextInput(
      cue,
      required: required,
      validate: (value) => validateValue(value, resolved),
      helpTitle: 'NumberInput',
      helpFormat: [
        'Base-ten ${decimal ? 'decimal' : 'integer'} values use the active numeric convention. $details',
      ],
      supplementaryHelp: supplementaryHelp,
    );
  }

  /// Runs editing and outcome conversion for one resolved convention.
  Future<PromptResult<NumericAnswer?>> promptWithConvention(
    PromptSurface surface,
    NumericConvention resolved,
  ) async {
    final result = await textInputFor(resolved).prompt(surface);
    if (result is Accepted<String>) {
      if (result.value.isEmpty) return Accepted(null);
      final exact = parseExactDecimal(
        resolved.canonical(result.value, decimal)!,
      )!;
      return Accepted(composeNumericAnswer(result.value, exact.$1, exact.$2));
    }
    if (result is Cancelled<String>) return Cancelled();
    if (result is Interrupted<String>) return Interrupted();
    if (result is InputEnded<String>) return InputEnded();
    return Unavailable((result as Unavailable<String>).reason);
  }

  Future<PromptResult<NumericAnswer?>> prompt(PromptSurface surface) {
    final resolved = resolveConvention();
    if (resolved == null) {
      return Future.value(Unavailable<NumericAnswer?>(unavailableReason));
    }
    return promptWithConvention(surface, resolved);
  }
}

/// Immutable textual sRGB color entry configuration.
///
/// The editing contract is the validated single line the pre-migration
/// component delegated to the legacy text input, plus the live preview of
/// the current draft: the parsed value with its approximate rounded hex, or
/// the reason no preview is available. The preview is pure task logic — rows
/// and the unavailable fact — while rendering owns its measurement, colour
/// and placement.
final class ProjectionColorInput {
  ProjectionColorInput(
    this.label, {
    this.required = true,
    this.initialValue = '',
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue.isNotEmpty && parseSRGBColor(initialValue) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final bool required;
  final String initialValue;
  final List<String> supplementaryHelp;

  /// The preview of one draft, as the rows it is read as — the exact content
  /// the pre-migration preview produced in both interaction modes.
  static ({List<String> rows, bool unavailable}) previewRows(String text) {
    final value = parseSRGBColor(text);
    if (value == null) {
      return (
        rows: [
          text.isEmpty
              ? 'Preview unavailable: no color entered.'
              : 'Preview unavailable: draft is not a valid color.',
        ],
        unavailable: true,
      );
    }
    String byte(double v) =>
        (v * 255).round().toRadixString(16).padLeft(2, '0');
    return (
      rows: [
        'Value: ${value.source}. sRGB: ${value.red}, ${value.green}, ${value.blue}. Alpha: ${value.alpha}.${value.hue == null ? '' : ' Hue: ${value.hue} degrees (modulo 360).'}',
        'approximate rounded hex preview: #${byte(value.red)}${byte(value.green)}${byte(value.blue)}${byte(value.alpha)} (not the stored value).',
      ],
      unavailable: false,
    );
  }

  /// The single-line editing blueprint this family composes. The cue,
  /// validation message, format help and live preview hook are the task
  /// contract this component constructs.
  ProjectionTextInput textInput() => ProjectionTextInput(
    '$label (CSS sRGB color: hex, RGB, HSL, or static name).',
    required: required,
    initialValue: initialValue,
    validate: (value) =>
        value.isEmpty && !required || parseSRGBColor(value) != null ? null : 'Enter a valid sRGB color: hex like #ff0000, rgb()/hsl() like hsl(200 50% 50%), or a static name like red. RGB channels must be 0-255 or 0-100%; HSL saturation and lightness 0-100%; alpha 0-1 or 0-100%. Use at most 12 digits per number; expressions and other color spaces are not supported.',
    preview: (draft) {
      final report = previewRows(draft);
      return TextInputPreview(
        rows: [for (final row in report.rows) DisplayText.from(row)],
        unavailable: report.unavailable,
      );
    },
    helpTitle: 'ColorInput',
    helpRestrictions: const [
      'Expressions and other colour spaces are not supported.',
      'ASCII decimals use at most 12 digits.',
    ],
    helpFormat: const [
      'CSS Color 4 sRGB #RGB, #RGBA, #RRGGBB, #RRGGBBAA, rgb()/hsl() functions, and static names.',
      'Examples: #ff0000, rgb(255 0 0), rgb(255, 0, 0, 0.5), hsl(200 50% 50%), hsla(200deg, 50%, 50%, 0.5), red, transparent.',
      'Alpha is last (0-1 or 0-100%); hue accepts deg, grad, rad or turn (wraps modulo 360); RGB channels 0-255 or 0-100%; HSL S/L 0-100%.',
    ],
    supplementaryHelp: supplementaryHelp,
  );

  /// Runs editing and outcome conversion.
  Future<PromptResult<ColorValue?>> prompt(PromptSurface surface) async {
    final result = await textInput().prompt(surface);
    if (result is Accepted<String>) {
      final value = result.value.isEmpty ? null : parseSRGBColor(result.value)!;
      return Accepted(value);
    }
    if (result is Cancelled<String>) return Cancelled();
    if (result is Interrupted<String>) return Interrupted();
    if (result is InputEnded<String>) return InputEnded();
    return Unavailable((result as Unavailable<String>).reason);
  }
}

/// Immutable protected-URL entry configuration.
///
/// The draft is hidden throughout editing because it may embed credentials:
/// no projection ever carries the draft, its length, its caret or its paste
/// provenance. Application-supplied supplementary help is retained as
/// immutable configuration for contract compatibility and intentionally not
/// presented, exactly as the pre-migration component never presented it.
final class ProjectionURLInput {
  ProjectionURLInput(
    this.label, {
    required Set<String> allowedSchemes,
    List<String> supplementaryHelp = const [],
  }) : allowedSchemes = Set.unmodifiable(allowedSchemes),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (allowedSchemes.isEmpty ||
        allowedSchemes.any((s) => s != 'http' && s != 'https')) {
      throw ArgumentError.value(allowedSchemes, 'allowedSchemes');
    }
  }

  final String label;
  final Set<String> allowedSchemes;
  final List<String> supplementaryHelp;

  static final _help = const HelpMenu(
    title: 'UrlInput',
    warnings: [
      'Drafts are hidden.',
      'Accepted output may describe host interpretation but makes no availability or reachability claim.',
    ],
    restrictions: ['Requires an absolute URL with an allowed scheme.'],
    shortcuts: [
      HelpEntry('Enter', 'Validate and submit URL'),
      HelpEntry('F1', 'Open help'),
      HelpEntry('Escape', 'Dismiss help or cancel'),
      HelpEntry('Ctrl+C', 'Interrupt'),
    ],
  ).render();

  String? validate(String value) {
    const error =
        'Enter a valid absolute URL with an allowed scheme and no user information.';
    final match = RegExp(
      r'^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^\/?#]*)(.*)$',
      dotAll: true,
    ).firstMatch(value);
    if (match == null || !allowedSchemes.contains(match[1]!.toLowerCase())) {
      return error;
    }
    final authority = match[2]!;
    final tail = match[3]!;
    if (tail.indexOf('#') != tail.lastIndexOf('#') ||
        tail.runes.any(
          (r) =>
              r < 128 &&
              !RegExp(r"^[A-Za-z0-9\-._~!$&'()*+,;=:@/?#%]$")
                  .hasMatch(String.fromCharCode(r)),
        )) {
      return error;
    }
    if (authority.isEmpty ||
        authority.contains('@') ||
        value.runes.any((r) => r <= 32 || (r >= 127 && r <= 159) || r == 92) ||
        RegExp(r'%(?![0-9A-Fa-f]{2})').hasMatch(value)) {
      return error;
    }
    String host;
    String rest;
    if (authority.startsWith('[')) {
      final end = authority.indexOf(']');
      if (end < 0) return error;
      host = authority.substring(1, end);
      rest = authority.substring(end + 1);
      final address = InternetAddress.tryParse(host);
      if (address == null ||
          address.type != InternetAddressType.IPv6 ||
          host.contains('%')) {
        return error;
      }
    } else {
      final colon = authority.indexOf(':');
      host = colon < 0 ? authority : authority.substring(0, colon);
      rest = colon < 0 ? '' : authority.substring(colon);
      if (host.isEmpty || host.contains('%')) return error;
      if (RegExp(r'^[0-9.]+$').hasMatch(host) && !strictIpv4(host)) {
        return error;
      }
      try {
        const Uts46().toAscii(host);
      } on FormatException {
        return error;
      }
    }
    if (rest.isNotEmpty) {
      if (!RegExp(r'^:[0-9]+$').hasMatch(rest)) return error;
      final port = int.tryParse(rest.substring(1));
      if (port == null || port > 65535) return error;
    }
    return null;
  }

  /// The post-acceptance host interpretation line for a validated value, or
  /// null when the host is a bracketed literal the contract does not
  /// describe. Fixed task content derived from the accepted answer;
  /// rendering owns how and where the line is written.
  static String? interpretationOf(String value) {
    final authority = value
        .substring(value.indexOf('//') + 2)
        .split(RegExp(r'[/\?#]'))
        .first;
    if (authority.startsWith('[')) return null;
    final host = authority.split(':').first;
    const idna = Uts46();
    return 'Host interpretation -- Unicode: ${idna.toUnicode(host)}; ASCII: ${idna.toAscii(host)}.';
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    // The hidden draft. Editing is defined over grapheme clusters; neither
    // value nor caret ever enters a projection.
    var chars = <String>[];
    var caret = 0;
    var helpVisible = false;

    void emit({
      bool echoEntry = false,
      URLInputNotice? notice,
      URLInputSubmission? submission,
    }) {
      surface.present(
        URLInputProjection(
          label: DisplayText.from(label),
          echoEntry: echoEntry,
          notice: notice,
          help: helpVisible
              ? [for (final line in _help.split('\n')) DisplayText.from(line)]
              : null,
          helpActive: helpVisible,
          submission: submission,
        ),
      );
    }

    /// Inserts [text] into the hidden draft, resegmenting grapheme clusters
    /// so fragmented input joins the cluster it completes. Returns the
    /// notice a rejection produces, or null when the insertion happened.
    URLInputNotice? insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        return URLInputNotice(
          URLInputNoticeKind.editorWarning,
          DisplayText.from('Paste rejected: single-line printable text only.'),
        );
      }
      final added = text.characters.toList();
      chars.insertAll(caret, added);
      final caretOffset = chars.take(caret + added.length).join().length;
      final joined = chars.join().characters.toList();
      var offset = 0;
      var newCaret = 0;
      for (var index = 0; index < joined.length; index++) {
        final end = offset + joined[index].length;
        if (offset < caretOffset) newCaret = index + 1;
        offset = end;
      }
      chars = joined;
      caret = newCaret;
      return null;
    }

    emit(echoEntry: true);
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptRejectedInputEvent) {
        emit(
          echoEntry: true,
          notice: URLInputNotice(
            URLInputNoticeKind.editorWarning,
            DisplayText.from(event.reason),
          ),
        );
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          final rejection = insert(event.text, event.paste);
          emit(echoEntry: true, notice: rejection);
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit(echoEntry: true);
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted<String>();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled<String>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;

      if (key == PromptSurfaceKey.enter) {
        final value = chars.join();
        const submission = URLInputSubmission();
        final error = validate(value);
        if (error != null) {
          // Editing recovers with the draft retained; the re-entered editing
          // session places the caret at the end exactly as the pre-migration
          // editor did when validation returned the draft for repair.
          caret = chars.length;
          emit(
            submission: submission,
            notice: URLInputNotice(
              URLInputNoticeKind.validationFailure,
              DisplayText.from(error),
            ),
          );
          continue;
        }
        emit(submission: submission);
        return Accepted<String>(value);
      }

      if (key == PromptSurfaceKey.arrowLeft) {
        if (caret > 0) caret--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (caret < chars.length) caret++;
      } else if (key == PromptSurfaceKey.home) {
        caret = 0;
      } else if (key == PromptSurfaceKey.end) {
        caret = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (caret < chars.length) chars.removeAt(caret);
      }
      // Keys this component does not use are ignored input: they neither
      // edit the draft nor suppress the echo point every key produces.
      emit(echoEntry: true);
    }
  }
}
