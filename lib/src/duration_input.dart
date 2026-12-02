part of 'text_input.dart';

final class DurationInput {
  DurationInput(
    this.label, {
    required this.durationMode,
    this.signed = false,
    this.allowZero = true,
    this.minimumMicroseconds,
    this.initialValue,
    this.instructions = InstructionDisplay.themeDefault,
    List<String> supplementaryHelp = const [],
    this.colors = ColorThemes.terminalDefault,
    this.structure = PromptStructure.plain,
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (durationMode == DurationInputMode.calendarRelative &&
        minimumMicroseconds != null) {
      throw ArgumentError('Calendar periods do not have an elapsed minimum.');
    }
    if (initialValue != null && _parse(initialValue!) == null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }
  final String label;
  final DurationInputMode durationMode;
  final bool signed;
  final bool allowZero;
  final int? minimumMicroseconds;
  final String? initialValue;
  final InstructionDisplay instructions;
  final List<String> supplementaryHelp;
  final ColorTheme colors;
  final PromptStructure structure;
  bool _active = false;

  DurationValue? _parse(String text) => parseDurationValue(
    text,
    durationMode: durationMode,
    signed: signed,
    allowZero: allowZero,
    minimumMicroseconds: minimumMicroseconds,
  );

  /// The interpretation of the current draft, and whether it is available.
  ///
  /// The content is the same in both interaction modes: the elapsed total in
  /// microseconds, the unapplied calendar components with their sub-day elapsed
  /// total, or the reason the draft has no interpretation. Rich interaction
  /// rewrites the row under the editable row, so it replaces the previous
  /// draft's interpretation instead of piling up in the transcript.
  ({String text, bool unavailable}) _interpretation(String draft) =>
      durationInterpretation(
        draft,
        durationMode: durationMode,
        signed: signed,
        allowZero: allowZero,
        minimumMicroseconds: minimumMicroseconds,
      );

  Future<PromptResult<DurationValue>> prompt({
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
    try {
      final description = durationMode == DurationInputMode.elapsed
          ? 'elapsed; units w d h m s ms us; d is 24 hours, w is 7 days; minimum ${minimumMicroseconds?.toString() ?? (signed ? "none" : "0")} microseconds'
          : 'calendar-relative; whole y mo w d and elapsed h m s ms us; unapplied period';
      final cue = durationMode == DurationInputMode.elapsed
          ? 'elapsed duration; units w d h m s ms us${signed ? '; one global sign allowed' : ''}'
          : 'calendar-relative duration; whole y mo w d plus elapsed h m s ms us; period is unapplied${signed ? '; one global sign allowed' : ''}';
      final sink = source is ScriptedInput
          ? source.output
          : source == null
          ? (session != null
                ? _SessionOutputSink(session)
                : output ?? terminal?.output ?? stdout)
          : null;
      final reviewSpine = _structureSpine(
        outputProfile,
        structure: structure,
        width: null,
        background: colors.background,
        border: colors.border,
      );
      void review(String draft) {
        if (sink == null) return;
        final interpretation = _interpretation(draft);
        reviewSpine.hint(
          sink,
          interpretation.text,
          foreground: interpretation.unavailable
              ? colors.warning
              : colors.muted,
          suppressInScreenReader: false,
        );
      }

      final result =
          await TextInput._(
            '$label ($cue).',
            onChanged: review,
            livePreview: (draft) => _interpretation(draft).text,
            required: true,
            initialValue: initialValue ?? '',
            maxLength: 1024,
            validate: (v) => _parse(v) == null
                ? 'Invalid duration: use unique case-sensitive unit tokens and exact microseconds within bounds.'
                : null,
            instructions: instructions,
            supplementaryHelp: [
              'Duration format: $description; ${signed ? 'one global sign is allowed' : 'amounts are nonnegative'}; ${allowZero ? 'zero is allowed unless below the minimum' : 'zero is forbidden'}. Use ASCII amounts, optional dot fractions where exact, and space-separated case-sensitive tokens; fractions must convert exactly to integer microseconds, with maximum magnitude 9223372036854775807. Calendar periods are unapplied and do not imply an elapsed total.',
              ...supplementaryHelp,
            ],
            colors: colors,
            structure: structure,
          ).prompt(
            source: source,
            mode: mode,
            userPreference: userPreference,
            applicationPreference: applicationPreference,
            output: output,
            terminal: terminal,
            outputProfile: outputProfile,
            session: session,
          );
      if (result is Accepted<String>) return Accepted(_parse(result.value)!);
      if (result is Cancelled<String>) return Cancelled();
      if (result is Interrupted<String>) return Interrupted();
      if (result is InputEnded<String>) return InputEnded();
      return Unavailable((result as Unavailable<String>).reason);
    } finally {
      _active = false;
    }
  }
}
