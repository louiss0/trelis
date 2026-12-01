# 08: Migrate Select, Radio and MultiSelect to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 07

**What to build:** Migrate single-choice and multi-choice families to projection behavior, using immutable choice declarations and typed navigation/selection projections.

## Acceptance criteria

- [ ] Select, Radio and MultiSelect behavior consumes decoded vertical/horizontal/editing/help events and submits family-specific projections; behavior does not measure or paint terminal rows.
- [ ] Locked/unavailable choices, defaults, minimum/maximum selection, search or filtering semantics owned by these components, instructions, supplementary help, validation, cancellation, interruption, EOF and acceptance outcomes are preserved.
- [ ] Rich, linear, automatic and screen-reader presentations come from the same behavior state, with glyphs, width, narrow-terminal scrolling, colour and placement left to rendering machinery.
- [ ] Scripted parity evidence against legacy output is captured before default-on migration; the public structural-theme path then defaults to projections.
- [ ] Resize and modal-help coordination are demonstrated through centralized rendering machinery.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
