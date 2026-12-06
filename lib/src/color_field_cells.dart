/// Internal field-cell model for RGB and HSL color entry.
///
/// This library is intentionally absent from `package:trelis/trelis.dart`.
/// It is the shared seam used by `ColorInput`'s cell editor and by tests
/// that exercise the per-mode field-cell schema, strict numeric per-cell
/// validation, Up/Down stepping, CSS Color 4 assembly, cross-mode conversion
/// and smart paste classification directly.
library;

import 'formatted_values.dart';

/// The two cell-entry modes of the color input component.
enum ColorCellMode { rgb, hsl }

/// One ordered color field cell in a mode's entry schema.
final class ColorFieldCell {
  const ColorFieldCell({
    required this.name,
    required this.index,
    required this.position,
    required this.total,
    required this.rangeCue,
    required this.optional,
  });

  /// 0-based position in the cell list.
  final int index;

  /// Channel name ('red', 'green', 'blue', 'hue', 'saturation', 'lightness',
  /// 'alpha').
  final String name;

  /// 1-based position shown by the active-format cue (`i/N`).
  final int position;

  /// Total number of cells in the mode's schema.
  final int total;

  /// Concise range cue shown for the cell.
  final String rangeCue;

  /// Whether the cell may stay empty (only the `alpha` cell).
  final bool optional;
}

List<ColorFieldCell> _schema(ColorCellMode mode, List<String> names) {
  const cues = {
    'red': '0-255',
    'green': '0-255',
    'blue': '0-255',
    'hue': '0-360',
    'saturation': '0-100',
    'lightness': '0-100',
    'alpha': '0-1',
  };
  return [
    for (var i = 0; i < names.length; i++)
      ColorFieldCell(
        name: names[i],
        index: i,
        position: i + 1,
        total: names.length,
        rangeCue: cues[names[i]]!,
        optional: names[i] == 'alpha',
      ),
  ];
}

final _rgbCells = _schema(ColorCellMode.rgb, ['red', 'green', 'blue', 'alpha']);
final _hslCells = _schema(ColorCellMode.hsl, [
  'hue',
  'saturation',
  'lightness',
  'alpha',
]);

/// The ordered field-cell schema for [mode].
List<ColorFieldCell> colorFieldCells(ColorCellMode mode) => switch (mode) {
  ColorCellMode.rgb => _rgbCells,
  ColorCellMode.hsl => _hslCells,
};

double _maxFor(ColorCellMode mode, int index) {
  if (index == 3) return 1;
  if (mode == ColorCellMode.rgb) return 255;
  return index == 0 ? 360 : 100;
}

/// Formats [value] with at most four decimal places, stripping trailing
/// zeros, so stepping and conversion never surface floating-point artifacts.
String colorFormatChannel(double value) {
  var s = value.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s == '-0' ? '0' : s;
}

double? _strictNumber(String text) {
  if (!RegExp(r'^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$').hasMatch(text) ||
      text.replaceAll(RegExp(r'[^0-9]'), '').length > 12) {
    return null;
  }
  final n = double.tryParse(text);
  return n != null && n.isFinite ? n : null;
}

/// Field-specific validation error for one cell draft, or null when the
/// draft is acceptable. An empty draft reports no error here; mandatory
/// emptiness is reported by [colorCellsError] instead.
String? colorFieldCellError(ColorCellMode mode, int cellIndex, String draft) {
  if (draft.isEmpty) return null;
  final cells = colorFieldCells(mode);
  if (cellIndex < 0 || cellIndex >= cells.length) {
    throw ArgumentError.value(cellIndex, 'cellIndex');
  }
  final cell = cells[cellIndex];
  final n = _strictNumber(draft);
  if (n == null) {
    return "'${cell.name}' is invalid; expected a number in ${cell.rangeCue}.";
  }
  if (n < 0 || n > _maxFor(mode, cellIndex)) {
    return "'${cell.name}' is out of range; expected ${cell.rangeCue}.";
  }
  return null;
}

/// Ordered whole-draft validation over the cell list: first empty mandatory
/// cell, then first invalid populated cell. Returns the offending cell index
/// and a field-specific message, or null when the draft is acceptable.
({int index, String message})? colorCellsError(
  ColorCellMode mode,
  List<String> cells,
) {
  final schema = colorFieldCells(mode);
  if (cells.length != schema.length) {
    return (
      index: 0,
      message: 'expected ${schema.length} field cells for ${mode.name} entry.',
    );
  }
  for (var i = 0; i < cells.length; i++) {
    if (cells[i].isEmpty && !schema[i].optional) {
      return (index: i, message: "'${schema[i].name}' is required.");
    }
  }
  for (var i = 0; i < cells.length; i++) {
    final error = colorFieldCellError(mode, i, cells[i]);
    if (error != null) return (index: i, message: error);
  }
  return null;
}

/// Steps the numeric value of one cell draft by one step in [direction]
/// (`1` for Up, `-1` for Down). R/G/B step by 1 clamped to 0-255, hue steps
/// by 1 wrapping modulo 360, S/L step by 1 clamped to 0-100 and alpha steps
/// by 0.1 clamped to 0-1. An empty or unparsable draft steps from the bottom
/// of the range (Up) or the top (Down).
String colorCellStep(
  ColorCellMode mode,
  int cellIndex,
  String draft,
  int direction,
) {
  final alpha = cellIndex == 3;
  final hue = mode == ColorCellMode.hsl && cellIndex == 0;
  final max = hue
      ? 359.0
      : alpha
      ? 1.0
      : mode == ColorCellMode.rgb
      ? 255.0
      : 100.0;
  final step = alpha ? 0.1 : 1.0;
  final current = _strictNumber(draft);
  if (current == null) {
    return colorFormatChannel(direction > 0 ? 0.0 : max);
  }
  if (hue) {
    final v = (current + direction * step) % 360;
    return colorFormatChannel(v);
  }
  var v = current + direction * step;
  if (v > max) v = max;
  if (v < 0) v = 0;
  return colorFormatChannel(v);
}

