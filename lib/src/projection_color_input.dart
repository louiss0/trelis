/// Environment-agnostic ColorInput behavior for the projection migration.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, which terminal capabilities were detected, or how the frame is
/// measured, placed or coloured. It owns the color workflow: free-text CSS
/// entry, F2-cycled RGB/HSL field-cell entry, linear step-by-step cell
/// commands, validation, the live preview, help content, cancellation,
/// interruption, EOF and acceptance semantics.
library;

import 'dart:async';

import 'package:characters/characters.dart';

import 'color_field_cells.dart';
import 'formatted_values.dart';
import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable textual sRGB color entry configuration.
///
/// The editing contract is the validated single line the pre-migration
/// component delegated to the legacy text input, plus the live preview of
/// the current draft and F2-cycled RGB/HSL field-cell entry. The preview is
/// pure task logic — rows and the unavailable fact — while rendering owns
/// its measurement, colour and placement.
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

  static const _validationMessage =
      'Enter a valid sRGB color: hex like #ff0000, rgb()/hsl() like hsl(200 50% 50%), or a static name like red. RGB channels must be 0-255 or 0-100%; HSL saturation and lightness 0-100%; alpha 0-1 or 0-100%. Use at most 12 digits per number; expressions and other color spaces are not supported.';

  /// The dialect-labelled prompt label shared by behavior projections and
  /// the session adapter's opening frame.
  static String dialectLabel(String label) =>
      '$label (CSS sRGB color: hex, RGB, HSL, or static name).';

  String get _textLabel => dialectLabel(label);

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

  /// The live preview rows for the current entry state: the text draft in
  /// free-text mode, or the assembled cells in a cell mode. Incomplete or
  /// invalid cell drafts withdraw the preview exactly like an invalid text
  /// draft.
  static ({List<String> rows, bool unavailable}) previewFor(
    ColorInputMode mode,
    String textDraft,
    List<String>? cells,
  ) {
    if (mode == ColorInputMode.text) return previewRows(textDraft);
    final list = cells!;
    if (list.every((c) => c.trim().isEmpty)) return previewRows('');
    final cellMode = mode == ColorInputMode.rgb
        ? ColorCellMode.rgb
        : ColorCellMode.hsl;
    if (colorCellsError(cellMode, list) != null) {
      return (
        rows: const ['Preview unavailable: draft is not a valid color.'],
        unavailable: true,
      );
    }
    return previewRows(colorAssembleExpression(cellMode, list));
  }

  ColorCellMode _cellModeOf(ColorInputMode mode) =>
      mode == ColorInputMode.rgb ? ColorCellMode.rgb : ColorCellMode.hsl;

  List<ColorCellPresentation> _cellPresentation(ColorInputMode mode) => [
    for (final cell in colorFieldCells(_cellModeOf(mode)))
      ColorCellPresentation(
        name: cell.name,
        position: cell.position,
        total: cell.total,
        rangeCue: cell.rangeCue,
        optional: cell.optional,
      ),
  ];

  // -------------------------------------------------------------------
  // Help content.
  // -------------------------------------------------------------------

  static const _warnings = <String>[
    'The preview is an approximate rounded hex visualization, not the stored value.',
  ];

  static const _restrictions = <String>[
    'Expressions and other colour spaces are not supported.',
    'ASCII decimals use at most 12 digits.',
  ];

  static const _formatLines = <String>[
    'CSS Color 4 sRGB #RGB, #RGBA, #RRGGBB, #RRGGBBAA, rgb()/hsl() functions, and static names.',
    'Examples: #ff0000, rgb(255 0 0), rgb(255, 0, 0, 0.5), hsl(200 50% 50%), hsla(200deg, 50%, 50%, 0.5), red, transparent.',
    'Alpha is last (0-1 or 0-100%); hue accepts deg, grad, rad or turn (wraps modulo 360); RGB channels 0-255 or 0-100%; HSL S/L 0-100%.',
  ];

  String _modeName(ColorInputMode mode) => switch (mode) {
    ColorInputMode.text => 'text',
    ColorInputMode.rgb => 'RGB cells',
    ColorInputMode.hsl => 'HSL cells',
  };

  String helpText({
    required bool linear,
    required ColorInputMode mode,
    int focus = 0,
  }) {
    if (mode == ColorInputMode.text) {
      return HelpMenu(
        title: 'Help: ColorInput — Entering color (text mode)',
        warnings: _warnings,
        restrictions: _restrictions,
        shortcuts: linear
            ? const []
            : const [
                HelpEntry('Left/Right', 'Move caret'),
                HelpEntry('Home/End', 'Jump to line start / end'),
                HelpEntry('Backspace/Delete', 'Erase character'),
                HelpEntry('Enter', 'Submit color'),
                HelpEntry('F2', 'Switch to RGB cells'),
                HelpEntry('F1', 'Open help'),
                HelpEntry('Escape', 'Dismiss help or cancel'),
                HelpEntry('Ctrl+C', 'Interrupt'),
              ],
        commands: linear
            ? const [
                HelpEntry('/rgb', 'Enter the color as RGB cells'),
                HelpEntry('/hsl', 'Enter the color as HSL cells'),
                ...standardLinearCommands,
              ]
            : const [],
        commandNote: linear ? standardCommandQuotingNote : null,
        format: _formatLines,
        notes: supplementaryHelp,
      ).render();
    }
    final schema = colorFieldCells(_cellModeOf(mode));
    final focused = schema[focus];
    final cellMap = schema
        .map(
          (cell) =>
              '${cell.position}. ${cell.name} (${cell.rangeCue}'
              '${cell.optional ? ', optional; blank omits alpha' : ''})',
        )
        .join('; ');
    return HelpMenu(
      title:
          'Help: ColorInput — Entering color (${_modeName(mode)}, '
          '${focused.name} ${focused.position}/${focused.total})',
      warnings: _warnings,
      restrictions: [
        'Cell entry accepts strict numbers only: no units, percent signs or symbols.',
        ..._restrictions,
      ],
      shortcuts: linear
          ? const []
          : [
              const HelpEntry('Tab', 'Move to next cell'),
              const HelpEntry('Shift+Tab or Ctrl+B', 'Move to previous cell'),
              const HelpEntry('Up/Down', 'Step the focused cell value'),
              const HelpEntry('Left/Right', 'Move caret within the cell'),
              const HelpEntry('Home/End', 'Jump to cell start / end'),
              const HelpEntry('Backspace/Delete', 'Erase character'),
              const HelpEntry('Enter', 'Submit color'),
              HelpEntry(
                'F2',
                mode == ColorInputMode.rgb
                    ? 'Switch to HSL cells'
                    : 'Return to free text',
              ),
              const HelpEntry('F1', 'Open help'),
              const HelpEntry('Escape', 'Dismiss help or cancel'),
              const HelpEntry('Ctrl+C', 'Interrupt'),
            ],
      commands: linear
          ? const [
              HelpEntry('/text', 'Return to free-text entry'),
              ...standardLinearCommands,
            ]
          : const [],
      commandNote: linear ? standardCommandQuotingNote : null,
      format: [
        '${mode == ColorInputMode.rgb ? 'RGB' : 'HSL'} cells: $cellMap.',
        'Up/Down steps ${mode == ColorInputMode.rgb ? 'channels by 1 (0-255)' : 'hue by 1 wrapping 0-359 and saturation/lightness by 1 (0-100)'}; alpha steps by 0.1 (0-1).',
        'Pasting a full valid CSS color populates every cell; pasting a single number inserts into the focused cell.',
      ],
      notes: supplementaryHelp,
    ).render();
  }

  // -------------------------------------------------------------------
  // Entry point.
  // -------------------------------------------------------------------

  /// Runs editing and outcome conversion.
  Future<PromptResult<ColorValue?>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final events = _ColorEventQueue(surface)..start();
    try {
      return linear
          ? await _linearWorkflow(surface, events)
          : await _richWorkflow(surface, events);
    } finally {
      events.close();
    }
  }

  // -------------------------------------------------------------------
  // Rich workflow: free-text entry with F2-cycled field cells.
  // -------------------------------------------------------------------

  Future<PromptResult<ColorValue?>> _richWorkflow(
    PromptSurface surface,
    _ColorEventQueue events,
  ) async {
    var mode = ColorInputMode.text;
    // Free-text editing state.
    var chars = initialValue.characters.toList();
    var pos = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    // Cell editing state.
    var cells = List<String>.filled(4, '');
    var carets = List<int>.filled(4, 0);
    var focus = 0;
    var helpVisible = false;
    String? validation;
    String? notice;

    List<DisplayText> helpLines() => [
      for (final line in helpText(
        linear: false,
        mode: mode,
        focus: focus,
      ).split('\n'))
        DisplayText.from(line),
    ];

    void emit({bool entryEnd = false, ColorInputSubmission? submission}) {
      final preview = previewFor(
        mode,
        chars.join(),
        mode == ColorInputMode.text ? null : cells,
      );
      surface.present(
        ColorInputProjection(
          label: DisplayText.from(_textLabel),
          mode: mode,
          lineText: mode == ColorInputMode.text ? chars.join() : null,
          lineCaret: pos,
          lineLength: chars.length,
          lineContainsPaste: provenance.contains(true),
          cells: mode == ColorInputMode.text ? null : List.unmodifiable(cells),
          carets: mode == ColorInputMode.text
              ? null
              : List.unmodifiable(carets),
          focus: focus,
          cellSchema: mode == ColorInputMode.text
              ? null
              : _cellPresentation(mode),
          previewRows: [for (final row in preview.rows) DisplayText.from(row)],
          previewUnavailable: preview.unavailable,
          validation: validation == null ? null : DisplayText.from(validation!),
          notice: notice,
          helpActive: helpVisible,
          help: helpVisible ? helpLines() : null,
          submission: submission,
          entryEnd: entryEnd,
        ),
      );
      notice = null;
    }

    void caretToEnd(int index) =>
        carets[index] = cells[index].characters.length;

    /// Mutates the free-text draft for one insertion, mirroring the shared
    /// single-line editor's grapheme and paste-provenance bookkeeping.
    void insertText(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(pos, added);
      provenance.insertAll(pos, List<bool>.filled(added.length, paste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final flags = <bool>[];
      for (var index = 0; index < chars.length; index++) {
        flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = index + 1;
        offset = end;
      }
      validation = null;
    }

    void insertIntoCell(int index, String data) {
      final graphemes = cells[index].characters.toList();
      final before = graphemes.take(carets[index]).join();
      final after = graphemes.skip(carets[index]).join();
      cells[index] = before + data + after;
      carets[index] = (before + data).characters.length;
    }

    void seedCells(List<String> seed) {
      cells = List.of(seed);
      carets = [for (final cell in cells) cell.characters.length];
      focus = 0;
    }

    /// Cycles Text → RGB cells → HSL cells → Text, converting valid colors,
    /// opening empty cells on empty drafts and refusing invalid or
    /// incomplete drafts with an inline notice. Never silently discards
    /// input.
    void cycleMode() {
      switch (mode) {
        case ColorInputMode.text:
          final converted = colorCellsFromText(ColorCellMode.rgb, chars.join());
          if (converted == null) {
            notice = 'Cannot switch to RGB cells: the draft is not a valid color. Correct it first.';
          } else {
            mode = ColorInputMode.rgb;
            seedCells(converted);
            validation = null;
          }
        case ColorInputMode.rgb:
          final converted = colorCellsFromCells(
            ColorCellMode.hsl,
            ColorCellMode.rgb,
            cells,
          );
          if (converted == null) {
            notice = 'Cannot switch to HSL cells: the cell draft is invalid or incomplete. Correct it first.';
          } else {
            mode = ColorInputMode.hsl;
            seedCells(converted);
            validation = null;
          }
        case ColorInputMode.hsl:
          if (cells.every((c) => c.trim().isEmpty)) {
            mode = ColorInputMode.text;
            chars = ''.characters.toList();
            pos = 0;
            provenance = <bool>[];
            validation = null;
            return;
          }
          final error = colorCellsError(ColorCellMode.hsl, cells);
          if (error != null) {
            focus = error.index;
            caretToEnd(focus);
            notice =
                'Cannot return to free text: ${error.message} Correct it first.';
            return;
          }
          final assembled = colorAssembleExpression(ColorCellMode.hsl, cells);
          mode = ColorInputMode.text;
          chars = assembled.characters.toList();
          pos = chars.length;
          provenance = List<bool>.filled(chars.length, false, growable: true);
          validation = null;
      }
    }

    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted();
      }
      if (helpVisible) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          helpVisible = false;
          emit();
        }
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        return Cancelled();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        helpVisible = true;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.f2) {
        cycleMode();
        emit();
        continue;
      }
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        emit();
        continue;
      }

      if (mode == ColorInputMode.text) {
        if (event is PromptTextEvent) {
          insertText(event.text, event.paste);
          emit();
          continue;
        }
        if (event is! PromptKeyEvent) {
          emit();
          continue;
        }
        final key = event.key;
        if (key == PromptSurfaceKey.enter) {
          final text = chars.join();
          if (text.isEmpty && !required) {
            emit(
              entryEnd: true,
              submission: ColorInputSubmission(
                value: text,
                isLiteral: provenance.contains(true),
                containsPaste: provenance.contains(true),
              ),
            );
            return Accepted(null);
          }
          final value = text.isEmpty ? null : parseSRGBColor(text);
          if (value == null) {
            validation = text.isEmpty
                ? 'Required: enter a non-empty value and submit again.'
                : _validationMessage;
            emit();
            continue;
          }
          validation = null;
          emit(
            entryEnd: true,
            submission: ColorInputSubmission(
              value: text,
              isLiteral: provenance.contains(true),
              containsPaste: provenance.contains(true),
            ),
          );
          return Accepted(value);
        }
        if (key == PromptSurfaceKey.arrowLeft) {
          if (pos > 0) pos--;
        } else if (key == PromptSurfaceKey.arrowRight) {
          if (pos < chars.length) pos++;
        } else if (key == PromptSurfaceKey.home) {
          pos = 0;
        } else if (key == PromptSurfaceKey.end) {
          pos = chars.length;
        } else if (key == PromptSurfaceKey.backspace) {
          if (pos > 0) {
            pos--;
            chars.removeAt(pos);
            provenance.removeAt(pos);
          }
        } else if (key == PromptSurfaceKey.delete) {
          if (pos < chars.length) {
            chars.removeAt(pos);
            provenance.removeAt(pos);
          }
        } else {
          emit();
          continue;
        }
        validation = null;
        emit();
        continue;
      }

      // RGB/HSL field-cell editing.
      final cellMode = mode == ColorInputMode.rgb
          ? ColorCellMode.rgb
          : ColorCellMode.hsl;
      final index = focus;
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.tab) {
        focus = (focus + 1) % 4;
        caretToEnd(focus);
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.backtab) {
        focus = (focus + 3) % 4;
        caretToEnd(focus);
        emit();
        continue;
      }
      if (event is PromptGestureEvent &&
          event.key == 'B' &&
          event.modifiers.contains(PromptKeyModifier.control) &&
          event.modifiers.length == 1) {
        focus = (focus + 3) % 4;
        caretToEnd(focus);
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        if (cells.every((c) => c.trim().isEmpty) && !required) {
          emit(entryEnd: true);
          return Accepted(null);
        }
        final error = colorCellsError(cellMode, cells);
        if (error != null) {
          focus = error.index;
          caretToEnd(focus);
          validation = error.message;
          emit();
          continue;
        }
        final value = colorCellsValue(cellMode, cells);
        validation = null;
        emit(
          entryEnd: true,
          submission: ColorInputSubmission(
            value: colorAssembleExpression(cellMode, cells),
            isLiteral: false,
            containsPaste: false,
          ),
        );
        return Accepted(value);
      }
      if (event is PromptKeyEvent &&
          (event.key == PromptSurfaceKey.arrowUp ||
              event.key == PromptSurfaceKey.arrowDown)) {
        cells[index] = colorCellStep(
          cellMode,
          index,
          cells[index],
          event.key == PromptSurfaceKey.arrowUp ? 1 : -1,
        );
        caretToEnd(index);
        validation = null;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.arrowLeft) {
        if (carets[index] > 0) carets[index]--;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.arrowRight) {
        final length = cells[index].characters.length;
        if (carets[index] < length) carets[index]++;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.home) {
        carets[index] = 0;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.end) {
        carets[index] = cells[index].characters.length;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.backspace) {
        if (carets[index] > 0) {
          final graphemes = cells[index].characters.toList()
            ..removeAt(carets[index] - 1);
          cells[index] = graphemes.join();
          carets[index]--;
        }
        validation = null;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.delete) {
        final length = cells[index].characters.length;
        if (carets[index] < length) {
          final graphemes = cells[index].characters.toList()
            ..removeAt(carets[index]);
          cells[index] = graphemes.join();
        }
        validation = null;
        emit();
        continue;
      }
      if (event is PromptTextEvent && event.paste) {
        final paste = colorClassifyPaste(event.text);
        switch (paste.kind) {
          case ColorPasteKind.fullColor:
            final converted = colorCellsFromText(cellMode, paste.text);
            if (converted == null) {
              validation = 'Paste rejected: draft is not a valid color.';
              emit();
              continue;
            }
            seedCells(converted);
            validation = null;
            emit();
            continue;
          case ColorPasteKind.singleToken:
            insertIntoCell(index, paste.text);
            validation = null;
            emit();
            continue;
          case ColorPasteKind.reject:
            validation = 'Paste rejected: enter a full valid CSS color or a single number.';
            emit();
            continue;
        }
      }
      if (event is PromptTextEvent && !event.paste) {
        if (event.text == ' ') {
          notice =
              'Space does not insert into a color cell; press Tab to move '
              'to the next cell.';
          emit();
          continue;
        }
        insertIntoCell(index, event.text);
        validation = null;
        emit();
        continue;
      }
      // Every other key is a no-op inside a cell, but still repaints.
      emit();
    }
  }

  // -------------------------------------------------------------------
  // Linear and screen-reader workflow: /rgb, /hsl and /text commands.
  // -------------------------------------------------------------------

  Future<PromptResult<ColorValue?>> _linearWorkflow(
    PromptSurface surface,
    _ColorEventQueue events,
  ) async {
    var draft = initialValue;
    while (true) {
      final entry = await _lineEditor(
        surface,
        events,
        draft,
        mode: ColorInputMode.text,
        commands: const {'/rgb', '/hsl'},
        showPreview: true,
      );
      if (entry.action == 'cancel' || entry.action == 'escape') {
        return Cancelled();
      }
      if (entry.action == 'interrupt') return Interrupted();
      if (entry.action == 'eof') return InputEnded();
      if (entry.action == 'command') {
        final cellMode = entry.value == '/rgb'
            ? ColorCellMode.rgb
            : ColorCellMode.hsl;
        final stepped = await _linearStepEntry(surface, events, cellMode);
        if (stepped.outcome != null) return stepped.outcome!;
        // Escape or /text during step entry returns to free text keeping
        // the pre-command draft.
        continue;
      }
      draft = entry.value;
      // Ordinary submit.
      if (draft.isEmpty) {
        if (!required) return Accepted(null);
        surface.present(
          ColorInputProjection(
            label: DisplayText.from(_textLabel),
            mode: ColorInputMode.text,
            notice: 'Required: enter a color and submit again.',
          ),
        );
        continue;
      }
      final value = parseSRGBColor(draft);
      if (value == null) {
        surface.present(
          ColorInputProjection(
            label: DisplayText.from(_textLabel),
            mode: ColorInputMode.text,
            notice:
                'Invalid color. Correct the retained draft. $_validationMessage',
          ),
        );
        continue;
      }
      return Accepted(value);
    }
  }

  /// Step-by-step linear cell entry for `/rgb` and `/hsl`: each cell prompts
  /// in schema order, validates on Enter, retains invalid drafts for
  /// correction and submits after the optional alpha cell. Escape or `/text`
  /// returns to free-text entry keeping the pre-command draft.
  Future<({PromptResult<ColorValue?>? outcome})> _linearStepEntry(
    PromptSurface surface,
    _ColorEventQueue events,
    ColorCellMode cellMode,
  ) async {
    final mode = cellMode == ColorCellMode.rgb
        ? ColorInputMode.rgb
        : ColorInputMode.hsl;
    final schema = colorFieldCells(cellMode);
    final cells = List<String>.filled(4, '');
    surface.present(
      ColorInputProjection(
        label: DisplayText.from(_textLabel),
        mode: mode,
        notice:
            '${cellMode == ColorCellMode.rgb ? 'RGB' : 'HSL'} cell entry: answer each cell in order. /text returns to free-text entry; /cancel cancels.',
      ),
    );
    for (var index = 0; index < 4; index++) {
      final cell = schema[index];
      while (true) {
        final entry = await _lineEditor(
          surface,
          events,
          cells[index],
          mode: mode,
          focus: index,
          commands: const {'/text'},
          cellLabel:
              '${cell.name} (${cell.rangeCue}${cell.optional ? ', optional' : ''})',
        );
        if (entry.action == 'cancel') {
          return (outcome: Cancelled<ColorValue?>());
        }
        if (entry.action == 'interrupt') {
          return (outcome: Interrupted<ColorValue?>());
        }
        if (entry.action == 'eof') {
          return (outcome: InputEnded<ColorValue?>());
        }
        if (entry.action == 'escape' || entry.action == 'command') {
          // Escape or /text: back to free-text entry.
          return (outcome: null);
        }
        final value = entry.value;
        cells[index] = value;
        if (value.isEmpty && !cell.optional) {
          surface.present(
            ColorInputProjection(
              label: DisplayText.from(_textLabel),
              mode: mode,
              notice: "'${cell.name}' is required.",
            ),
          );
          continue;
        }
        final error = colorFieldCellError(cellMode, index, value);
        if (error != null) {
          surface.present(
            ColorInputProjection(
              label: DisplayText.from(_textLabel),
              mode: mode,
              notice: error,
            ),
          );
          continue;
        }
        break;
      }
    }
    final value = colorCellsValue(cellMode, cells);
    return (outcome: Accepted<ColorValue?>(value));
  }

  /// One linear line-editing round: echo editing, command recognition with
  /// backslash quoting, `/help` transcript output and validation surfacing.
  /// Returns `submit` with the entered text, `command` with a recognized
  /// extra command, or one of `cancel` / `interrupt` / `eof` / `escape`.
  Future<({String action, String value})> _lineEditor(
    PromptSurface surface,
    _ColorEventQueue events,
    String initial, {
    required ColorInputMode mode,
    required Set<String> commands,
    int focus = 0,
    String? cellLabel,
    bool showPreview = false,
  }) async {
    final effectiveLabel = cellLabel == null
        ? _textLabel
        : '$_textLabel ${mode == ColorInputMode.rgb ? 'RGB' : 'HSL'} cell ${focus + 1}/4: $cellLabel.';
    var chars = initial.characters.toList();
    var pos = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    final allCommands = {'/help', '/cancel', ...commands};

    void emit({String? helpTranscript}) {
      final preview = showPreview ? previewRows(chars.join()) : null;
      surface.present(
        ColorInputProjection(
          label: DisplayText.from(effectiveLabel),
          mode: mode,
          lineText: chars.join(),
          lineCaret: pos,
          lineLength: chars.length,
          lineContainsPaste: provenance.contains(true),
          helpTranscript: helpTranscript,
          focus: focus,
          previewRows: preview == null
              ? null
              : [for (final row in preview.rows) DisplayText.from(row)],
          previewUnavailable: preview?.unavailable ?? false,
        ),
      );
    }

    void insert(String text, bool paste) {
      final added = text.characters.toList();
      chars.insertAll(pos, added);
      provenance.insertAll(pos, List<bool>.filled(added.length, paste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final flags = <bool>[];
      for (var i = 0; i < chars.length; i++) {
        flags.addAll(List<bool>.filled(chars[i].length, provenance[i]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      for (var i = 0; i < chars.length; i++) {
        final end = offset + chars[i].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = i + 1;
        offset = end;
      }
    }

    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return (action: 'eof', value: '');
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return (action: 'interrupt', value: '');
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        return (action: 'escape', value: '');
      }
      if (event is PromptRejectedInputEvent) {
        surface.present(
          ColorInputProjection(
            label: DisplayText.from(effectiveLabel),
            mode: mode,
            notice: event.reason,
          ),
        );
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        continue;
      }
      if (event is PromptTextEvent) {
        if (event.paste && event.text.runes.any((r) => r < 32 || r == 127)) {
          surface.present(
            ColorInputProjection(
              label: DisplayText.from(effectiveLabel),
              mode: mode,
              notice: 'Paste rejected: single-line printable text only.',
            ),
          );
          continue;
        }
        insert(event.text, event.paste);
        emit();
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.help) {
        // Linear F1 prints the same structured help as /help without
        // discarding the in-progress draft the way command entry does.
        emit(
          helpTranscript: helpText(linear: true, mode: mode, focus: focus),
        );
        continue;
      }
      if (key == PromptSurfaceKey.enter) {
        var text = chars.join();
        var literal = provenance.contains(true);
        if (!provenance.contains(true)) {
          if (text == '/help') {
            final body = helpText(linear: true, mode: mode, focus: focus);
            chars = ''.characters.toList();
            provenance = <bool>[];
            pos = 0;
            emit(helpTranscript: body);
            continue;
          }
          if (text == '/cancel') return (action: 'cancel', value: '');
          if (commands.contains(text)) {
            return (action: 'command', value: text);
          }
          if (text.startsWith(r'\')) {
            final unquoted = text.substring(1);
            if (allCommands.contains(unquoted) || unquoted.startsWith(r'\')) {
              text = unquoted;
              literal = true;
            }
          }
        }
        surface.present(
          ColorInputProjection(
            label: DisplayText.from(effectiveLabel),
            mode: mode,
            lineText: chars.join(),
            lineCaret: pos,
            lineLength: chars.length,
            lineContainsPaste: provenance.contains(true),
            submission: ColorInputSubmission(
              value: text,
              isLiteral: literal,
              containsPaste: provenance.contains(true),
            ),
          ),
        );
        return (action: 'submit', value: text);
      }
      if (key == PromptSurfaceKey.arrowLeft) {
        if (pos > 0) pos--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (pos < chars.length) pos++;
      } else if (key == PromptSurfaceKey.home) {
        pos = 0;
      } else if (key == PromptSurfaceKey.end) {
        pos = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (pos > 0) {
          pos--;
          chars.removeAt(pos);
          provenance.removeAt(pos);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (pos < chars.length) {
          chars.removeAt(pos);
          provenance.removeAt(pos);
        }
      } else {
        continue;
      }
      emit();
    }
  }
}

/// The single-consumer event pump backing one behavior invocation.
///
/// Exactly one loop reads [PromptSurface.nextEvent] for the prompt's
/// lifetime, so nested editing rounds never race each other.
final class _ColorEventQueue {
  _ColorEventQueue(this._surface);

  final PromptSurface _surface;
  final List<Object> _queue = [];
  Completer<void>? _available;
  bool _closed = false;
  bool _ended = false;

  void start() {
    unawaited(() async {
      while (!_closed && !_ended) {
        final event = await _surface.nextEvent();
        _push(event);
        if (event is PromptInputEndedEvent ||
            event is PromptInputFailureEvent) {
          _ended = true;
        }
      }
    }());
  }

  void _push(Object event) {
    _queue.add(event);
    final available = _available;
    _available = null;
    available?.complete();
  }

  Future<Object?> next() async {
    while (_queue.isEmpty) {
      _available = Completer<void>();
      await _available!.future;
    }
    final event = _queue.removeAt(0);
    return event is PromptInputOwnershipEvent ? event.event : event;
  }

  void close() => _closed = true;
}
