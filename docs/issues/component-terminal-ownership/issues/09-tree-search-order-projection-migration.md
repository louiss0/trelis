# 09: Migrate tree, ordering, search and autocomplete prompts to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 08

**What to build:** Migrate TreeSelect, SortableSelect, SearchSelect and Autocomplete to projection behavior, including asynchronous suggestion/search state and source-stable references.

## Acceptance criteria

- [x] Tree disclosure/navigation, ordering operations, asynchronous query/result state, candidate acceptance, source-stable references and rejection evidence are represented in typed immutable projections.
- [x] Behavior does not parse terminal-specific bytes, observe output-profile facts, measure rows, or coordinate terminal ownership; asynchronous behavior remains component workflow semantics.
- [x] Autocomplete/query results preserve provenance, literal-entry handling, response-local versus source-stable reference semantics, validation, cancellation, interruption, EOF and help behavior.
- [x] Scripted parity evidence is captured before default-on migration through public structural themes.
- [x] Existing async-search/tree-order suites and public theme tests remain green, with additional transcript evidence where the legacy suites only assert terminal bytes.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Progress notes (work in progress, not yet resolved)

Implementation landed on branch component-ownership/09-tree-search-order-projection-migration:

- lib/src/projection_tree_search.dart: environment-agnostic ProjectionTreeSelect,
  ProjectionSortableSelect, ProjectionSearchSelect and ProjectionAutocomplete
  behavior consuming decoded PromptInputEvents and submitting immutable typed
  projections; no terminal bytes, geometry, colour, measurement or ownership.
- lib/src/prompt_surface.dart: ProjectionLineTone/Event/Occurrence, tree, order
  and query projection types including QueryProjection.commitsInput evidence.
- lib/src/projection_tree_search_surface.dart: session adapters implementing
  PromptSurface plus promptProjectionTreeSelectWithSession,
  promptProjectionOrderWithSession, promptProjectionSearchWithSession and
  promptProjectionAutocompleteWithSession entry points.
- lib/src/theme_tree_search_components.dart: projectionTreeSearchSliceEnabled
  gates the default-on migration through public structural themes.
- test/projection_tree_search_slice_test.dart: 56 scripted byte-exact parity
  scenarios (legacy vs projection) across all four families in linear and rich
  interaction, all passing.
- Verification at commit d222fd8 (post-merge with integration tip 0eae810):
  dart analyze lib clean; projection_tree_search_slice_test (56), theme_tree_
  search_components_test (15), tree_order_migration_test, async_search_
  migration_test, tree_select_test, sortable_select_test, search_select_test,
  autocomplete_test, timezone_select_test and ascii_theme_acceptance_matrix_test
  all pass (218 tests in the combined run).

Remaining before resolution: dedicated behavior, transcript, modal-feedback and
resize test suites modeled on ticket 08 (projection_choice_*); timezone-select
entry-point wiring review if ticket 22 expects projection routing through the
same seam; Answer evidence record.

## Answer

Implemented on branch `component-ownership/09-tree-search-order-projection`: implementation commit `30bc5b7`, evidence and parity-fix commit `204d820`, and merge commit `661e3e4` integrating the current integration tip `df99b08` (which carries the ticket-10 formatted-text resolution; the earlier intermediate merge `d222fd8` integrated tip `0eae810`). The merge applied cleanly with no conflicts. Verified on Windows x64 with Dart SDK 3.13.2. Post-merge verification: `dart format --output=none --set-exit-if-changed lib test` clean across 429 files, `dart analyze lib` and `dart analyze` of the five new evidence suites with no issues, `dart run tool/check_issue_tracker.dart` clean, and `dart run tool/check_public_api.dart` passing (the public barrel surface is unchanged; `lib/trelis.dart` untouched and projection machinery remains internal). The full repository suite was run post-merge and is green at 6,379/6,379 tests passed (4 skipped, no failures). The first run exposed exactly one failure in `test/projection_runtime_test.dart` that was demonstrated to pre-exist at the integration tip itself (reproduced on a clean checkout of `df99b08`) and is unrelated to this migration; the test correction is described below and the final full-suite run after it passed completely.

**What was built.**

- `lib/src/prompt_surface.dart`: the tree/order/query projection vocabulary. Immutable typed projections carry semantic state only: tree disclosure, focus and source-stable node references; order item positions, pick-up and lock state; query text, results phase, response-local versus source-stable candidate references, invalid-identity evidence, focus, paging, editable entry with caret/length/paste provenance, redraw facts, occurrence tone, modal and transcript help, and submission evidence including `QueryProjection.commitsInput`. No geometry, glyph, colour, terminal-byte or placement facts.
- `lib/src/projection_tree_search.dart`: `ProjectionTreeSelect`, `ProjectionSortableSelect`, `ProjectionSearchSelect` and `ProjectionAutocomplete` environment-agnostic behavior over decoded `PromptInputEvent`s. Tree behavior owns disclosure/navigation, reference validation and acceptance; order behavior owns reordering, locking and completion; the query behaviors own asynchronous request/response state, stale-response discarding, query editing across the query/results stages, candidate acceptance with provenance, literal-entry handling, validation, rejection evidence, paging, cancellation, interruption, EOF and exact `/help`/`/cancel` command semantics. The behaviors import no terminal, session, geometry, colour, measurement, acquisition or cleanup machinery.
- `lib/src/projection_tree_search_surface.dart`: session adapters interpreting projections through theme-owned rendering, plus `promptProjectionTreeSelectWithSession`, `promptProjectionOrderWithSession`, `promptProjectionSearchWithSession` and `promptProjectionAutocompleteWithSession` entry points resolving rich/linear/automatic/screen-reader interaction at the session seam and recording opened/current-view/submission/validation/help/cancelled/interrupted/input-ended transcript evidence.
- `lib/src/theme_tree_search_components.dart`: the public structural themes route through the projection implementations behind the internal migrate-phase switch `projectionTreeSearchSliceEnabled` (default true). The legacy components remain available to the slice oracle and for migration compatibility.

