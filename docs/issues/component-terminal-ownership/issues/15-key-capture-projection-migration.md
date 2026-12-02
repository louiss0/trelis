# 15: Migrate Keypress and Keybind capture to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 01, 04

**What to build:** Migrate Keypress, Keybind and joined-keybind behavior to the projection architecture using the decoded gesture event vocabulary designed in ticket 01.

## Acceptance criteria

- [x] Capture behavior receives logical gesture events with modifier/key provenance sufficient to reconstruct the component-approved capture contract, without reading raw terminal escape sequences.
- [x] Typed projections represent capture prompts, captured gestures/sequences, validation, help and submission metadata without terminal rendering facts.
- [x] Keypress, keybind sequence termination, cancellation, interruption, EOF, literal/help command interactions and outcome types are preserved.
- [x] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [x] The design remains internal: public custom component authoring and raw byte-level scripting are not introduced.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/15-key-capture-projection` (work commit `7c6f7b0`, merge commit `2d7c814` integrating integration tip `b47ef85`), verified on Windows x64 with Dart SDK 3.13.2. Post-merge verification: `dart analyze` no issues, `dart format` clean, focused key-capture/projection/boolean suites all green.

**What was built.**

- `lib/src/key_capture_behavior.dart`: environment-agnostic keypress capture behavior. `ProjectionKeypress` is the immutable blueprint; one `_KeypressWorkflow` per invocation runs the imperative loop over decoded prompt input events — capture candidates arrive as `PromptGestureEvent`/`PromptKeyEvent`/`PromptTextEvent` with `observed`/`ambiguous` provenance and modifier sets; workflow keys (enter, escape, interrupt, help, EOF) stay semantic. The behavior never reads raw terminal escape sequences: the only imports are the prompt-surface vocabulary, presentation values and result types. The public `KeyGesture`/`KeyModifier`/`KeyGestureProvenance` result vocabulary moved here unchanged because capture behavior assembles it without terminal ownership facts; gesture warnings, declaration parsing (`parseDeclaredKeyGesture`) and the legacy capturable-key contract are pure task semantics. Linear command rounds (`/capture`, `/declare`, `/remove`, `/clear`, `/done`, `/help`, `/cancel`), backslash quoting, literal paste provenance, caret editing, the declaration entry round, observation-required refusal, ambiguous-provenance capture, unavailable-candidate handling, rich action-stage keys (`c`/`d`/`r`/`x`/Enter/F1/Escape) and the distinct Accepted/Cancelled/Interrupted/InputEnded/Unavailable outcomes are all preserved.
- `lib/src/projection_keybind.dart`: environment-agnostic keybind behavior. `KeybindGestureGrammar` owns token validation, catalog rules and cell limits as pure task semantics; `ProjectionKeybind` is the immutable blueprint; `KeybindCellWorkflow` (rich symbol-cell stage: cycling with unused-entry skip, cell growth/removal with region floors and limits, focus movement, paste token application/rejection, duplicate/unset refusal notices) and `KeybindLinearWorkflow` (comma-separated declaration entry) run over decoded surface events. Joined keybind resolves the `+`-joined declaration through the same workflow.
- `lib/src/prompt_surface.dart`: typed projections for the family — `KeyCaptureProjection` (reviewed gestures with provenance facts, armed state, active editing-round state, help, and a sealed `KeyCaptureOccurrence` vocabulary covering arming, capture, cancellation, unavailability, review edits, declaration prompting/resolution/cancellation, submission refusals, not-a-command, editor help/notices and help dismissal) and `KeybindProjection` (ordered cell selections, focus, modifier-region size, help, edge-triggered refusal/rejection notices). No terminal rendering facts (no geometry, glyphs, colours, caret placement or acquisition) appear in the projection types.
- `lib/src/projection_key_capture_surface.dart`: theme-owned session adapters interpreting those projections. `_ProjectionKeypressSessionAdapter` reuses the shared structural spine primitives byte-for-byte with the compatibility implementation; input decoding is contextual — capture decoding while the workflow reads action-stage or armed-candidate input, ordinary single-line decoding while an editing round is active, exactly as the legacy component interpreted the same bytes in context. `_ProjectionKeybindSessionAdapter` owns the rich in-place cell region, transcript help and modal-help coordination, resize observation through the shared runtime, refusal notices below the region, and cursor parking below the region on every terminal outcome; linear keybind delegates to the shared text-input rendering the declaration entry uses. Neither adapter is visible to behavior across the surface seam.
- `lib/src/theme_key_capture_components.dart`: the theme-owned keypress/keybind/joined-keybind prompts now default to the projection implementations. `projectionKeyCaptureSliceEnabled` is the temporary internal comparison hook (absent from the public barrel, same pattern as the TextInput slice); the keybind outcome is rewrapped into the invocation's exact result type because the joined flag selects the payload type at construction.
- `lib/src/key_capture.dart`: the legacy implementation remains as the compatibility seam; its private gesture assembly now shares the behavior library's construction/parsing helpers so both paths cannot drift.

**Verification evidence.**

- New scripted parity evidence: `test/projection_key_capture_slice_test.dart` (20 tests, byte-for-byte outcome-type plus output comparison of projection vs legacy through the public `PlainTheme` structural theme API) covering: linear capture/declare/submit/refusals/remove/clear/not-a-command/help/declaration-help-backout/observation-policy/interruption/paste-literal/armed-Ctrl+C/armed-Escape/EOF; rich capture/empty-submit-refusal/declaration rounds/invalid-declaration/declaration-backout/remove/cancel/interrupt/EOF/help/open-dismiss/Ctrl+T/observation-refusal/unavailable-paste-candidate/F1-candidate; keybind linear comma-separated tokens/joined/invalid/duplicate/help/cancel; keybind rich cell cycling/joined/growth/removal/limits/refusals/duplicate-rejection/paste-accept/paste-reject/help/cancel/interrupt/EOF; screen-reader capture/help/keybind entry/help. All comparisons match byte-for-byte.
- Pre-existing behavioral evidence green through the projection default: `test/theme_key_capture_components_test.dart` (17 tests — outcomes, palette rendering, token order, cancellation/interruption/EOF distinctness, adapter leasing, session sharing, help coordination) and `test/key_capture_test.dart` (41 tests — legacy direct API compatibility seam unchanged).
- Focused projection suites green post-merge: input-decoding, runtime, rendering-session, text-input slice/behavior/transcript/modal-feedback/resize, boolean migration suites — all pass.
- `dart analyze`: no issues. `dart format --set-exit-if-changed lib test`: clean. `dart run tool/check_issue_tracker.dart`: clean. `dart run tool/check_public_api.dart`: positive fixture compiles, all negative compile fixtures rejected — the public composition surface is unchanged (the same `KeyGesture` vocabulary stays public; no prompt-surface, projection or decoding type is exported; no raw byte-level scripting or custom component authoring introduced).

- Full suite: 5876+ tests pass with 4 skips; the single failure — `date_input_windows_cycle_test.dart` (2-minute timeout) — was reproduced on the unmodified main checkout in the base repository, so it is a pre-existing environment/baseline timeout unrelated to this ticket (the same pre-existing failure ticket 01 recorded).

**Limitations.**

- Verification is scripted-input evidence on Windows; native console evidence is not claimed here (native evidence re-establishment is a later gate). The synthetic native capture record path is covered by pre-existing tests (`synthetic native records keep observed provenance`).
- Resize repaint of the rich keybind cell region rides on the shared runtime machinery verified in ticket 04; no keybind-specific scripted resize parity case was added.
- The legacy direct-component seam (`Keypress`/`Keybind` constructed directly) is intentionally still present as the comparison oracle; contraction is a later gate.
- The projection session adapters live inside the legacy `text_input.dart` library during the expand phase because session coordination primitives are `TerminalSession` internals; contraction is a later gate.
