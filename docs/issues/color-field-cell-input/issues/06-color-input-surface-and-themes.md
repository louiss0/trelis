# 06 ColorInput cell surface rendering and theme integration

Status: resolved

**Blocked by:** 04, 05

**What to build:** Wire `ColorInputProjection` into the projection surface layer (`lib/src/projection_formatted_input_surface.dart` or a dedicated `lib/src/projection_color_input_surface.dart`) and `ThemeFormattedPrompt.color` so rich RGB/HSL cells render cleanly across all 15 structural themes:

- Render inline single-row cell containers (`[>255<] [ 128 ] [  0  ] [     ]`) with active-cell cue (e.g., `rgb · 1/4 R (0-255)` or `hsl · 4/4 A (0-1, optional)`), compact hint advertising `F2` mode switching and `F1` help, and live preview rows below.
- Preserve narrow-width wrapping (wrapping whole cells without splitting mid-token), Unicode and ASCII glyph profiles, `NO_COLOR` readability, session-coordinated modal help, live feedback coexistence, and idle resize repainting.
- Keep existing `theme.colorInput(...)` public method signature unchanged.

See the [spec](../spec.md) Solution and Implementation Decisions.

## Acceptance criteria

- [ ] Rich cell mode renders inline cells, active-cell cue, compact hint, and live preview rows cleanly across all 15 structural themes (enclosing, heading, rail, plain).
- [ ] Narrow terminal widths wrap cells without overflowing declared geometry or splitting tokens.
- [ ] Session-coordinated `F1` modal help, background feedback updates, and resize repaints preserve active mode, cell drafts, focus, and caret.
- [ ] End-to-end theme tests cover rich `F2` cycling, linear `/rgb` & `/hsl`, ASCII/`NO_COLOR`, narrow terminals, and feedback coexistence.

## Answer

Rich cells render framed inline rows with active-cell cue, F2/F1 compact hint and live preview rows across all 15 structural themes; narrow widths wrap prose rows and window cell contents without overflow; ASCII and unicode glyph profiles verified; session-coordinated modal help and resize repaint flow through the shared runtime. Tests: test/color_input_theme_test.dart (21 tests). theme.colorInput(...) signature unchanged.
