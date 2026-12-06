# Color field-cell input

Status: ready-for-agent
Labels: ready-for-agent

## Problem Statement

Entering `rgb(...)` and `hsl(...)` colors in `ColorInput` currently requires typing complete CSS function syntax by hand on a single free-form text line. Users have to remember channel ordering, delimiters, percentage signs, and alpha syntax while manually moving the caret through punctuation to adjust individual channels. At the same time, callers receiving `ColorValue` only get normalized `0..1` sRGB doubles and a raw `source` string rather than typed channel numbers matching how the color was entered.

Users want to keep fast free-text CSS entry for hex and named colors (like `#ff0000` or `red`) while pressing a single keyboard shortcut (`F2`) in rich mode—or `/rgb` and `/hsl` in linear mode—to switch into structured **field cells** for RGB and HSL (matching the inline field-cell experience of `CronInput`), with numeric `Up`/`Down` stepping, live preview, automatic color conversion across modes, and sealed `ColorValue` subtypes carrying exact structured channel values.

## Solution

Extend `ColorInput` with a **three-mode rich workflow** and **linear cell-entry commands**, backed by **sealed `ColorValue` subtypes** and a pure internal field-cell model:

1. **Sealed `ColorValue` subtypes (`lib/src/formatted_values.dart`, exported publicly):**
   - `ColorValue` becomes a `sealed class ColorValue` retaining its existing `source`, `red`, `green`, `blue`, `alpha`, and `hue` fields for backward compatibility.
   - Four concrete subtypes expose exact parsed values for exhaustive pattern matching:
     - `RgbColorValue` (`r`, `g`, `b` in `0–255`, `alpha` in `0–1`)
     - `HslColorValue` (`hue` in `[0, 360)`, `saturation` in `0–100`, `lightness` in `0–100`, `alpha` in `0–1`)
     - `HexColorValue` (hex spellings `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`)
     - `NamedColorValue` (static CSS color names such as `red`, `transparent`)

2. **Rich interaction (`F2` mode cycling):**
   - `ColorInput` opens in **free-text CSS mode** (accepting hex, `rgb()`/`rgba()`, `hsl()`/`hsla()`, and static names).
   - Pressing **`F2`** cycles modes: **`Text → RGB cells → HSL cells → Text`**.
   - **RGB cells** show 4 inline cells: `[R] [G] [B] [A]` (`R/G/B`: strict `0–255`, `A`: optional `0–1`).
   - **HSL cells** show 4 inline cells: `[H] [S] [L] [A]` (`H`: strict `0–360`, `S/L`: strict `0–100`, `A`: optional `0–1`).
   - Leaving the 4th `A` (Alpha) cell blank omits alpha (opaque `1`), mirroring Quartz cron's optional 7th `year` cell.
   - `Tab` / `Shift+Tab` (and `Ctrl+B`) move between cells; `Up`/`Down` step numeric values (`R/G/B` ±1 clamped `0–255`, `H` ±1 wrapping `0–359`, `S/L` ±1 clamped `0–100`, `A` ±0.1 clamped `0–1`); `Enter` validates and submits (or focuses the first missing/invalid cell); `F1` opens structured `HelpMenu` for the active mode/cell.
   - Live color preview rows (`Value: ...` and `approximate rounded hex preview: ...`) remain visible below the cells while editing.

3. **Mode conversion and smart paste:**
   - Switching modes with `F2` converts a valid current color into the target mode's representation (`#ff8000` → RGB `[255] [128] [0] []` → HSL `[30] [100] [50] []` → text `hsl(30 100% 50%)`).
   - Switching from an empty draft opens empty cells (and when `required: false`, submitting all-empty cells accepts `null`).
   - Switching from an invalid or incomplete draft refuses the switch with an inline notice and keeps the user in the current mode so nothing is silently lost.
   - In cell mode, identified paste of a full valid CSS color (`#ff8000`, `rgb(...)`, `hsl(...)`, `red`) populates all cells in the active cell mode; pasting a single token inserts into the focused cell.

4. **Linear & screen-reader interaction:**
   - Starts in single-line CSS text mode with `/rgb`, `/hsl`, `/help`, and `/cancel`.
   - Running `/rgb` or `/hsl` prompts one cell at a time (`R → G → B → A (optional)` or `H → S → L → A (optional)`) and submits the assembled `RgbColorValue` / `HslColorValue` after the final cell.
   - `Escape` or `/text` returns to free-text mode without losing session continuity.

## User Stories

