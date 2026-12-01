# 02: Create the output-only feedback projection surface

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: None

**What to build:** Introduce the internal output-only feedback role surface and typed immutable feedback projections required by the spec. The surface must not expose prompt input, environment facts, output-profile facts, acquisition, restoration, ownership identity, or cleanup controls.

## Acceptance criteria

- [ ] An internal feedback surface exists beside the prompt surface and exposes only output projection submission plus lifecycle completion semantics needed by feedback behavior.
- [ ] Feedback projections carry semantic state (message, kind/status, progress, spinner frame/task state) rather than pre-rendered terminal strings, glyphs, colours, geometry, or output-profile facts.
- [ ] Theme-owned rendering interprets the projections using structure, palette, output profile, geometry, live-region and modal-help state.
- [ ] Negative compile coverage or equivalent internal API checks ensure the feedback surface and projection types are not exported from the public barrel.
- [ ] Focused tests prove the surface cannot read prompt input and preserves feedback occurrence ordering.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