/// Assembles cell drafts into a modern CSS Color 4 string: `rgb(R G B)` or
/// `rgb(R G B / A)` in rgb mode, `hsl(H S% L%)` or `hsl(H S% L% / A)` in hsl
/// mode. A blank alpha cell is omitted. Throws [ArgumentError] on a wrong
/// cell count. Callers validate with [colorCellsError] first; assembly is
/// verbatim.
String colorAssembleExpression(ColorCellMode mode, List<String> cells) {
  final schema = colorFieldCells(mode);
  if (cells.length != schema.length) {
    throw ArgumentError.value(
      cells.length,
      'cells.length',
      'expected ${schema.length} field cells for ${mode.name} entry',
    );
  }
  final alpha = cells[3].isEmpty ? '' : ' / ${cells[3]}';
  if (mode == ColorCellMode.rgb) {
    return 'rgb(${cells[0]} ${cells[1]} ${cells[2]}$alpha)';
  }
  return 'hsl(${cells[0]} ${cells[1]}% ${cells[2]}%$alpha)';
}

/// Parses assembled cells into their matching [ColorValue] subtype. Returns
/// null when every cell is blank (empty entry, meaningful when the component
/// is not required) or when the draft is invalid; callers validate first.
ColorValue? colorCellsValue(ColorCellMode mode, List<String> cells) {
  if (cells.every((c) => c.trim().isEmpty)) return null;
  if (colorCellsError(mode, cells) != null) return null;
  return parseSRGBColor(colorAssembleExpression(mode, cells));
}

/// Snaps a converted channel within 0.001 of an integer to that integer, so
/// cross-mode round-trips never surface floating-point noise (127.9998 for
/// 128) while genuine fractional channels like 127.5 are preserved.
double _snapChannel(double value) {
  final rounded = value.roundToDouble();
  return (value - rounded).abs() < 0.001 ? rounded : value;
}

List<String> _cellsFromColor(ColorCellMode mode, ColorValue color) {
  final alpha = color.alpha >= 1 ? '' : colorFormatChannel(color.alpha);
  if (mode == ColorCellMode.rgb) {
    return [
      colorFormatChannel(_snapChannel(color.red * 255)),
      colorFormatChannel(_snapChannel(color.green * 255)),
      colorFormatChannel(_snapChannel(color.blue * 255)),
      alpha,
    ];
  }
  double h, s, l;
  if (color is HslColorValue) {
    h = color.hue;
    s = color.saturation;
    l = color.lightness;
  } else {
    final r = color.red, g = color.green, b = color.blue;
    final maxC = [r, g, b].reduce((x, y) => x > y ? x : y);
    final minC = [r, g, b].reduce((x, y) => x < y ? x : y);
    final lightness = (maxC + minC) / 2;
    if (maxC == minC) {
      h = 0;
      s = 0;
    } else {
      final d = maxC - minC;
      s = lightness > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC);
      final hueSegment = maxC == r
          ? (g - b) / d + (g < b ? 6 : 0)
          : maxC == g
          ? (b - r) / d + 2
          : (r - g) / d + 4;
      h = hueSegment * 60;
    }
    l = lightness * 100;
    s *= 100;
  }
  h = h % 360;
  var hs = colorFormatChannel(h);
  if (hs == '360') hs = '0';
  return [hs, colorFormatChannel(s), colorFormatChannel(l), alpha];
}

/// Converts a free-text CSS color [draft] into cell drafts for [mode].
///
/// Returns the populated cells for a valid color, four empty cells for an
/// empty or whitespace-only draft, or null when the draft is invalid or
/// incomplete — callers surface a refusal notice and never discard input.
List<String>? colorCellsFromText(ColorCellMode mode, String draft) {
  final trimmed = draft.trim();
  if (trimmed.isEmpty) return List.filled(4, '');
  final color = parseSRGBColor(trimmed);
  if (color == null) return null;
  return _cellsFromColor(mode, color);
}

/// Converts cell drafts from [sourceMode] into cell drafts for [targetMode]
/// by assembling and reparsing the color. Empty cells map to empty cells;
/// invalid or incomplete source drafts return null.
List<String>? colorCellsFromCells(
  ColorCellMode targetMode,
  ColorCellMode sourceMode,
  List<String> cells,
) {
  if (cells.every((c) => c.trim().isEmpty)) return List.filled(4, '');
  final value = colorCellsValue(sourceMode, cells);
  if (value == null) return null;
  return _cellsFromColor(targetMode, value);
}

/// How a pasted text fragment applies to the color cell editor.
enum ColorPasteKind {
  /// The paste is a full valid CSS color and populates all four cells.
  fullColor,

  /// The paste is a single numeric token inserted into the focused cell.
  singleToken,

  /// The paste is neither; it is rejected atomically without mutation.
  reject,
}

/// Classifies [text] for smart paste into the color cell editor: full valid
/// CSS color strings populate all cells, single numeric tokens insert into
/// the focused cell, and anything else is rejected atomically.
({ColorPasteKind kind, String text}) colorClassifyPaste(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return (kind: ColorPasteKind.reject, text: trimmed);
  if (parseSRGBColor(trimmed) != null) {
    return (kind: ColorPasteKind.fullColor, text: trimmed);
  }
  if (!RegExp(r'\s').hasMatch(trimmed) && _strictNumber(trimmed) != null) {
    return (kind: ColorPasteKind.singleToken, text: trimmed);
  }
  return (kind: ColorPasteKind.reject, text: trimmed);
}
