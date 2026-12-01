# 16: Migrate feedback components to output-only projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 02, 04

**What to build:** Migrate Text, Progress, Spinner and MultiSpinner onto the output-only feedback projection surface, preserving coordinated live regions and lifecycle behavior.

## Acceptance criteria

- [ ] Feedback behavior submits typed semantic projections through the output-only surface and cannot consume prompt input or observe acquisition/restoration/ownership facts.
- [ ] Environment detection, capability detection, glyph/colour selection, measurement, geometry and terminal writes are removed from feedback behavior and interpreted by theme-owned rendering/session machinery.
- [ ] One-shot text, progress, spinner and multi-spinner cadence/lifecycle semantics, independent live-region updates, retirement, completion outcomes and cleanup ordering are preserved.
- [ ] Coexistence with prompts, modal-help deferral/restoration ordering, writer failure propagation, active-period retirement and repeated feedback lifecycles are covered through public structural-theme tests.
- [ ] Scripted parity or semantically reviewed output evidence is captured before the projection implementation becomes the default public path.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
