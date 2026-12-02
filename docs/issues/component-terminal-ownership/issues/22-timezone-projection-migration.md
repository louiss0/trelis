# 22: Migrate TimezoneSelect to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 09

**What to build:** Migrate TimezoneSelect to environment-agnostic projection behavior on top of the migrated search/choice seam, preserving canonical timezone identity and candidate/filtering behavior while rendering owns geometry, glyphs, colour and placement.

## Acceptance criteria

- [ ] TimezoneSelect behavior consumes decoded events through the migrated search/choice projection architecture and does not parse raw terminal input or measure/paint terminal rows.
- [ ] Typed projections represent timezone candidate state, search/filter text where applicable, validation, help and submission metadata without terminal ownership facts.
- [ ] Canonical timezone identity, candidate ordering/filtering, defaults, validation recovery, cancellation, interruption, EOF, automatic fallback, screen-reader presentation and acceptance outcomes are preserved.
- [ ] Scripted parity evidence against the legacy implementation is captured before the projection implementation becomes default through public structural themes.
- [ ] Existing timezone suites remain green without weakening assertions, and resize/modal-help coordination use centralized rendering machinery.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
