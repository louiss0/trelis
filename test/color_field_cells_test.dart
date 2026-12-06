import 'package:test/test.dart';
import 'package:trelis/src/color_field_cells.dart';
import 'package:trelis/src/formatted_values.dart';

void main() {
  group('colorFieldCells schemas', () {
    test('rgb schema exposes ordered R G B A descriptors', () {
      final cells = colorFieldCells(ColorCellMode.rgb);
      expect(cells.length, 4);
      expect(cells.map((c) => c.name), ['red', 'green', 'blue', 'alpha']);
      expect(cells.map((c) => c.position), [1, 2, 3, 4]);
      expect(cells.every((c) => c.total == 4), isTrue);
      expect(cells[0].rangeCue, '0-255');
      expect(cells[3].rangeCue, '0-1');
      expect(cells[0].optional, isFalse);
      expect(cells[3].optional, isTrue);
    });

    test('hsl schema exposes ordered H S L A descriptors', () {
      final cells = colorFieldCells(ColorCellMode.hsl);
      expect(cells.map((c) => c.name), [
        'hue',
        'saturation',
        'lightness',
        'alpha',
      ]);
      expect(cells[0].rangeCue, '0-360');
      expect(cells[1].rangeCue, '0-100');
      expect(cells[2].rangeCue, '0-100');
      expect(cells[3].optional, isTrue);
    });
  });

  group('colorFieldCellError strict numeric validation', () {
    test('accepts valid in-range values', () {
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '255'), isNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '0'), isNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '127.5'), isNull);
      expect(colorFieldCellError(ColorCellMode.hsl, 0, '359.5'), isNull);
      expect(colorFieldCellError(ColorCellMode.hsl, 1, '100'), isNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 3, '0.5'), isNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 3, '1'), isNull);
    });

    test('rejects out-of-range values with cell-specific messages', () {
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '256'), contains('red'));
      expect(
        colorFieldCellError(ColorCellMode.rgb, 0, '256'),
        contains('0-255'),
      );
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '-1'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.hsl, 0, '361'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.hsl, 1, '101'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 3, '1.1'), isNotNull);
    });

    test('rejects units, symbols and non-numeric tokens', () {
      expect(colorFieldCellError(ColorCellMode.hsl, 1, '50%'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.hsl, 0, '180deg'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 0, 'abc'), isNotNull);
      expect(colorFieldCellError(ColorCellMode.rgb, 0, '1 2'), isNotNull);
    });

    test('rejects numbers with more than 12 digits', () {
      expect(
        colorFieldCellError(ColorCellMode.rgb, 0, '1234567890123'),
        isNotNull,
      );
      expect(
        colorFieldCellError(ColorCellMode.rgb, 0, '123456789012'),
        isNotNull,
      );
    });

    test('empty draft reports no per-cell error', () {
      expect(colorFieldCellError(ColorCellMode.rgb, 0, ''), isNull);
    });
  });

  group('colorCellsError ordered whole-draft validation', () {
    test('reports first empty required cell', () {
      final error = colorCellsError(ColorCellMode.rgb, ['', '', '', '']);
      expect(error!.index, 0);
      expect(error.message, contains('required'));
      final partial = colorCellsError(ColorCellMode.rgb, ['255', '', '0', '']);
      expect(partial!.index, 1);
    });

    test('blank alpha is accepted', () {
      expect(
        colorCellsError(ColorCellMode.rgb, ['255', '128', '0', '']),
        isNull,
      );
    });

    test('reports first invalid cell after emptiness', () {
      final error = colorCellsError(ColorCellMode.hsl, ['30', '101', '50', '']);
      expect(error!.index, 1);
      expect(error.message, contains('saturation'));
    });

    test('rejects wrong cell counts', () {
      expect(colorCellsError(ColorCellMode.rgb, ['1', '2', '3']), isNotNull);
    });
  });

  group('colorCellStep stepping', () {
    test('rgb channels step by 1 clamped to 0-255', () {
      expect(colorCellStep(ColorCellMode.rgb, 0, '128', 1), '129');
      expect(colorCellStep(ColorCellMode.rgb, 0, '128', -1), '127');
      expect(colorCellStep(ColorCellMode.rgb, 0, '255', 1), '255');
      expect(colorCellStep(ColorCellMode.rgb, 0, '0', -1), '0');
    });

    test('hue wraps modulo 360', () {
      expect(colorCellStep(ColorCellMode.hsl, 0, '359', 1), '0');
      expect(colorCellStep(ColorCellMode.hsl, 0, '0', -1), '359');
      expect(colorCellStep(ColorCellMode.hsl, 0, '200', 1), '201');
    });

    test('saturation and lightness clamp to 0-100', () {
      expect(colorCellStep(ColorCellMode.hsl, 1, '100', 1), '100');
      expect(colorCellStep(ColorCellMode.hsl, 2, '0', -1), '0');
      expect(colorCellStep(ColorCellMode.hsl, 1, '50', 1), '51');
    });

    test('alpha steps by 0.1 clamped to 0-1 without fp artifacts', () {
      expect(colorCellStep(ColorCellMode.rgb, 3, '0.5', 1), '0.6');
      expect(colorCellStep(ColorCellMode.rgb, 3, '0.3', -1), '0.2');
      expect(colorCellStep(ColorCellMode.rgb, 3, '1', 1), '1');
      expect(colorCellStep(ColorCellMode.rgb, 3, '0', -1), '0');
      expect(colorCellStep(ColorCellMode.rgb, 3, '0.7', 1), '0.8');
    });

    test('empty cell steps from the bottom or top of range', () {
      expect(colorCellStep(ColorCellMode.rgb, 0, '', 1), '0');
      expect(colorCellStep(ColorCellMode.rgb, 0, '', -1), '255');
      expect(colorCellStep(ColorCellMode.hsl, 0, '', -1), '359');
    });
  });

  group('colorAssembleExpression and colorCellsValue', () {
    test('assembles opaque rgb without alpha', () {
      expect(
        colorAssembleExpression(ColorCellMode.rgb, ['255', '128', '0', '']),
        'rgb(255 128 0)',
      );
    });

    test('assembles rgb with alpha slash segment', () {
      expect(
        colorAssembleExpression(ColorCellMode.rgb, ['255', '128', '0', '0.5']),
        'rgb(255 128 0 / 0.5)',
      );
    });

    test('assembles hsl with percent signs', () {
      expect(
        colorAssembleExpression(ColorCellMode.hsl, ['30', '100', '50', '']),
        'hsl(30 100% 50%)',
      );
      expect(
        colorAssembleExpression(ColorCellMode.hsl, ['30', '100', '50', '0.25']),
        'hsl(30 100% 50% / 0.25)',
      );
    });

    test('cells parse into matching ColorValue subtype', () {
      final rgb = colorCellsValue(ColorCellMode.rgb, ['255', '128', '0', '']);
      expect(rgb, isA<RgbColorValue>());
      expect((rgb! as RgbColorValue).r, closeTo(255, 1e-9));
      expect(rgb.source, 'rgb(255 128 0)');

      final hsl = colorCellsValue(ColorCellMode.hsl, [
        '30',
        '100',
        '50',
        '0.5',
      ]);
      expect(hsl, isA<HslColorValue>());
      expect((hsl! as HslColorValue).saturation, closeTo(100, 1e-9));
      expect(hsl.source, 'hsl(30 100% 50% / 0.5)');
    });

    test('all-blank cells produce null', () {
      expect(colorCellsValue(ColorCellMode.rgb, ['', '', '', '']), isNull);
    });
  });

  group('colorCellsFromText conversion', () {
    test('valid hex converts to rgb cells', () {
      final cells = colorCellsFromText(ColorCellMode.rgb, '#ff8000');
      expect(cells, isNotNull);
      expect(cells![0], '255');
      expect(cells[1], '128');
      expect(cells[2], '0');
      expect(cells[3], '');
    });

    test('valid rgb text with alpha keeps alpha in alpha cell', () {
      final cells = colorCellsFromText(ColorCellMode.rgb, 'rgb(1 2 3 / 0.5)')!;
      expect(cells, ['1', '2', '3', '0.5']);
    });

    test('named color converts to hsl cells', () {
      final cells = colorCellsFromText(ColorCellMode.hsl, 'red')!;
      expect(cells[0], '0');
      expect(cells[1], '100');
      expect(cells[2], '50');
      expect(cells[3], '');
    });

    test('hsl text converts to hsl cells with exact channels', () {
      final cells = colorCellsFromText(
        ColorCellMode.hsl,
        'hsl(200 50% 40% / 0.25)',
      )!;
      expect(cells, ['200', '50', '40', '0.25']);
    });

    test('rgb text converts to hsl cells mathematically', () {
      final cells = colorCellsFromText(ColorCellMode.hsl, 'rgb(255 128 0)')!;
      expect(cells[0], '30.1176');
      expect(cells[1], '100');
      expect(cells[2], '50');
    });

    test('empty text maps to empty cells', () {
      expect(colorCellsFromText(ColorCellMode.rgb, ''), ['', '', '', '']);
      expect(colorCellsFromText(ColorCellMode.hsl, '  '), ['', '', '', '']);
    });

    test('invalid or incomplete draft returns null refusal', () {
      expect(colorCellsFromText(ColorCellMode.rgb, 'rgb(1 2'), isNull);
      expect(colorCellsFromText(ColorCellMode.rgb, '#ff'), isNull);
      expect(colorCellsFromText(ColorCellMode.hsl, 'notacolor'), isNull);
    });

    test('conversion round-trips across modes', () {
      final rgbCells = colorCellsFromText(ColorCellMode.rgb, '#ff8000')!;
      final text = colorAssembleExpression(ColorCellMode.rgb, rgbCells);
      final hslCells = colorCellsFromText(ColorCellMode.hsl, text)!;
      final text2 = colorAssembleExpression(ColorCellMode.hsl, hslCells);
      final rgbAgain = colorCellsFromText(ColorCellMode.rgb, text2)!;
      expect(rgbAgain[0], '255');
      expect(rgbAgain[1], '128');
      expect(rgbAgain[2], '0');
    });
  });

  group('colorCellsFromCells cross-mode conversion', () {
    test('rgb cells convert to hsl cells', () {
      final cells = colorCellsFromCells(ColorCellMode.hsl, ColorCellMode.rgb, [
        '255',
        '128',
        '0',
        '',
      ]);
      expect(cells, isNotNull);
      expect(cells![0], '30.1176');
    });

    test('invalid cell draft returns null refusal', () {
      expect(
        colorCellsFromCells(ColorCellMode.hsl, ColorCellMode.rgb, [
          '999',
          '',
          '',
          '',
        ]),
        isNull,
      );
    });

    test('empty cells map to empty cells', () {
      expect(
        colorCellsFromCells(ColorCellMode.hsl, ColorCellMode.rgb, [
          '',
          '',
          '',
          '',
        ]),
        ['', '', '', ''],
      );
    });
  });

  group('colorClassifyPaste smart paste', () {
    test('full valid css color populates all cells', () {
      expect(colorClassifyPaste('#ff8000').kind, ColorPasteKind.fullColor);
      expect(
        colorClassifyPaste('rgb(255 128 0)').kind,
        ColorPasteKind.fullColor,
      );
      expect(colorClassifyPaste('red').kind, ColorPasteKind.fullColor);
      expect(
        colorClassifyPaste('hsl(30 100% 50%)').kind,
        ColorPasteKind.fullColor,
      );
    });

    test('single numeric token targets focused cell', () {
      expect(colorClassifyPaste('128').kind, ColorPasteKind.singleToken);
      expect(colorClassifyPaste('0.5').kind, ColorPasteKind.singleToken);
    });

    test('invalid multi-token paste is rejected', () {
      expect(colorClassifyPaste('128 64').kind, ColorPasteKind.reject);
      expect(colorClassifyPaste('rgb(1 2').kind, ColorPasteKind.reject);
      expect(colorClassifyPaste('hello world').kind, ColorPasteKind.reject);
    });
  });

  test('strict numeric validation rejects signed input as symbols', () {
    expect(colorFieldCellError(ColorCellMode.rgb, 0, '+5'), isNotNull);
    expect(colorFieldCellError(ColorCellMode.rgb, 0, '-5'), isNotNull);
    expect(colorFieldCellError(ColorCellMode.rgb, 0, '5'), isNull);
    expect(colorFieldCellError(ColorCellMode.rgb, 3, '.5'), isNull);
  });
}
