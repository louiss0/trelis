import 'package:test/test.dart';
import 'package:trelis/src/formatted_values.dart';
import 'package:trelis/trelis.dart' as public_api;

void main() {
  group('Sealed ColorValue subtypes', () {
    test('parseSRGBColor returns RgbColorValue with exact 0-255 channels', () {
      final value = parseSRGBColor('rgb(255 128 0 / 0.5)');
      expect(value, isA<RgbColorValue>());
      final rgb = value! as RgbColorValue;
      expect(rgb.source, 'rgb(255 128 0 / 0.5)');
      expect(rgb.r, 255);
      expect(rgb.g, 128);
      expect(rgb.b, 0);
      expect(rgb.alpha, closeTo(0.5, 1e-9));
      expect(rgb.red, closeTo(1.0, 1e-9));
      expect(rgb.green, closeTo(128 / 255, 1e-9));
      expect(rgb.blue, closeTo(0.0, 1e-9));
      expect(rgb.hue, isNull);

      final pct = parseSRGBColor('rgb(100%, 50%, 0%)')! as RgbColorValue;
      expect(pct.r, closeTo(255, 1e-9));
      expect(pct.g, closeTo(127.5, 1e-9));
      expect(pct.b, 0);
      expect(pct.alpha, 1.0);
    });

    test('parseSRGBColor returns HslColorValue with exact H/S/L channels', () {
      final value = parseSRGBColor('hsl(200 50% 40% / 0.25)');
      expect(value, isA<HslColorValue>());
      final hsl = value! as HslColorValue;
      expect(hsl.source, 'hsl(200 50% 40% / 0.25)');
      expect(hsl.hue, closeTo(200, 1e-9));
      expect(hsl.saturation, closeTo(50, 1e-9));
      expect(hsl.lightness, closeTo(40, 1e-9));
      expect(hsl.alpha, closeTo(0.25, 1e-9));
    });

    test('parseSRGBColor returns HexColorValue and NamedColorValue', () {
      final hex = parseSRGBColor('#ff8000');
      expect(hex, isA<HexColorValue>());
      expect(hex!.red, closeTo(1.0, 1e-9));
      expect(hex.green, closeTo(128 / 255, 1e-9));
      expect(hex.blue, 0);
      expect(hex.alpha, 1.0);

      final named = parseSRGBColor('rebeccapurple');
      expect(named, isA<NamedColorValue>());
      expect(named!.source, 'rebeccapurple');

      final transparent = parseSRGBColor('transparent');
      expect(transparent, isA<NamedColorValue>());
      expect(transparent!.alpha, 0.0);
    });

    test('exhaustive switch works via public API export', () {
      String describe(public_api.ColorValue color) => switch (color) {
        public_api.RgbColorValue(:final r, :final g, :final b) =>
          'rgb:$r,$g,$b',
        public_api.HslColorValue(
          :final hue,
          :final saturation,
          :final lightness,
        ) =>
          'hsl:$hue,$saturation,$lightness',
        public_api.HexColorValue(:final source) => 'hex:$source',
        public_api.NamedColorValue(:final source) => 'named:$source',
      };

      expect(describe(parseSRGBColor('rgb(10 20 30)')!), 'rgb:10.0,20.0,30.0');
      expect(
        describe(parseSRGBColor('hsl(120 50% 25%)')!),
        'hsl:120.0,50.0,25.0',
      );
      expect(describe(parseSRGBColor('#abc')!), 'hex:#abc');
      expect(describe(parseSRGBColor('red')!), 'named:red');
    });
  });
}