**Public-behavior verification.** `test/projection_tree_search_slice_test.dart` runs 56 scripted byte-exact parity scenarios through public structural themes composed with scripted I/O recipes, comparing outcome type, accepted value and exact output bytes between the projection and legacy implementations across all four families in linear and rich interaction. `test/projection_tree_search_behavior_test.dart` (14 tests) proves the internal behaviors consume decoded events without terminal facts, including linear order rounds retaining rejected text as the next round's initial entry, tree reference numbering where `/choose 3` selects the child rather than the branch, and the autocomplete `/submit` flow. `test/projection_tree_search_transcript_test.dart` (6 tests) distinguishes opening, current-view replacement, submission attempts with source-stable references (recorded for tree submissions), response-local autocomplete acceptance without a reference, literal paste provenance, validation retries, help, cancellation, interruption and input end. `test/projection_tree_search_modal_feedback_test.dart` (10 tests) proves legacy-order linear deferred feedback around modal help, modal abort on EOF and interruption, and rich feedback coexistence repaint ordering. `test/projection_tree_search_resize_test.dart` (7 tests) proves byte-parity rich resize repaint for tree, order and search, invalid/unchanged-observation suppression, fallback polling, writer-failure propagation and observation cancellation on prompt exit. `test/projection_tree_search_edge_test.dart` byte-compares screen-reader interaction, narrow linear and rich output, representative enclosed/heading structural grammars, synchronous-callback initial-request parity and asynchronous non-sync Future timing parity across all four families (59 generated scenarios).

**Parity bugs found by the evidence and fixed in `204d820`.**

1. Linear search never fired the initial request before the first emit; the projection now requests the initial query exactly when the legacy component does (`lib/src/projection_tree_search.dart`).
2. Rich resize repaint for the query families repainted the entire results frame, but legacy `SearchSelect`/`Autocomplete` repaint only the editable row on resize and never observe the frame; the adapter now splits `_repaintRich` (resize: editor-only repaint, byte-parity with legacy) from `_repaintFrameAndEditor` (full frame repaint on modal dismissal) in `lib/src/projection_tree_search_surface.dart`.
3. The query entry-point wrapper destroyed synchronous-search `FutureOr` timing through an async closure, reordering the initial results paint relative to legacy; the wrapper now preserves synchronous conversion, pinned by the synchronous-callback and asynchronous Future timing parity cases in the edge suite.

**Pre-existing integration-tip failure fixed along the way.** The full-suite run exposed one failure in `test/projection_runtime_test.dart` (`unused keys must not drop validation`) that reproduces on a clean checkout of integration tip `df99b08` and therefore predates this branch. Investigation showed the ticket-10 validation-as-event semantics are correct -- legacy rich TextInput writes the validation message exactly once as a transcript line and never rewrites it in repainted frames, verified by direct scripted experiment against the legacy component -- while the test still encoded the pre-ticket-10 state-based expectation. The test was updated to assert the event semantics (validation written exactly once; unused keys neither edit nor re-write it). No library code was changed for this fix.

**Ticket 22 handoff notes (timezone routing).** `TimezoneSelect` (`lib/src/timezone_select.dart`) is a thin wrapper over the legacy `SearchSelect._timezone` path (kind `'TimezoneSelect'`, `_matches` closure, canonical IANA identity via `_canonicalZone`, tzdata2025c snapshot, no offsets). Routing: `ThemeFormattedPrompt.timezone` in `lib/src/theme_formatted_components.dart` (around line 884) constructs `TimezoneSelect` directly and calls `.prompt(session:)`; it does not route through the projection seam or `projectionTreeSearchSliceEnabled`. Ticket 22 will need its own entry-point wiring analogous to `promptProjectionSearchWithSession` with `component: 'TimezoneSelect'`; note `ProjectionSearchSelect` already carries `_domainHelp` for `'TimezoneSelect'`.

**Evidence limitations.** Evidence is deterministic scripted public-theme evidence on Windows, not native-console or PTY interaction evidence; native ownership re-establishment remains a later migration gate. Byte parity is representative rather than an exhaustive proof of every width, colour, glyph, help, resize and structural permutation, although narrow output, screen-reader interaction and representative structural grammars are byte-compared in the edge suite. Rich modal-help presentation for the query families is verified through ordering and coordination assertions rather than byte comparison: the centralized session modal machinery paints help through the alternate screen when declared and breaks help rows line-wise, where the legacy results-stage help painted inline prose -- a paint-level difference in the modal path only, with dismissal and feedback ordering preserved. The query-family resize repaint intentionally repaints only the editable row because that is what the legacy components do; full-frame resize repaint for those families is a possible later improvement, not part of parity. Direct legacy `TreeSelect`, `SortableSelect`, `SearchSelect` and `Autocomplete` classes remain in the compatibility seam during the migration phase; the default-on claim is for the public structural-theme path required by this ticket.
