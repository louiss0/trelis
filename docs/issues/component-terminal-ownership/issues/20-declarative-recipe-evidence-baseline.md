# 20: Establish declarative recipe, custom adapter and transcript evidence baseline

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: None

**What to build:** Move migration evidence toward the spec's primary public composition seam: declarative native, scripted and custom I/O recipes consumed through public structural themes. Resolve how transcript evidence is observed, extend compile evidence for recipe/adapter use, and close custom adapter contract evidence gaps without deleting compatibility yet.

## Acceptance criteria

- [x] Public behavior and projection tests use `IoRecipe.scripted` or `IoRecipe.custom` rather than concrete `TerminalEnvironment` composition except where a test intentionally exercises the temporary compatibility recipe seam.
- [x] External positive compile coverage uses native and custom recipes plus `IoAdapter`, output-profile, ownership-identity, resize-observer, resize observation and lease types as intentional public API.
- [x] Negative compile coverage rejects prompt surfaces, prompt input events, presentation projections, projection implementation/session-adapter names and other internal machinery; the legacy-component inventory comment accurately describes its count.
- [x] The transcript evidence seam is decided explicitly: either a deliberate public observation mechanism exists and is compile/behavior tested, or transcript types are internal-only and the barrel/documentation are adjusted accordingly.
- [x] Public custom-recipe evidence covers fresh factory invocation, output profile contribution, ownership identity conflict and sequential reuse, resize observation, acquisition failure, restoration failure, unavailable outcomes, close-input ownership, environment observations and balanced lease restoration.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/20-recipe-evidence`, verified at
the merge-commit revision `7cb0c02` (which merges the then-current integration
tip `eab5d62`, including ticket 01's prompt event vocabulary/runtime work)
plus one final tracker/compile-inventory commit on top. Environment: Windows
x64, Dart SDK 3.13.2 stable, redirected (non-terminal) shell output.

**Declarative recipe migration.** Every test file that imports only the public
barrel now composes themes through `IoRecipe.scripted` or `IoRecipe.custom`:
`test/public_theme_instance_test.dart` (19 construction sites),
`test/projection_text_input_slice_test.dart` (16 sites), the 15 structural
theme factory tests, `test/choice_row_spacing_test.dart`,
`test/public_multiline_input_test.dart` and `test/native_theme_colors_test.dart`.
`IoRecipe` occurs where `TerminalEnvironment` composition did before; the one
intentional exception is the explicit compatibility test `compatibility seam: a
concrete environment is accepted as its own recipe` in
`test/io_recipe_test.dart`, which covers the temporary environment-as-recipe
seam. `test/native_theme_colors_test.dart` still calls the exported static
`TerminalEnvironment.nativeProfile` helper to construct observed-native
profiles; that is profile construction, not composition, and remains public
API until contraction. Internal tests importing
`package:trelis/src/testing/compat_api.dart` or other `src` libraries (the
adaptive matrices, `theme_*_components_test.dart`, session tests) are
internal-seam evidence and were intentionally not migrated; the projection
transcript/resize/modal-feedback tests never used concrete environment
composition (they drive the internal session seam) and are unchanged.

**Compile evidence.** The positive external fixture now constructs
`IoRecipe.native` (both outputs), `IoRecipe.custom` with and without
`closeInput`, composes themes through every recipe variant, and implements
`IoAdapter` with all three optional interfaces plus `TerminalResizeObserver`
and `TerminalLease` from outside the package. The negative inventory rejects
the projection machinery (`PromptSurface`, `PromptSurfaceInteraction`,
`PromptSurfaceKey`, the `PromptInputEvent` family including ticket 01's
`PromptGestureEvent`/`PromptKeyModifier`/`PromptGestureProvenance`,
`PresentationProjection`, `TextInputProjection`, `TextInputSubmission`,
`ProjectionTextInput`, `ProjectionTextInputSessionAdapter`,
`promptProjectionTextInputWithSession`, `PromptInputDecoding`,
`ProjectionSessionRuntime`, `ProjectionInteractionResolution`,
`ProjectionResizeObservation`) and the now-internal transcript types. The
legacy-component comment now correctly states 33 interactive plus 4 feedback
classes (37 total), explaining why `joinedKeybind` adds no 34th class.
`dart run tool/check_public_api.dart` passes: positive fixture compiles and
all 107 negative cases reject with the expected diagnostics.

**Transcript seam decision.** Transcript types are internal-only. No public
composition mechanism could attach a recorder (the barrel exported
`TextInputTranscript` and friends, but no public seam could ever feed one),
so `TextInputTranscript`, `TextInputPresentationEvent`,
`TextInputPresentationEventKind` and `TextInputCurrentView` were removed from
the public barrel; the barrel comment and
`docs/internal-component-compatibility.md` now record that transcript
recording is supplemental internal migration evidence observed through the
contributor-only `ScriptedInput` seam, matching spec testing decisions.
Negative compile coverage proves the types are unreachable externally.
Choosing this option means no public transcription observation API was added;
if a future gate wants public transcript evidence it must design that
mechanism deliberately.

**Custom adapter contract evidence** (`test/io_recipe_test.dart`, all through
`IoRecipe.custom` and public themes): fresh factory invocation per theme
owner; output-profile and resize-observation contribution with balanced
acquire/restore counts; ownership-identity conflict (overlap refused as
`Unavailable` naming the active theme owner, with zero acquisitions on the
rejected owner) and sequential reuse after release; acquisition failure
propagating to the caller with empty output and no restore; acquisition
failure closing caller-owned input exactly once; restoration failure surfacing
as `TerminalSessionCleanupException` while lease restoration stays balanced;
close-input ownership transferring at most once across sequential prompts;
explicit rich on a non-capable adapter producing `Unavailable` with empty
output and balanced leases; adapter environment observations hard-restricting
colour (`NO_COLOR` strips colour sequences that an unrestricted run emits).
One behavioral fact recorded rather than redesigned: a restoration failure
after a committed answer reaches the caller as a thrown
`TerminalSessionCleanupException` (the per-prompt lease restoration failure
becomes the primary error and the outer period cleanup fails again), not as a
surviving answer with a quiet cleanup failure — that survival shape only
applies when restoration fails exclusively in the outer period release.

**Verification results.**

- `dart analyze`: no issues (whole repository, post-merge).
- `dart format --set-exit-if-changed` over lib/test/tool/fixture: clean.
- Focused tests (25 files: the migrated public-seam files, io_recipe,
  projection behavior/slice/transcript/resize/modal-feedback): all passed.
- Full `dart test`: 5,783 passed, 4 explicit platform skips, 4 failures, all
  four being `TimeoutException`s in files this ticket did not touch
  (`cron_large_step_test`, `date_input_native_test`,
  `date_input_windows_cycle_test`, `feedback_native_test`). Re-running those
  files serially in isolation passes three of them;
  `cron_large_step_test` times out identically on the clean integration tip
  `eab5d62` in this environment, so it is a pre-existing
  environment/performance limitation (heavy arithmetic test timing out on
  this machine), not a regression. The native tests are sensitive to this
  shell's redirected, non-terminal output.
- `dart run tool/check_public_api.dart`: positive fixture ok; 107 negative
  cases all rejected (run serially, after the test suite).
- `dart run tool/check_issue_tracker.dart`: clean.

**Evidence limitations.** Native console behavior was not exercised in this
environment (no PTY/interactive terminal); native evidence remains the CI
harnesses'. The full-suite timeouts above mean the 5,783/4/4 result is not a
clean zero-failure run in this environment, though every failure is
demonstrably independent of this ticket's changes. The transcript decision
records the status quo as internal-only rather than adding a public
observation mechanism. No component family migration, native consolidation,
or legacy contraction was attempted, per scope.
