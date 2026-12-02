# 13: Migrate CronInput to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 04

**What to build:** Migrate cron entry, preview and review workflow to projection behavior while preserving the field-cell model and command-aware editing semantics.

## Acceptance criteria

- [x] Cron behavior consumes decoded logical events and submits typed projections for field-cell editing, preview, review, validation, help and submission state.
- [x] Raw escape-sequence parsing is removed from component behavior; fragmented text and paste are resegmented or rejected according to the existing field-cell contract.
- [x] Unix/profile variants, preview/review transitions, validation recovery, literal entry, cancellation, interruption, EOF and acceptance semantics are preserved.
- [x] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [x] Existing cron field-cell, workflow migration and linear parity tests remain green, with renderer ownership demonstrated for measurement, placement, colour and geometry.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/13-cron-projection`. The implementation commit is `9eb4014` (`Migrate CronInput to projection behavior`), followed by merge commit `7a9c73f` integrating the requested integration commit `b47ef85`; the tracker/test-evidence update is committed after those revisions. Environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**What was built.**

- `lib/src/cron_domain.dart` now owns the cron domain vocabulary and matching-preview implementation (`CronProfile`, `CronExpression`, `CronPreviewConfig`, preview status/result and validation/preview helpers). `lib/src/text_input.dart` re-exports the same public types, so the public barrel contract is unchanged while `lib/src/cron_input.dart` remains the legacy comparison implementation during the migration gate.
- `lib/src/prompt_surface.dart` carries the typed cron seam: `CronProjection` covers field-cell entry, line entry, review, validation, modal and transcript help, opening guidance, preview reports, submission evidence and preview input ownership; `CronCellPresentation` carries only schema facts presentation needs. `PromptInputOwnershipEvent` carries renderer-owned transport-emission timing evidence so asynchronous queues cannot confuse pre-preview typeahead with input truly emitted while a preview owns input.
- `lib/src/projection_cron_input.dart` is the environment-agnostic behavior. It consumes only decoded `PromptInputEvent`s and implements unix/quartz field-cell entry, linear command-aware entry, literal/backslash command quoting, paste provenance and grapheme resegmentation, validation recovery, review `/preview`/`/edit`/`/submit`, rich Edit/Preview/Submit actions, bounded preview execution, cancellation, interruption, EOF and acceptance. Preview completion rides the single behavior event queue as a sentinel; pre-existing typeahead and EOF remain ordered for the resuming editor, while input emitted during preview ownership follows the linear `/cancel` or rich Escape/Ctrl+C preview contract.
- `lib/src/projection_cron_input_surface.dart` is the renderer-owned adapter. It owns decoding through `decodePromptInputKey`, terminal acquisition coordination through `ProjectionSessionRuntime`, cell-row measurement/layout/windowing, caret placement, narrow-terminal fitting, colour application, cursor movement, live-region repainting, modal help, resize registration and Enter line endings. Its input arbitration records whether each transport emission occurred after preview ownership began; pre-ownership typeahead is held undecoded until ownership ends, and end-of-input cannot overtake that typeahead.
- `lib/src/theme_formatted_components.dart` routes the formatted cron facade through `promptProjectionCronInputWithSession` by default behind the internal migration switch `projectionCronInputSliceEnabled`; setting the switch false selects the legacy oracle used by the parity evidence.

**Public-behavior verification.** `test/projection_cron_input_slice_test.dart` composes the public `PlainTheme` structural theme with the public `IoRecipe.scripted` boundary and compares projection-on versus projection-off output byte-for-byte. The only internal import is the temporary migration gate needed to select the legacy oracle. The 19/19 slice tests pass and cover linear, rich and screen-reader interaction; unix and quartz profiles; direct acceptance; validation recovery; `/help`; `/cancel`; interruption; EOF before and during review; editing keys; modal help open/dismissal; rich cell entry; paste distribution; review `/preview`, `/edit` and `/submit`; active streaming preview cancellation and interruption; narrow geometry; colour-capable output; and the exact echo/order of typeahead submitted around a completed preview.

Post-merge focused verification also passed: the cron projection slice plus legacy cron domain/workflow/linear-parity/interaction-conformance/field-cell suites and the merged boolean/text projection slice suites (193/193, including the 19 cron slice tests). `dart analyze` reports no issues. `dart format` over `lib` and the changed test is clean. `git diff --check` is clean. `dart run tool/check_public_api.dart` passes its positive fixture and negative hidden-symbol inventory, confirming that moving the cron domain implementation did not expose legacy or projection internals publicly.

**Evidence limitations.** This is deterministic scripted/public-recipe evidence on Windows, not native console or PTY evidence; native re-establishment remains a later migration gate. Cron-specific resize evidence relies on the shared rendering-session ownership and the narrow/geometry parity cases here rather than a new cron-only live-resize script. The full repository test suite was not run; the focused cron and integration-touching projection suites above were the ticket verification scope. The legacy implementation remains intentionally available behind the internal migration switch as the parity oracle, not as public API.
