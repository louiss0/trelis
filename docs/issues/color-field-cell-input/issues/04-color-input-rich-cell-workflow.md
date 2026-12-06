# 04 ColorInput rich cell workflow and projection

Status: resolved

**Blocked by:** 01, 02, 03

**What to build:** Promote `ProjectionColorInput` out of its `ProjectionTextInput` wrapper into its own dedicated projection (`ColorInputProjection` in `lib/src/prompt_surface.dart`) and rich state machine supporting three modes:

- Starts in free-text CSS mode (preserving existing `initialValue` validation, live preview, caret editing, and `required: false` empty acceptance).
- Pressing `F2` cycles `Text → RGB cells → HSL cells → Text`, converting valid colors automatically, opening empty cells on empty drafts, and displaying an inline notice while staying in the current mode if the draft is invalid or incomplete.
- In RGB/HSL cell mode: `Tab` / `Shift+Tab` / `Ctrl+B` move across the 4 cells (`R, G, B, A` or `H, S, L, A`); `Left`/`Right`/`Home`/`End`/`Backspace`/`Delete` edit within the focused cell; `Up`/`Down` step numeric values; smart paste populates all cells on full colors or inserts into the focused cell; `Enter` validates and returns `Accepted<ColorValue?>` (`RgbColorValue` / `HslColorValue`, or `null` when `!required` and all cells empty) or focuses the first offending cell.
- Live color preview rows (`previewRows`) stay visible below the cells and update on every edit/step.
- `F1` opens structured `HelpMenu` (warnings/restrictions at top, mode-specific shortcuts including `F2` and `Up`/`Down`, format rules, and `supplementaryHelp`) without mutating draft, mode, focus, or caret; `Escape` dismisses help before cancelling.

See the [spec](../spec.md) User Stories and Implementation Decisions.

## Acceptance criteria

- [ ] `ColorInputProjection` carries mode (`text`/`rgb`/`hsl`), text editable region or cell list + focused cell + caret, live preview rows, validation/notice, and structured help.
- [ ] `F2` cycles `Text → RGB → HSL → Text` with valid-color conversion, empty-to-empty handling, and invalid-draft refusal notice.
- [ ] Cell navigation (`Tab`/`Shift+Tab`/`Ctrl+B`), `Up`/`Down` stepping, smart paste, and targeted validation focus all work as specified.
- [ ] `Accepted` outcomes return `RgbColorValue` from RGB cells, `HslColorValue` from HSL cells, and the matching `ColorValue` subtype from text mode (or `null` when `!required` and empty).
- [ ] Behavior tests cover all transitions, stepping, paste, validation recovery, help preservation, cancellation, interruption, and EOF.

## Answer

ProjectionColorInput rewritten as its own state machine in lib/src/projection_formatted_inputs.dart with rich F2 cycling (Text -> RGB -> HSL -> Text), conversion/refusal notices, Tab/Shift+Tab/Ctrl+B cell navigation, Up/Down stepping, smart paste, ordered validation (empty before invalid), per-mode/cell F1 help, and live preview rows. Adapter: lib/src/projection_color_input_surface.dart. Tests: test/color_input_cells_test.dart (26 tests).
