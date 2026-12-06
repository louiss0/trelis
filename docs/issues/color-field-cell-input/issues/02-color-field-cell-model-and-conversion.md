# 02 Color field-cell model, stepping, and mode conversion

Status: resolved

**Blocked by:** 01

**What to build:** Create an internal, environment-agnostic library `lib/src/color_field_cells.dart` (mirroring `lib/src/cron_field_cells.dart`, intentionally absent from `lib/trelis.dart`) that owns all pure task logic for RGB and HSL field cells:

- Ordered 4-cell schemas for `ColorCellMode.rgb` (`R 0-255`, `G 0-255`, `B 0-255`, optional `A 0-1`) and `ColorCellMode.hsl` (`H 0-360`, `S 0-100`, `L 0-100`, optional `A 0-1`).
- Strict numeric per-cell validation (rejecting non-numeric tokens, out-of-range values, and >12 digits) and ordered whole-draft validation that returns the first empty required cell or first invalid cell index + field-specific error message.
- `Up`/`Down` stepping (`R/G/B`: ±1 clamped `0–255`, `H`: ±1 wrapping `0–359`, `S/L`: ±1 clamped `0–100`, `A`: ±0.1 clamped `0–1` with clean decimal formatting).
- Assembly into modern CSS Color 4 strings (`rgb(R G B)` / `rgb(R G B / A)`, `hsl(H S% L%)` / `hsl(H S% L% / A)`) and directly into `RgbColorValue` / `HslColorValue` (plus empty all-blank handling when `required: false`).
- Mode conversion helpers (`Text → RGB cells → HSL cells → Text`) that convert valid colors, map empty to empty, and report a refusal reason when the current draft is invalid or incomplete.
- Smart paste classification: full valid CSS color strings populate all 4 cells in the active cell mode; single numeric tokens insert into the focused cell; invalid multi-token pastes are rejected atomically without mutating existing cells.

See the [spec](../spec.md) Implementation Decisions.

## Acceptance criteria

- [ ] RGB and HSL schemas expose ordered descriptors (name, position `1/4..4/4`, range cue, optional flag on Alpha).
- [ ] Strict numeric validation accepts valid in-range numbers and rejects units, symbols, and out-of-range numbers with cell-specific messages.
- [ ] `Up`/`Down` stepping clamps `R/G/B`, `S/L`, and `A`, wraps `H` modulo 360, and formats `A` without floating-point artifacts.
- [ ] Mode conversion round-trips valid colors across `Text`, `RGB`, and `HSL`, maps empty to empty, and refuses invalid/incomplete drafts with a notice.
- [ ] Smart paste populates all cells on full valid CSS colors (hex, named, rgb, hsl) and inserts single tokens into the focused cell.
- [ ] Unit tests in `test/color_field_cells_test.dart` cover all schemas, validation, stepping, assembly, conversion, and paste cases.

## Answer

Internal lib/src/color_field_cells.dart implements RGB/HSL 4-cell schemas, strict numeric validation, Up/Down stepping (clamped/wrapped per channel), CSS assembly, exact-subtype construction, mode conversion with refusal reasons, and smart paste classification. Tests: test/color_field_cells_test.dart (35 tests).
