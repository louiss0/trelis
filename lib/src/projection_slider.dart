/// Environment-agnostic Slider and RangeSlider behavior.
///
/// These implementations consume decoded logical input through a prompt
/// surface and submit immutable typed projections. They know exact decimal,
/// validation, workflow and outcome rules; they do not know terminal byte
/// sequences, geometry, glyphs, colour, measurement, acquisition or output
/// ownership.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

(BigInt, int)? _decimal(String text) {
  if (!RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return (BigInt.parse(parts.join()), parts.length == 2 ? parts[1].length : 0);
}

int _compare((BigInt, int) a, (BigInt, int) b) {
  final scale = a.$2 > b.$2 ? a.$2 : b.$2;
  return (a.$1 * BigInt.from(10).pow(scale - a.$2)).compareTo(
    b.$1 * BigInt.from(10).pow(scale - b.$2),
  );
}

String _addDecimal(String value, String step, int direction) {
  final a = _decimal(value)!;
  final b = _decimal(step)!;
  final scale = a.$2 > b.$2 ? a.$2 : b.$2;
  final number =
      a.$1 * BigInt.from(10).pow(scale - a.$2) +
      b.$1 * BigInt.from(10).pow(scale - b.$2) * BigInt.from(direction);
  final negative = number.isNegative;
  var digits = number.abs().toString().padLeft(scale + 1, '0');
  if (scale > 0) {
    digits =
        '${digits.substring(0, digits.length - scale)}.${digits.substring(digits.length - scale)}';
  }
  return '${negative ? '-' : ''}$digits';
}

final class _DecimalDomain {
  _DecimalDomain({
    required this.minimum,
    required this.maximum,
    required this.step,
    this.precision,
  });

  final String minimum;
  final String maximum;
  final String step;
  final int? precision;

  String? validate(String value) {
    final number = _decimal(value);
    final min = _decimal(minimum)!;
    final max = _decimal(maximum)!;
    final increment = _decimal(step)!;
    if (number == null ||
        (precision != null && number.$2 > precision!) ||
        _compare(number, min) < 0 ||
        _compare(number, max) > 0) {
      return 'Enter a value between $minimum and $maximum on the $step grid.';
    }
    final scale = [
      number.$2,
      min.$2,
      increment.$2,
    ].reduce((a, b) => a > b ? a : b);
    final n = number.$1 * BigInt.from(10).pow(scale - number.$2);
    final m = min.$1 * BigInt.from(10).pow(scale - min.$2);
    final s = increment.$1 * BigInt.from(10).pow(scale - increment.$2);
    return (n - m) % s == BigInt.zero
        ? null
        : 'Enter a value between $minimum and $maximum on the $step grid.';
  }

  static void validateConfiguration({
    required String minimum,
    required String maximum,
    required String step,
    int? precision,
  }) {
    final min = _decimal(minimum);
    final max = _decimal(maximum);
    final increment = _decimal(step);
    if (min == null ||
        max == null ||
        increment == null ||
        _compare(min, max) > 0 ||
        increment.$1 <= BigInt.zero ||
        (precision != null &&
            (precision < 0 ||
                min.$2 > precision ||
                max.$2 > precision ||
                increment.$2 > precision))) {
      throw ArgumentError('Invalid slider bounds or step.');
    }
  }
}

enum _EditorKeyResult { active, submit, cancelEditing }

final class _SliderEditorState {
  _SliderEditorState(
    this.endpoint,
    String initial, {
    required this.linear,
    required this.helpText,
  }) : chars = initial.characters.toList(growable: true),
       provenance = List<bool>.filled(
         initial.characters.length,
         false,
         growable: true,
       ) {
    caret = chars.length;
  }

  SliderEditorEndpoint endpoint;
  final bool linear;
  final String helpText;
  List<String> chars;
  List<bool> provenance;
  late int caret;
  var helpVisible = false;
  String? pasteRejection;

  String get text => chars.join();

  void reset(SliderEditorEndpoint nextEndpoint, String initial) {
    endpoint = nextEndpoint;
    chars = initial.characters.toList(growable: true);
    provenance = List<bool>.filled(chars.length, false, growable: true);
    caret = chars.length;
    helpVisible = false;
    pasteRejection = null;
  }

  void clear() {
    chars = <String>[];
    provenance = <bool>[];
    caret = 0;
  }

  void insert(String text, bool paste) {
    pasteRejection = null;
    if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
      pasteRejection = 'Paste rejected: single-line printable text only.';
      return;
    }
    final added = text.characters.toList();
    chars.insertAll(caret, added);
    provenance.insertAll(caret, List<bool>.filled(added.length, paste));
    caret += added.length;

    final caretOffset = chars.take(caret).join().length;
    final flags = <bool>[];
    for (var index = 0; index < chars.length; index++) {
      flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
    }
    chars = chars.join().characters.toList(growable: true);
    provenance = <bool>[];
    var offset = 0;
    caret = 0;
    for (var index = 0; index < chars.length; index++) {
      final end = offset + chars[index].length;
      provenance.add(flags.sublist(offset, end).contains(true));
      if (offset < caretOffset) caret = index + 1;
      offset = end;
    }
  }

  _EditorKeyResult key(PromptSurfaceKey key) {
    pasteRejection = null;
    if (key == PromptSurfaceKey.escape) {
      if (helpVisible) {
        helpVisible = false;
        return _EditorKeyResult.active;
      }
      return _EditorKeyResult.cancelEditing;
    }
    if (key == PromptSurfaceKey.help) {
      if (!helpVisible) helpVisible = true;
      return _EditorKeyResult.active;
    }
    if (helpVisible) return _EditorKeyResult.active;
    switch (key) {
      case PromptSurfaceKey.enter:
        return _EditorKeyResult.submit;
      case PromptSurfaceKey.arrowLeft:
        if (caret > 0) caret--;
      case PromptSurfaceKey.arrowRight:
        if (caret < chars.length) caret++;
      case PromptSurfaceKey.home:
        caret = 0;
      case PromptSurfaceKey.end:
        caret = chars.length;
      case PromptSurfaceKey.backspace:
      case PromptSurfaceKey.backspaceDelete:
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      case PromptSurfaceKey.delete:
        if (caret < chars.length) {
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      case PromptSurfaceKey.arrowUp:
      case PromptSurfaceKey.arrowDown:
      case PromptSurfaceKey.pageUp:
      case PromptSurfaceKey.pageDown:
      case PromptSurfaceKey.insert:
      case PromptSurfaceKey.tab:
      case PromptSurfaceKey.backtab:
      case PromptSurfaceKey.finish:
      case PromptSurfaceKey.interrupt:
      case PromptSurfaceKey.escape:
      case PromptSurfaceKey.help:
      case PromptSurfaceKey.f2:
        // Vertical, paging, tab and insertion keys are decoded input consumed
        // by this editor but deliberately have no draft-editing meaning.
        break;
    }
    return _EditorKeyResult.active;
  }

  SliderEditorProjection projection() => SliderEditorProjection(
    endpoint: endpoint,
    editable: TextInputEditableRegion(
      beforeCaret: DisplayText.from(chars.take(caret).join()),
      afterCaret: DisplayText.from(chars.skip(caret).join()),
    ),
    caret: caret,
    length: chars.length,
    help: helpVisible
        ? [for (final line in helpText.split('\n')) DisplayText.from(line)]
        : null,
    helpActive: helpVisible,
  );
}

/// Immutable exact-decimal Slider configuration and projection behavior.
final class ProjectionSlider {
  ProjectionSlider(
    this.label, {
    required this.minimum,
    required this.maximum,
    required this.step,
    this.initialValue,
    this.precision,
    this.units,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty ||
        label.runes.any((c) => c < 32 || c == 127) ||
        (units != null && units!.runes.any((c) => c < 32 || c == 127))) {
      throw ArgumentError('Invalid label or units.');
    }
    _DecimalDomain.validateConfiguration(
      minimum: minimum,
      maximum: maximum,
      step: step,
      precision: precision,
    );
    if (initialValue != null && _validate(initialValue!) != null) {
      throw ArgumentError.value(initialValue, 'initialValue');
    }
  }

  final String label;
  final String minimum;
  final String maximum;
  final String step;
  final String? initialValue;
  final int? precision;
  final String? units;
  final List<String> supplementaryHelp;

  String get _unitsCue => units == null ? '' : ', units $units';
  String get _precisionCue => precision == null
      ? ''
      : ', maximum $precision decimal place${precision == 1 ? '' : 's'}';
  String get _formatCue =>
      'Accepted format: between $minimum and $maximum on the $step grid$_unitsCue$_precisionCue; entries are never rounded or clipped.';

  late final _domain = _DecimalDomain(
    minimum: minimum,
    maximum: maximum,
    step: step,
    precision: precision,
  );

  String? _validate(String value) => _domain.validate(value);

  /// Internal exact-grid validation shared with the session adapter's
  /// supplied-answer compatibility path.
  String? validateValue(String value) => _validate(value);

  String _help({required bool linear, SliderControlFocus? focus}) {
    if (linear) {
      return HelpMenu(
        title: 'Slider — Entering the value',
        restrictions: [
          'A value is required; an empty line is refused.',
          'Invalid entries keep the draft for correction.',
          'Must be on the $step grid inside the bounds.',
        ],
        commands: standardLinearCommands,
        commandNote: shortCommandQuotingNote,
        format: [_formatCue],
      ).render();
    }
    return switch (focus) {
      SliderControlFocus.edit => HelpMenu(
        title: 'Slider — Editing the value',
        restrictions: [
          'Draft is never rounded; Submit accepts only a value on the $step grid.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Finish editing'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
      SliderControlFocus.submit => HelpMenu(
        title: 'Slider — Submit',
        restrictions: [
          'Accepts only when on the $step grid and inside the bounds; otherwise the error keeps the draft.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Accept displayed value'),
          HelpEntry('Tab', 'Cycle slider, Edit, and Submit'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
      _ => HelpMenu(
        title: 'Slider — Adjusting the value',
        restrictions: [
          'Candidates outside the bounds or off the $step grid are refused.',
        ],
        shortcuts: [
          HelpEntry('Left/Right / Up/Down', 'Move draft by $step'),
          const HelpEntry('Tab', 'Switch to Edit or Submit'),
          const HelpEntry('F1', 'Open help'),
          const HelpEntry('Escape', 'Dismiss help or cancel'),
          const HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
    };
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    var value = initialValue ?? '';
    var focus = SliderControlFocus.slider;
    _SliderEditorState? editor = linear
        ? _SliderEditorState(
            SliderEditorEndpoint.value,
            value,
            linear: true,
            helpText: _help(linear: true),
          )
        : null;
    String? validation;
    String? message;
    var messageWarning = false;
    var helpVisible = false;
    String? transientHelp;

    void emit() {
      surface.present(
        SliderProjection(
          label: DisplayText.from(label),
          minimum: minimum,
          maximum: maximum,
          step: step,
          precision: precision,
          units: units,
          value: value,
          focus: focus,
          editor: editor?.projection(),
          validation: validation == null ? null : DisplayText.from(validation!),
          message: message == null ? null : DisplayText.from(message!),
          messageIsWarning: messageWarning,
          help: helpVisible || transientHelp != null
              ? [
                  for (final line
                      in (helpVisible
                              ? _help(linear: linear, focus: focus)
                              : transientHelp!)
                          .split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
        ),
      );
      validation = null;
      message = null;
      messageWarning = false;
      transientHelp = null;
    }

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptRejectedInputEvent) {
        message = event.reason;
        messageWarning = true;
        emit();
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<String>();
      }

      final activeEditor = editor;
      if (activeEditor != null) {
        if (event is PromptTextEvent) {
          activeEditor.insert(event.text, event.paste);
          if (activeEditor.pasteRejection != null) {
            message = activeEditor.pasteRejection;
            messageWarning = true;
          }
          emit();
          continue;
        }
        if (event is! PromptKeyEvent) continue;
        final action = activeEditor.key(event.key);
        if (action == _EditorKeyResult.active) {
          emit();
          continue;
        }
        if (action == _EditorKeyResult.cancelEditing) {
          if (linear) return Cancelled<String>();
          editor = null;
          message = 'Edit dismissed.';
          emit();
          continue;
        }

        final submitted = activeEditor.text;
        final pasted = activeEditor.provenance.contains(true);
        if (linear && !pasted) {
          if (submitted == '/cancel') return Cancelled<String>();
          if (submitted == '/help') {
            activeEditor.clear();
            transientHelp = _help(linear: true);
            emit();
            continue;
          }
        }
        var answer = submitted;
        if (linear &&
            !pasted &&
            answer.startsWith(r'\') &&
            {'/cancel', '/help'}.contains(answer.substring(1))) {
          answer = answer.substring(1);
        }
        if (linear) {
          value = answer;
          if (value.isEmpty) {
            validation = 'Required: enter a non-empty value and submit again.';
            emit();
            continue;
          }
          final error = _validate(value);
          if (error != null) {
            validation = error;
            emit();
            continue;
          }
          return Accepted<String>(value);
        }

        value = answer;
        editor = null;
        final error = _validate(value);
        if (error != null) validation = error;
        emit();
        continue;
      }

      if (event is! PromptKeyEvent) continue;
      final key = event.key;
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
      if (helpVisible) {
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.tab) {
        focus = SliderControlFocus
            .values[(focus.index + 1) % SliderControlFocus.values.length];
        emit();
        continue;
      }
      if (focus == SliderControlFocus.slider &&
          (key == PromptSurfaceKey.arrowLeft ||
              key == PromptSurfaceKey.arrowRight ||
              key == PromptSurfaceKey.arrowUp ||
              key == PromptSurfaceKey.arrowDown)) {
        if (_validate(value) == null) {
          final candidate = _addDecimal(
            value,
            step,
            key == PromptSurfaceKey.arrowRight ||
                    key == PromptSurfaceKey.arrowUp
                ? 1
                : -1,
          );
          if (_validate(candidate) == null) value = candidate;
        } else {
          message = 'Edit a valid value before adjusting.';
          messageWarning = true;
        }
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.enter && focus == SliderControlFocus.edit) {
        editor = _SliderEditorState(
          SliderEditorEndpoint.value,
          value,
          linear: false,
          helpText: _help(linear: false, focus: SliderControlFocus.edit),
        );
        message = 'Edit value; Enter finishes editing.';
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.enter && focus == SliderControlFocus.submit) {
        final error = _validate(value);
        if (error == null) {
          return Accepted<String>(value);
        }
        validation = error;
        emit();
        continue;
      }

      // Boundary and paging keys are decoded input consumed by the workflow.
      // Outside text editing they have no slider meaning and intentionally do
      // not alter the value or clear validation.
      emit();
    }
  }
}

/// Immutable exact-decimal RangeSlider configuration and projection behavior.
final class ProjectionRangeSlider {
  ProjectionRangeSlider(
    this.label, {
    required this.minimum,
    required this.maximum,
    required this.step,
    this.minimumGap = '0',
    this.initialLower,
    this.initialUpper,
    this.precision,
    this.units,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty ||
        label.runes.any((c) => c < 32 || c == 127) ||
        (units != null && units!.runes.any((c) => c < 32 || c == 127))) {
      throw ArgumentError('Invalid label or units.');
    }
    _DecimalDomain.validateConfiguration(
      minimum: minimum,
      maximum: maximum,
      step: step,
      precision: precision,
    );
    final gap = _decimal(minimumGap);
    final configuredPrecision = precision;
    if (gap == null ||
        gap.$1.isNegative ||
        (configuredPrecision != null && gap.$2 > configuredPrecision)) {
      throw ArgumentError.value(minimumGap, 'minimumGap');
    }
    if ((initialLower == null) != (initialUpper == null) ||
        (initialLower != null &&
            _pairError(initialLower!, initialUpper!) != null)) {
      throw ArgumentError('Invalid initial range.');
    }
  }

  final String label;
  final String minimum;
  final String maximum;
  final String step;
  final String minimumGap;
  final String? initialLower;
  final String? initialUpper;
  final int? precision;
  final String? units;
  final List<String> supplementaryHelp;

  String get _unitsCue => units == null ? '' : ', units $units';
  String get _precisionCue => precision == null
      ? ''
      : ', maximum $precision decimal place${precision == 1 ? '' : 's'}';
  String get _formatCue =>
      'Accepted format: between $minimum and $maximum on the $step grid$_unitsCue$_precisionCue; entries are never rounded or clipped.';
  String get _gapCue => 'minimum gap $minimumGap';

  late final _domain = _DecimalDomain(
    minimum: minimum,
    maximum: maximum,
    step: step,
    precision: precision,
  );

  /// Internal ordered-pair validation shared with the session adapter's
  /// supplied-answer compatibility path.
  String? validatePair(String lower, String upper) => _pairError(lower, upper);

  String? _pairError(String lower, String upper) {
    final lowerError = _domain.validate(lower);
    if (lowerError != null) return 'Lower: $lowerError';
    final upperError = _domain.validate(upper);
    if (upperError != null) return 'Upper: $upperError';
    if (_compare(
          _decimal(_addDecimal(lower, minimumGap, 1))!,
          _decimal(upper)!,
        ) >
        0) {
      return 'Lower and Upper must remain ordered with minimum gap $minimumGap.';
    }
    return null;
  }

  String _help({required bool linear, RangeSliderControlFocus? focus}) {
    if (linear) {
      return HelpMenu(
        title: 'RangeSlider — Entering the endpoints',
        restrictions: [
          '$_gapCue.',
          'Lower is asked first, then Upper; both keep their endpoint roles and the pair is reviewed on an empty line before acceptance.',
        ],
        commands: standardLinearCommands,
        commandNote: shortCommandQuotingNote,
        format: [_formatCue],
      ).render();
    }
    final endpoint =
        focus == RangeSliderControlFocus.upper ||
            focus == RangeSliderControlFocus.editUpper
        ? 'Upper'
        : 'Lower';
    return switch (focus) {
      RangeSliderControlFocus.editLower ||
      RangeSliderControlFocus.editUpper => HelpMenu(
        title: 'RangeSlider — Editing $endpoint',
        restrictions: [
          'The pair is reviewed and validated against the bounds and $_gapCue before Submit.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Finish editing endpoint'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
      RangeSliderControlFocus.submit => HelpMenu(
        title: 'RangeSlider — Submit',
        restrictions: [
          'Accepts Lower and Upper together only when both are on the step grid, inside the bounds, and ordered with $_gapCue.',
          'Otherwise the error keeps the pair as a draft.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Accept reviewed pair'),
          HelpEntry('Tab', 'Cycle endpoints, edit actions, and Submit'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
      _ => HelpMenu(
        title: 'RangeSlider — Adjusting $endpoint',
        restrictions: [
          'Moves cannot cross the other endpoint or violate $_gapCue.',
          'The pair is reviewed as one answer at Submit.',
        ],
        shortcuts: const [
          HelpEntry('Left/Right / Up/Down', 'Move endpoint by step'),
          HelpEntry('Tab', 'Switch endpoints, edit actions, and Submit'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [_formatCue],
      ).render(),
    };
  }

  Future<PromptResult<(String, String)>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    var lower = initialLower ?? '';
    var upper = initialUpper ?? '';
    var focus = RangeSliderControlFocus.lower;
    var stage = SliderEditorEndpoint.lower;
    _SliderEditorState? editor = linear
        ? _SliderEditorState(
            stage,
            lower,
            linear: true,
            helpText: _help(linear: true),
          )
        : null;
    String? validation;
    String? message;
    var messageWarning = false;
    var helpVisible = false;
    String? transientHelp;

    void emit() {
      surface.present(
        RangeSliderProjection(
          label: DisplayText.from(label),
          minimum: minimum,
          maximum: maximum,
          step: step,
          minimumGap: minimumGap,
          precision: precision,
          units: units,
          lower: lower,
          upper: upper,
          focus: focus,
          editor: editor?.projection(),
          validation: validation == null ? null : DisplayText.from(validation!),
          message: message == null ? null : DisplayText.from(message!),
          messageIsWarning: messageWarning,
          help: helpVisible || transientHelp != null
              ? [
                  for (final line
                      in (helpVisible
                              ? _help(linear: linear, focus: focus)
                              : transientHelp!)
                          .split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
        ),
      );
      validation = null;
      message = null;
      messageWarning = false;
      transientHelp = null;
    }

    void resetLinearEditor(
      SliderEditorEndpoint endpoint,
      String initial, [
      String? notice,
    ]) {
      stage = endpoint;
      if (editor == null) {
        editor = _SliderEditorState(
          endpoint,
          initial,
          linear: true,
          helpText: _help(linear: true),
        );
      } else {
        editor!.reset(endpoint, initial);
      }
      if (notice != null) message = notice;
    }

    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) {
        return InputEnded<(String, String)>();
      }
      if (event is PromptRejectedInputEvent) {
        message = event.reason;
        messageWarning = true;
        emit();
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<(String, String)>();
      }

      final activeEditor = editor;
      if (activeEditor != null) {
        if (event is PromptTextEvent) {
          activeEditor.insert(event.text, event.paste);
          if (activeEditor.pasteRejection != null) {
            message = activeEditor.pasteRejection;
            messageWarning = true;
          }
          emit();
          continue;
        }
        if (event is! PromptKeyEvent) continue;
        final action = activeEditor.key(event.key);
        if (action == _EditorKeyResult.active) {
          emit();
          continue;
        }
        if (action == _EditorKeyResult.cancelEditing) {
          if (linear) return Cancelled<(String, String)>();
          editor = null;
          message = 'Edit dismissed.';
          emit();
          continue;
        }

        final submitted = activeEditor.text;
        final pasted = activeEditor.provenance.contains(true);
        if (linear && !pasted) {
          if (submitted == '/cancel') return Cancelled<(String, String)>();
          if (submitted == '/help') {
            activeEditor.clear();
            transientHelp = _help(linear: true);
            emit();
            continue;
          }
        }
        var answer = submitted;
        if (linear &&
            !pasted &&
            answer.startsWith(r'\') &&
            {'/cancel', '/help'}.contains(answer.substring(1))) {
          answer = answer.substring(1);
        }

        if (!linear) {
          if (focus == RangeSliderControlFocus.editLower) {
            lower = answer;
          } else {
            upper = answer;
          }
          editor = null;
          final error = _pairError(lower, upper);
          if (error != null) validation = error;
          emit();
          continue;
        }

        if (stage == SliderEditorEndpoint.lower) {
          lower = answer;
          final error = _domain.validate(lower);
          if (error != null) {
            validation = error;
            emit();
            continue;
          }
          resetLinearEditor(SliderEditorEndpoint.upper, upper);
          emit();
          continue;
        }
        if (stage == SliderEditorEndpoint.upper) {
          upper = answer;
          final upperError = _domain.validate(upper);
          if (upperError != null) {
            validation = upperError;
            emit();
            continue;
          }
          final pairError = _pairError(lower, upper);
          if (pairError != null) {
            validation = pairError;
            resetLinearEditor(SliderEditorEndpoint.lower, lower);
            emit();
            continue;
          }
          resetLinearEditor(
            SliderEditorEndpoint.review,
            '',
            'Review Lower $lower, Upper $upper. Submit: press Enter.',
          );
          emit();
          continue;
        }

        if (answer.isEmpty) {
          return Accepted<(String, String)>((lower, upper));
        }
        message = 'Enter an empty line to submit, or edit the pair.';
        resetLinearEditor(SliderEditorEndpoint.lower, lower);
        emit();
        continue;
      }

      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled<(String, String)>();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) {
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.tab) {
        focus = RangeSliderControlFocus
            .values[(focus.index + 1) % RangeSliderControlFocus.values.length];
        emit();
        continue;
      }
      if ((focus == RangeSliderControlFocus.lower ||
              focus == RangeSliderControlFocus.upper) &&
          (key == PromptSurfaceKey.arrowLeft ||
              key == PromptSurfaceKey.arrowRight ||
              key == PromptSurfaceKey.arrowUp ||
              key == PromptSurfaceKey.arrowDown)) {
        if (_pairError(lower, upper) == null) {
          final current = focus == RangeSliderControlFocus.lower
              ? lower
              : upper;
          final next = _addDecimal(
            current,
            step,
            key == PromptSurfaceKey.arrowRight ||
                    key == PromptSurfaceKey.arrowUp
                ? 1
                : -1,
          );
          final nextLower = focus == RangeSliderControlFocus.lower
              ? next
              : lower;
          final nextUpper = focus == RangeSliderControlFocus.upper
              ? next
              : upper;
          if (_pairError(nextLower, nextUpper) == null) {
            lower = nextLower;
            upper = nextUpper;
          }
        } else {
          message = 'Edit both endpoints to valid values before adjustment.';
          messageWarning = true;
        }
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.enter &&
          (focus == RangeSliderControlFocus.editLower ||
              focus == RangeSliderControlFocus.editUpper)) {
        final editLower = focus == RangeSliderControlFocus.editLower;
        editor = _SliderEditorState(
          editLower ? SliderEditorEndpoint.lower : SliderEditorEndpoint.upper,
          editLower ? lower : upper,
          linear: false,
          helpText: _help(linear: false, focus: focus),
        );
        message =
            '${editLower ? 'Edit Lower' : 'Edit Upper'}: Enter finishes editing.';
        emit();
        continue;
      }
      if (key == PromptSurfaceKey.enter &&
          focus == RangeSliderControlFocus.submit) {
        final error = _pairError(lower, upper);
        if (error == null) {
          return Accepted<(String, String)>((lower, upper));
        }
        validation = error;
        emit();
        continue;
      }

      // Boundary and paging keys are deliberately consumed without changing
      // endpoint focus or values; in editors the same decoded keys control the
      // text caret exactly as legacy editing did.
      emit();
    }
  }
}
