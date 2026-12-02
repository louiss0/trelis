# 11: Migrate Slider and RangeSlider to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 04

**What to build:** Migrate slider and range-slider behavior to immutable projections with logical adjustment events and renderer-owned visual presentation.

## Acceptance criteria

- [x] Slider behavior consumes decoded logical adjustment, paging, boundary, submission, cancellation, interruption, EOF and help events rather than raw keys.
- [x] Typed projections represent minimum/maximum/step/current values, range endpoints, validation and help state without glyph, width, colour or geometry facts.
- [x] Decimal/numeric formatting, stepping, boundary behavior, initial values, validation and outcome types remain exact.
- [x] Scripted parity evidence is captured before the projection implementation becomes the default public theme path.
- [x] Narrow-terminal presentation, repaint, measurement, colour and glyph selection are renderer responsibilities covered by scripted resize/profile tests.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/11-slider-range-projection`, with the implementation complete through work commit `47950db`. The branch merged the current integration tip `b47ef85` in merge commit `ea8f215`; conflicts in the shared projection vocabulary and legacy library part list were resolved by unioning the boolean and slider projection families. Verification environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**What was built.**

- `lib/src/projection_slider.dart` implements environment-agnostic `ProjectionSlider` and `ProjectionRangeSlider` behavior over decoded `PromptInputEvent`s. Decimal values use scaled `BigInt` arithmetic and exact grid validation rather than binary floating point; entries are never rounded or clipped. Configuration, precision, bounds, minimum gap and initial-value validation retain the legacy spelling-sensitive semantics. Rich adjustment consumes logical arrow keys; paging and boundary keys are decoded events with their legacy editing/no-op meanings. Rich and linear editing preserve grapheme caret behavior, paste provenance/rejection, exact `/help` and `/cancel` command handling, backslash-quoted literals, validation recovery, endpoint roles, linear range review, cancellation, interruption, EOF, input-failure propagation and acceptance outcome types.
- `lib/src/prompt_surface.dart` adds immutable `SliderEditorProjection`, `SliderProjection` and `RangeSliderProjection` task state. These projections carry labels, exact decimal bounds/step/gap/current endpoints, focus, editing caret state, validation/messages and help state; they contain no glyph, width, colour, geometry, acquisition, measurement or terminal ownership facts.
- `lib/src/projection_slider_surface.dart` owns session decoding and presentation interpretation for the family. The adapter uses shared projection runtime machinery for input decoding, structured output, modal-help coordination, resize observation/repaint, writer failure propagation and cleanup. Rich repainting, narrow-terminal wrapping, colour and glyph interpretation, linear transcripts, endpoint headings and help presentation are renderer responsibilities rather than behavior concerns.
- `lib/src/theme_formatted_components.dart` routes public themed `slider` and `rangeSlider` prompts through the projection implementations behind the internal migration switch `projectionSliderSliceEnabled` (default true). The legacy implementation remains temporarily available only as the migration comparison/contract seam.

**Scripted parity and migration ordering.** Commit `6ded1ac` captured byte-for-byte scripted rich parity before default enablement: slider adjustment plus submission and range-slider focus navigation plus submission matched the legacy implementation in both outcome values and exact output bytes. Commit `8b7b68c` then enabled the projection implementation as the themed default. The retained oracle group is explicitly labelled temporary migration evidence. Later commits `0e585e6`, `504f5c7` and `47950db` centralized help rendering and completed exactness, outcome and resize assertions without changing the migration ordering.

**Behavioral and public evidence.** `test/projection_slider_behavior_test.dart` now covers exact decimal stepping across zero without binary rounding, step-grid and precision spelling, refusal of boundary crossings without clipping, minimum-gap endpoint adjustment, valid and invalid initial values, exact spelling of linear initial values through submission/review, editor caret boundary keys, paging-key consumption, rich endpoint roles, inverted linear endpoint correction, validation retention, help state, cancellation, interruption, EOF, input failure and the absence of terminal-ownership imports in behavior/projection code. `test/projection_slider_slice_test.dart` covers the temporary byte parity oracle, unavailable explicit-rich output, public default rich editing and modal-help coordination, public linear command help, public linear range endpoint/review behavior, narrow geometry wrapping, resize repaint preserving the adjusted value with observer cancellation, and colour/unicode versus uncoloured/ascii profile interpretation.

**Actual post-merge verification results.**

- Focused merged-family suite: `dart test test/projection_slider_behavior_test.dart test/projection_slider_slice_test.dart test/projection_boolean_slice_test.dart test/projection_boolean_transcript_test.dart test/projection_boolean_modal_feedback_test.dart test/projection_text_input_public_evidence_test.dart --reporter compact` - 63/63 tests passed.
- `dart analyze` - no issues found.
- `dart format --output=none --set-exit-if-changed .` - 927 files checked, 0 changed.
- `git diff --check` - clean.
- `dart run tool/check_issue_tracker.dart` - clean after tracker publication.
- The public API checker was not run because this ticket added no public barrel surface; projection behavior, events and surfaces remain internal implementation vocabulary.

**Limitations.** Evidence is deterministic scripted/public-theme evidence on Windows, not native console or PTY evidence; native re-establishment remains the later migration gate. Byte parity is representative rich migration-oracle evidence, not an exhaustive claim for every help, linear, resize or rendering permutation. Linear rendering is validated for behavior and public outcomes but is not claimed byte-identical to the legacy sequential editor. Resize and narrow/profile rendering evidence exercises the slider renderer directly; range rendering shares the same renderer/runtime path but does not have independent resize-profile permutations. The full repository test suite was not run for this ticket beyond the focused merged-family suites above.
