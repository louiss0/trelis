part of 'text_input.dart';

/// Textual sRGB color entry.
final class ColorInput {
  ColorInput(
    String label, {
    this.required = true,
    String initialValue = '',
    this.instructions = InstructionDisplay.themeDefault,
    List<String> supplementaryHelp = const [],
    this.colors = ColorThemes.terminalDefault,
    this.structure = PromptStructure.plain,
  }) : initialValue = initialValue,
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (initialValue.isNotEmpty && parseSRGBColor(initialValue) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
    _input = TextInput._(
      '$label (CSS sRGB color: hex, RGB, HSL, or static name).',
      required: required,
      initialValue: this.initialValue,
      onChanged: _showPreview,
      livePreview: (draft) => _preview(draft).rows.join('\n'),
      validate: (value) =>
          value.isEmpty && !required || parseSRGBColor(value) != null ? null : 'Enter a valid sRGB color: hex, static name, or literal RGB/HSL. RGB channels must be 0-255 or 0-100%; HSL saturation and lightness 0-100%; alpha 0-1 or 0-100%. Use at most 12 digits per number; expressions and other color spaces are not supported.',
      instructions: instructions,
      supplementaryHelp: [
        'Color format: CSS Color 4 sRGB #RGB, #RGBA, #RRGGBB, #RRGGBBAA, literal RGB/HSL, and static names. Alpha is last, hue wraps modulo 360 degrees, and ASCII decimals use at most 12 digits. Expressions and other colour spaces are not supported.',
        ...supplementaryHelp,
      ],
      colors: colors,
      structure: structure,
    );
  }
  final bool required;
  final String initialValue;
  final InstructionDisplay instructions;
  final List<String> supplementaryHelp;
  final ColorTheme colors;
  final PromptStructure structure;
  late final TextInput _input;
  StringSink? _sink;
  OutputProfile? _previewProfile;
  bool _active = false;

  /// The preview of the current draft, as the rows it is read as.
  ///
  /// The content is the same in both interaction modes: the parsed value with
  /// its approximate rounded hex, or the reason no preview is available. Rich
  /// interaction gives the rows to the editor, which rewrites them under the
  /// editable row, so they replace the previous draft's preview instead of
  /// piling up in the transcript.
  ({List<String> rows, bool unavailable}) _preview(String text) {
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

  /// Presents one preview of the current draft in a linear transcript.
  ///
  /// A preview is a state change rather than a stage, so it is written as the
  /// stage's compact event block instead of a new enclosure: a keystroke must
  /// not repaint a frame. The frame's own width comes from the output profile
  /// the prompt actually runs under, so the wrapped preview never claims more
  /// columns than the terminal offers.
  void _showPreview(String text) {
    final sink = _sink;
    if (sink == null) return;
    final previewProfile = _previewProfile;
    final preview = _structureSpine(
      previewProfile,
      structure: structure,
      width: previewProfile == null ? null : _textInputWidth(previewProfile),
      background: colors.background,
      border: colors.border,
    );
    final report = _preview(text);
    if (report.unavailable) {
      // A preview that withdraws the previous interpretation is one compact
      // warning hint rather than a body row.
      preview.hint(
        sink,
        report.rows.single,
        foreground: colors.warning,
        suppressInScreenReader: false,
      );
      return;
    }
    for (var row = 0; row < report.rows.length; row++) {
      preview.write(
        sink,
        report.rows[row],
        foreground: colors.foreground,
        compact: true,
        closes: row == report.rows.length - 1,
      );
    }
  }

  Future<PromptResult<ColorValue?>> prompt({
    PromptSource? source,
    PromptMode? mode,
    PromptMode? userPreference,
    PromptMode? applicationPreference,
    Stdout? output,
    TerminalIo? terminal,
    OutputProfile? outputProfile,
    TerminalSession? session,
  }) async {
    if (_active) throw StateError('A prompt session is already active.');
    _active = true;
    _sink = source is ScriptedInput
        ? source.output
        : source == null
        ? (session != null
              ? _SessionOutputSink(session)
              : output ?? terminal?.output ?? stdout)
        : null;
    _previewProfile = source is ScriptedInput
        ? _effectiveOutputProfile(source, outputProfile)
        : outputProfile;
    try {
      final result = await _input.prompt(
        source: source,
        mode: mode,
        userPreference: userPreference,
        applicationPreference: applicationPreference,
        output: output,
        terminal: terminal,
        outputProfile: outputProfile,
        session: session,
      );
      if (result is Accepted<String>) {
        final value = result.value.isEmpty
            ? null
            : parseSRGBColor(result.value)!;
        return Accepted(value);
      }
      if (result is Cancelled<String>) return Cancelled();
      if (result is Interrupted<String>) return Interrupted();
      if (result is InputEnded<String>) return InputEnded();
      return Unavailable((result as Unavailable<String>).reason);
    } finally {
      _sink = null;
      _active = false;
    }
  }
}