1. As a CLI user entering a hex or named color, I want `ColorInput` to start in free-text CSS mode so my existing `#ff0000` / `red` workflow is unchanged.
2. As a CLI user authoring an RGB or HSL color in rich mode, I want to press `F2` to cycle `Text → RGB cells → HSL cells → Text`, seeing 4 inline cells (`[R] [G] [B] [A]` or `[H] [S] [L] [A]`) with the optional Alpha cell last.
3. As a CLI user editing RGB or HSL cells, I want `Tab` / `Shift+Tab` to move across cells and `Up`/`Down` to step numeric values (`R/G/B` by 1 in `0–255`, `H` by 1 wrapping `0–359`, `S/L` by 1 in `0–100`, `A` by `0.1` in `0–1`) so I can fine-tune colors interactively.
4. As a CLI user switching formats mid-entry, I want valid colors converted automatically between text, RGB cells, and HSL cells, while invalid or incomplete drafts block switching with a clear notice so my edits are never silently discarded.
5. As a CLI user who copies a CSS color (`#ff8000`, `rgb(255 128 0)`, `hsl(30 100% 50%)`, `rebeccapurple`) and pastes it into cell mode, I want all cells populated automatically in the active cell mode, while pasting a single number inserts into the focused cell.
6. As a CLI user editing in cell mode, I want the live color preview (`Value: ...` and approximate rounded hex) to stay visible below the cells as I type or step values.
7. As a CLI user in linear or screen-reader mode, I want `/rgb` and `/hsl` commands to step through the 4 cells one at a time and submit after the Alpha cell, with `Escape` or `/text` returning to free-text entry.
8. As a Dart developer consuming `theme.colorInput(...)`, I want to pattern-match on sealed `ColorValue` subtypes (`RgbColorValue`, `HslColorValue`, `HexColorValue`, `NamedColorValue`) to read exact channel numbers without re-parsing `source`, while keeping `source`, `red`, `green`, `blue`, `alpha`, and `hue` compatible.

## Implementation Decisions

- **Sealed `ColorValue` hierarchy**:
  - `sealed class ColorValue` preserves `source`, `red`, `green`, `blue`, `alpha`, and `hue`.
  - `RgbColorValue` exposes `double r`, `double g`, `double b` (`0–255`) and `double alpha` (`0–1`).
  - `HslColorValue` exposes `double hue` (`[0, 360)`), `double saturation` (`0–100`), `double lightness` (`0–100`), and `double alpha` (`0–1`).
  - `HexColorValue` and `NamedColorValue` wrap hex and named CSS inputs respectively.
  - Assembled `source` strings from cell mode use modern space-separated CSS Color 4 syntax (`rgb(255 128 0)`, `rgb(255 128 0 / 0.5)`, `hsl(200 50% 50%)`, `hsl(200 50% 50% / 0.5)`).
- **Strict numeric cell rules**:
  - RGB cells: `R`, `G`, `B` accept ASCII decimal numbers in `0–255` (up to 12 digits); `A` accepts `0–1` or empty.
  - HSL cells: `H` accepts ASCII decimal numbers in `0–360`; `S`, `L` accept `0–100` (implicit `%`); `A` accepts `0–1` or empty.
  - Empty `A` omits alpha (opaque `1`). When `required: false` and all 4 cells are empty, `Enter` accepts `null`.
- **Up/Down stepping**:
  - Bare numeric values step by `1` for `R/G/B` (clamped `0–255`), `1` for `H` (wrapping `0–359`), `1` for `S/L` (clamped `0–100`), and `0.1` for `A` (clamped `0–1`, formatted cleanly without floating-point noise like `0.30000000000000004`). Stepping an empty cell starts at `0` (or `1` on Down for `A`? Starts at `0` on Up, `max` or `0` cleanly clamped).
- **Keyboard decoding**:
  - Add a dedicated logical key in `PromptSurfaceKey` for `F2` (decoded from POSIX `\x1bOQ` / `\x1b[12~` and Windows native console `VK_F2`), preserving ADR 0001 separation so component behavior never parses raw terminal bytes.
- **Structured help**:
  - Rich `F1` and linear `/help` / `F1` use `HelpMenu` with `Warnings:` / `Restrictions:` at the top, mode-specific `Shortcuts:` (including `F2` mode cycling and `Up`/`Down` stepping) and `Commands:` (`/rgb`, `/hsl`, `/text`, `/help`, `/cancel`).

## Out of Scope

- Non-sRGB CSS color spaces (`oklch`, `lab`, `lch`, `display-p3`, `color()`).
- 2D color pickers or mouse-driven swatch grids.
- Constructor parameter for forcing an initial cell mode (can be added later if needed).
