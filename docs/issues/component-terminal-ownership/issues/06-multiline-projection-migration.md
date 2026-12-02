# 06: Migrate Multiline input to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 04

**What to build:** Migrate multiline input to immutable projection behavior, including multi-row editing, finish gestures, paste containing newlines, validation, help, transcript evidence and resize behavior.

## Acceptance criteria

- [x] Multiline behavior consumes decoded events including the logical finish gesture; it does not parse CR/LF or terminal-specific byte sequences directly.
- [x] Typed projections represent multi-line editable state, caret position, validation/help state and submission metadata without geometry or terminal ownership facts.
- [x] Existing multiline finish, CRLF, paste, validation recovery, maximum length, initial value, cancellation, interruption, EOF and help behavior is preserved in rich, linear, automatic and screen-reader interaction.
- [x] Scripted parity evidence against the legacy implementation is recorded before default-on migration, then the public theme path uses the projection implementation by default.
- [x] Resize repaint and narrow-terminal behavior are renderer responsibilities demonstrated through public scripted recipes.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/06-multiline-projection`: implementation commit `4e059f1`, followed by merge commit `c279940` integrating the current integration tip `b47ef85`. This resolution commit adds the final screen-reader/unavailable parity cases and the tracker record. Environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**What was built.**

- `lib/src/prompt_surface.dart`: the multiline projection vocabulary. `MultilineProjection` carries the label, raw multi-line draft, grapheme caret and length, linear workflow stage, ordered semantic presentation occurrences, validation/help state, rich action selection, paste provenance and submission metadata. `MultilineSubmission` records value, literal status and paste provenance. The projection types carry no geometry, colour, profile, acquisition, ownership, cleanup or terminal-detection facts.
- `lib/src/projection_multiline.dart`: `ProjectionMultiline`, an immutable configuration whose per-invocation behavior loops over decoded `PromptInputEvent`s. Rich editing handles newline text, the logical finish key, vertical and horizontal caret motion, line-boundary Home/End (including the decoded control-key spellings), deletion, action selection/activation/reset, paste normalization and rejection, maximum-length insertion rejection, validation recovery, modal help, cancellation, interruption and EOF. Linear editing reproduces the one-line-at-a-time `/list`, `/edit`, `/insert`, `/remove`, `/done`, `/help` and `/cancel` workflow, including nested stage entry, command quoting and the synthetic backslash protection, paste provenance, per-stage length budgets, invalid line numbers, removal confirmation and replacement-line command refusal. Behavior never sees raw terminal byte sequences: CR/LF meaning is assigned by the shared decoding profile before the logical event crosses the surface.
- `lib/src/projection_multiline_surface.dart`: `ProjectionMultilineSessionAdapter`, the terminal-side interpreter. It composes the legacy-compatible opening and structural stage output, writes linear command events and sequential current-view reports, renders the rich focused-line live frame with truthful narrow-terminal overflow markers, coordinates modal help, feedback, writer failure and resize repaint through `ProjectionSessionRuntime`, and records transcript evidence. `promptProjectionMultilineWithSession` resolves rich/linear/screen-reader interaction through the shared resolver and preserves explicit rich unavailability.
- `lib/src/theme_text_components.dart`: the public structural-theme multiline path now uses the projection implementation by default behind the internal migration comparison switch `projectionMultilineSliceEnabled` (default `true`). The legacy `Multiline` implementation remains available only as the migration oracle/compatibility implementation. The public package barrel and public theme method signatures are unchanged.

**Public-behavior and parity evidence.**

- `test/projection_multiline_slice_test.dart` composes public themes with `IoRecipe.scripted`, runs every scenario through the projection path and the legacy path, and compares outcome type, accepted value and exact output bytes. Coverage includes rich finish and multi-row entry, action selection and activation, editing keys, CRLF entry and framed CRLF paste, paste control/length rejection, validation recovery, maximum length, initial values, F1 help open/dismissal, narrow-terminal scrolling, cancellation, interruption, EOF, all linear line commands and nested workflows, quoted commands, linear paste and validation, automatic rich/linear fallback, screen-reader entry/help/validation, and explicit rich unavailability.
- `test/projection_multiline_edge_test.dart` adds byte-parity edge evidence for nested-stage F1 and `/help`, command-shaped initial values, paste rejection paths, ignored input while actions are selected, repaint after unknown keys, grapheme clusters and structural Plain/Rail/Box/Branch theme output.
- `test/projection_multiline_resize_test.dart` uses public scripted recipes and a public resize observer to prove repaint at newly observed geometry, byte-identical legacy resize repaint, narrow initial geometry and cancellation of resize observation when the prompt finishes.
- `test/projection_multiline_behavior_test.dart` is supplemental internal prompt-surface evidence that the environment-agnostic behavior consumes logical finish/text/paste/key events and emits typed projections without terminal facts.
- `test/projection_multiline_transcript_test.dart` is supplemental internal evidence for opening, current editable views, distinct submission and validation occurrences, help, paste provenance, cancellation, interruption and input end.
- Existing public `test/public_multiline_input_test.dart` passes against the default projection path, including separately delivered Ctrl+J finish, same-event CRLF as newline data, framed CRLF paste and validation recovery.

**Actual verification results.**

- Post-merge focused projection suite (multiline behavior/transcript/slice/edge/resize plus TextInput, boolean, runtime, rendering-session and decoding suites): 145/145 tests passed.
- Multiline regression and migration suites (`multiline_test.dart`, `public_multiline_input_test.dart`, `multiline_tag_migration_test.dart`, `linear_text_input_events_test.dart`): 47/47 tests passed.
- Fifteen structural theme acceptance matrices (plain, ascii, block, box, bracket, branch, chevron, colon, double, form, ledger, line, minimal, rail and round): 1110/1110 tests passed.
- Session, lifecycle, public theme instance and I/O recipe focused suites: 134/134 tests passed.
- `dart analyze`: no issues found.
- `dart format --output=none --set-exit-if-changed lib test tool fixtures/public_api_fixture/bin`: clean, 0 files changed.
- `git diff --check`: clean.
- `dart run tool/check_issue_tracker.dart`: clean after this tracker update.
- The public API checker was not required: no public barrel export, public theme signature, positive fixture API or other public surface changed.

**Evidence limitations.** Verification is deterministic scripted/public-recipe evidence on Windows, not native console or PTY evidence; native re-establishment remains the later ownership gate. Byte-for-byte legacy comparisons are temporary migration-oracle evidence, and transcript observation remains internal supplemental evidence rather than a public testing seam. The full test suite was not rerun for this ticket; the focused migration, regression, session, recipe and all fifteen structural acceptance-matrix suites above are the recorded checkpoint evidence.
