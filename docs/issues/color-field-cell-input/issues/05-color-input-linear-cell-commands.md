# 05 ColorInput linear and screen-reader /rgb and /hsl commands

Status: resolved

**Blocked by:** 04

**What to build:** Implement `/rgb`, `/hsl`, and `/text` command handling in `ProjectionColorInput`'s linear and screen-reader workflow:

- Starts in single-line CSS text mode with `/rgb`, `/hsl`, `/help`, and `/cancel` commands (plus standard backslash quoting and literal identified paste).
- Entering `/rgb` or `/hsl` switches into step-by-step cell entry (`R (0-255)` → `G (0-255)` → `B (0-255)` → `A (0-1, optional)` or `H (0-360)` → `S (0-100)` → `L (0-100)` → `A (0-1, optional)`).
- Each cell validates on `Enter`, retaining invalid drafts for correction, and submitting after the final `A` cell returns `Accepted<RgbColorValue>` / `Accepted<HslColorValue>`.
- Pressing `Escape` or entering `/text` during step-by-step cell entry returns to free-text mode; `/cancel` cancels; `Ctrl+C` interrupts.
- `/help` and `F1` in linear mode produce identical structured `HelpMenu` output naming the current mode/cell, restrictions, commands, and quoting rules.

See the [spec](../spec.md) Solution and User Stories.

## Acceptance criteria

- [ ] `/rgb` and `/hsl` walk through all 4 cells sequentially and submit `RgbColorValue` / `HslColorValue` after the optional Alpha cell.
- [ ] Leaving Alpha blank omits alpha (`alpha: 1.0`).
- [ ] `Escape` and `/text` return cleanly to free-text entry; `/cancel` returns `Cancelled`; `Ctrl+C` returns `Interrupted`.
- [ ] Linear `F1` and `/help` emit the same structured `HelpMenu` for both free-text and active cell steps.
- [ ] Linear and screen-reader tests verify full flows, validation retries, command quoting, and outcomes.

## Answer

Linear and screen-reader modes accept /rgb and /hsl step-by-step cell entry commands, /text (or Escape) returns to free-text entry, /cancel cancels. No opening notices in linear mode; legacy dialect label and guidance contracts preserved. Tests: test/color_input_cells_test.dart.
