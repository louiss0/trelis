# 15: Migrate Keypress and Keybind capture to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 01, 04

**What to build:** Migrate Keypress, Keybind and joined-keybind behavior to the projection architecture using the decoded gesture event vocabulary designed in ticket 01.

## Acceptance criteria

- [ ] Capture behavior receives logical gesture events with modifier/key provenance sufficient to reconstruct the component-approved capture contract, without reading raw terminal escape sequences.
- [ ] Typed projections represent capture prompts, captured gestures/sequences, validation, help and submission metadata without terminal rendering facts.
- [ ] Keypress, keybind sequence termination, cancellation, interruption, EOF, literal/help command interactions and outcome types are preserved.
- [ ] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [ ] The design remains internal: public custom component authoring and raw byte-level scripting are not introduced.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
