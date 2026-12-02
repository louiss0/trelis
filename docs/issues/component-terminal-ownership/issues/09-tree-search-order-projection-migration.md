# 09: Migrate tree, ordering, search and autocomplete prompts to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: claimed
Blocked by: 08

**What to build:** Migrate TreeSelect, SortableSelect, SearchSelect and Autocomplete to projection behavior, including asynchronous suggestion/search state and source-stable references.

## Acceptance criteria

- [ ] Tree disclosure/navigation, ordering operations, asynchronous query/result state, candidate acceptance, source-stable references and rejection evidence are represented in typed immutable projections.
- [ ] Behavior does not parse terminal-specific bytes, observe output-profile facts, measure rows, or coordinate terminal ownership; asynchronous behavior remains component workflow semantics.
- [ ] Autocomplete/query results preserve provenance, literal-entry handling, response-local versus source-stable reference semantics, validation, cancellation, interruption, EOF and help behavior.
- [ ] Scripted parity evidence is captured before default-on migration through public structural themes.
- [ ] Existing async-search/tree-order suites and public theme tests remain green, with additional transcript evidence where the legacy suites only assert terminal bytes.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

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
