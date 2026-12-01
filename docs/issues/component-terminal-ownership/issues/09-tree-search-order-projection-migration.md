# 09: Migrate tree, ordering, search and autocomplete prompts to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 08

**What to build:** Migrate TreeSelect, SortableSelect, SearchSelect and Autocomplete to projection behavior, including asynchronous suggestion/search state and source-stable references.

## Acceptance criteria

- [ ] Tree disclosure/navigation, ordering operations, asynchronous query/result state, candidate acceptance, source-stable references and rejection evidence are represented in typed immutable projections.
- [ ] Behavior does not parse terminal-specific bytes, observe output-profile facts, measure rows, or coordinate terminal ownership; asynchronous behavior remains component workflow semantics.
- [ ] Autocomplete/query results preserve provenance, literal-entry handling, response-local versus source-stable reference semantics, validation, cancellation, interruption, EOF and help behavior.
- [ ] Scripted parity evidence is captured before default-on migration through public structural themes.
- [ ] Existing async-search/tree-order suites and public theme tests remain green, with additional transcript evidence where the legacy suites only assert terminal bytes.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
