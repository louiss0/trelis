# 10: Migrate formatted text-like inputs to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 05

**What to build:** Migrate MaskedInput, TagInput, NumberInput, PortInput, IPAddressInput, URLInput, EmailInput and ColorInput to environment-agnostic projection behaviors.

## Acceptance criteria

- [x] Each family has immutable blueprint behavior and typed projections appropriate to its editing/validation/task state; no behavior imports terminal ownership or output-profile machinery.
- [x] Formatting, masking, tag manipulation, numeric/network/color validation, protected URL draft rules, paste provenance, literal commands, validation recovery and documented defaults are preserved.
- [x] Rich, linear, automatic and screen-reader presentations derive from the same behavior state and use shared rendering for measurement, glyphs, width, colour and placement.
- [x] Scripted parity evidence against the legacy implementation is captured before each family becomes default through the public structural-theme path.
- [x] Transcript evidence covers opening, current editable views, submission attempts, validation occurrences, paste provenance, help, cancellation, interruption and input end where applicable.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/10-formatted-text-projection`. The branch merged the integration tip in `b6d82b5`; implementation HEAD before this tracker-resolution commit is `5fda884`. Verification environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**What was built.**

- `lib/src/projection_formatted_inputs.dart` implements immutable projection behavior for NumberInput, PortInput, IPAddressInput, EmailInput, URLInput and ColorInput. The single-line families compose the proven `ProjectionTextInput` behavior while retaining their own numeric bounds/conventions, network address spelling, email interpretation, protected URL draft rules, color parsing/preview withdrawal, validation recovery, paste literalness, help, cancellation, interruption and EOF semantics. Their only platform import is narrow `InternetAddress` value parsing; they import no terminal acquisition, session, output-profile, colour, width or glyph machinery.
- `lib/src/projection_formatted_input_surface.dart` owns session decoding, interaction resolution, output-profile interpretation, structural output, protected URL rendering, colour preview rows, lifecycle cleanup and transcript wiring for those families. Family content after acceptance remains ordered as the legacy components ordered it.
- `lib/src/projection_tag_input.dart` implements immutable tag-collection task state over the command-aware `ProjectionLineEditor`; `lib/src/projection_tag_input_surface.dart` owns structural collection rendering and composed editing. Tag canonicalization, duplicate/validation recovery, rich focus/edit/remove/preview, exact commands and literal pasted commands are behavior state rather than terminal code.
- `lib/src/masked_value_decoding.dart` is the shared finite mask decoder used by both the temporary legacy oracle and `lib/src/projection_masked_input.dart`. The projection behavior implements fixed and adaptive masked interpretation, slot correction, ambiguity/template resolution, required-slot validation, paste resolution, work-limit correction, rich slot focus/editing, provenance and lifecycle outcomes without terminal ownership facts.
- `lib/src/projection_masked_input_surface.dart` owns width-dependent masked draft rendering, structural heading/opening ordering, resize repaint, modal/nested editor composition, rich-capable linear live-row editing and transcript views. Supporting shared decoding preserves the legacy DEL byte distinction internally, while the composed line editor still treats it as a Backspace editing gesture before the mask-specific fallout behavior.
- `lib/src/prompt_surface.dart` carries typed immutable projections for formatted text, tags and masked drafts. `lib/src/theme_formatted_components.dart` now routes all eight public themed families through projection implementations by default: `projectionNumberInputSliceEnabled`, `projectionPortInputSliceEnabled`, `projectionIPAddressInputSliceEnabled`, `projectionEmailInputSliceEnabled`, `projectionURLInputSliceEnabled`, `projectionColorInputSliceEnabled`, `projectionTagInputSliceEnabled` and `projectionMaskedInputSliceEnabled` are all true. The legacy implementations remain temporarily selectable only as migration comparison oracles.

**Evidence captured.**

- `test/projection_formatted_text_slice_test.dart` is byte-for-byte legacy-oracle evidence through public structural themes for port, IP address, email, number, protected URL and color input across linear, rich, automatic and screen-reader forms. It covers validation recovery, defaults/initial values, cancellation, interruption, EOF, paste provenance/rejection, help, credential non-disclosure, protected draft editing, numeric grouping/bounds/precision, color preview withdrawal/restoration and network spelling.
- `test/projection_formatted_text_transcript_test.dart` covers opening, editable views, submission attempts, repeated validation occurrences, paste provenance, help, cancellation, interruption and input end for the formatted single-line seam.
- `test/projection_tag_input_slice_test.dart` compares linear and rich tag behavior byte-for-byte, including validation recovery, duplicates, help, cancellation, interruption, EOF, rich preview/focus/edit/remove and transcript lifecycle evidence.
- `test/projection_masked_input_slice_test.dart` compares linear fixed/adaptive and rich fixed/adaptive masked behavior byte-for-byte. Covered paths include accept/review/value/slot editing, invalid recovery, exact and quoted commands, pasted command literalness, cancellation/interruption/EOF, rich-capable linear nested editing, plain and heading opening order, ambiguity/template disambiguation, invalid template recovery, typing/arrows/Backspace/Delete, paste capacity and resolution, nested template help, ambiguity reopening, required validation, narrow width clipping/stacked fallback, resize repaint, automatic interaction and screen-reader interaction.
- `test/projection_masked_input_transcript_test.dart` covers opening, editable views, submission attempts, validation, paste provenance in both line-entry and rich slot-draft state, help, cancellation, interruption and input end.

**Actual verification results.**

- `dart test test/projection_formatted_text_slice_test.dart test/projection_formatted_text_transcript_test.dart test/projection_tag_input_slice_test.dart test/projection_masked_input_slice_test.dart test/projection_masked_input_transcript_test.dart test/projection_input_decoding_test.dart -r compact` - 92/92 passed.
- `dart test test/masked_input_test.dart test/projection_masked_input_slice_test.dart test/projection_masked_input_transcript_test.dart -r compact` - 55/55 passed; a final separate `dart test test/masked_input_test.dart -r compact` run also passed 36/36.
- Existing public/legacy family suites: `dart test test/tag_input_test.dart test/taginput_rich_repaint_test.dart test/number_input_test.dart test/network_input_test.dart test/url_input_test.dart test/email_input_test.dart test/color_input_test.dart test/color_duration_rich_repaint_test.dart -r compact` - 88 passed, 2 skipped, 0 failed.
- Structural public-theme matrices: plain/ascii/box/rail/branch/block - 444/444 passed; bracket/chevron/colon/double/form/ledger/line/minimal/round - 666/666 passed.
- Focused migration/runtime regression suites (`projection_formatted_text_slice_test`, `projection_tag_input_slice_test`, `projection_text_input_slice_test`, `projection_text_input_transcript_test`, `projection_input_decoding_test`, `projection_slider_slice_test`) - 160/160 passed after the integration merge.
- Modal/repaint regression evidence: `projection_text_input_modal_feedback_test`, `projection_secret_input_modal_feedback_test` and the masked slice - 25/25 passed, including the nested masked template-help byte parity case.
- `dart analyze` after the integration merge, and final `dart analyze lib test` after the last implementation change - no issues found.
- `dart format --output=none --set-exit-if-changed lib test` - 416 files checked, 0 changed.
- `dart run tool/check_public_api.dart` - positive fixture and negative public API inventory passed.
- `dart run tool/check_issue_tracker.dart` - 225 Git-backed tracker files checked cleanly, including the rerun after this resolution publication.
- `git diff --check` - clean before tracker publication.

**Limitations.** Evidence is deterministic scripted/public-theme evidence on Windows, not native-console or PTY interaction evidence. Byte parity is broad but representative rather than mathematically exhaustive across every possible input, structure, palette, width, resize sequence and help permutation. The full repository suite was not run; the focused migration suites, existing formatted/masked/tag family suites and all fifteen structural acceptance matrices above were run instead. Legacy implementations remain present only as temporary migration oracles; their contraction is a later gate, not part of this ticket.
