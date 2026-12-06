# 01 Sealed ColorValue subtypes

Status: resolved

**Blocked by:** none

**What to build:** Convert `ColorValue` in `lib/src/formatted_values.dart` into a `sealed class ColorValue` with four concrete subtypes—`RgbColorValue`, `HslColorValue`, `HexColorValue`, and `NamedColorValue`—and export them from `package:trelis/trelis.dart`. Keep existing `source`, `red`, `green`, `blue`, `alpha`, and `hue` fields on `ColorValue` so existing callers remain source-compatible. Update `parseSRGBColor` to construct the matching subtype carrying exact parsed channel numbers (`RgbColorValue`: `r`, `g`, `b` in `0–255`; `HslColorValue`: `hue` in `[0, 360)`, `saturation` in `0–100`, `lightness` in `0–100`; `HexColorValue`; `NamedColorValue`). See the [spec](../spec.md) Solution and Implementation Decisions.

## Acceptance criteria

- [ ] `ColorValue` is a `sealed class` with subtypes `RgbColorValue`, `HslColorValue`, `HexColorValue`, and `NamedColorValue` exported from `lib/trelis.dart`.
- [ ] Existing `ColorValue` fields (`source`, `red`, `green`, `blue`, `alpha`, `hue`) behave identically for all existing tests and fixtures.
- [ ] `parseSRGBColor` returns the exact subtype for hex, named/`transparent`, `rgb()`/`rgba()`, and `hsl()`/`hsla()` inputs, with exact `r`/`g`/`b` (`0–255`) or `hue`/`saturation`/`lightness` (`0–360`, `0–100`, `0–100`) values.
- [ ] Public API check (`tool/check_public_api.dart` and `fixtures/public_api_fixture`) is updated and passes.
- [ ] Unit tests cover exhaustive `switch (color)` pattern matching and channel accuracy across all four subtypes.

## Answer

ColorValue is sealed with RgbColorValue, HslColorValue, HexColorValue and NamedColorValue subtypes in lib/src/formatted_values.dart; parseSRGBColor returns exact subtypes. Exported through lib/trelis.dart; public API fixture extended. Tests: test/color_value_subtypes_test.dart.
