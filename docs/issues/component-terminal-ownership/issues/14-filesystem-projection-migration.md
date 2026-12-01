# 14: Migrate path entry and filesystem browsing to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 08

**What to build:** Migrate PathInput, FilePicker and DirectoryPicker to immutable projection behaviors, including browsing/list state and path completion semantics.

## Acceptance criteria

- [ ] Filesystem behavior consumes decoded logical navigation/editing events and emits typed projections for path draft, completion candidates, browsing state, validation, help and submission metadata.
- [ ] Behavior remains responsible for path semantics and validation but not for row measurement, terminal width, glyphs, colour, geometry, acquisition or restoration.
- [ ] File versus directory target rules, hidden/path completion behavior, initial values, validation recovery, cancellation, interruption, EOF and help are preserved.
- [ ] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [ ] Filesystem migration and path-length-dependent wrap tests pass at short and long workspace path lengths.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
