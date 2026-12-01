# 07: Migrate Confirm, Checkbox and Toggle to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04

**What to build:** Migrate the boolean family to immutable projection behavior with typed state projections and shared rendering interpretation.

## Acceptance criteria

- [ ] Confirm, Checkbox and Toggle behavior consumes logical decoded events and submits boolean-family projections rather than reading raw keys or writing terminal output.
- [ ] Initial values, affirmative/negative entry, toggling, validation or locked behavior where applicable, help, cancellation, interruption, EOF, automatic fallback and screen-reader presentation are preserved.
- [ ] Rich, linear and screen-reader presentations derive from the same behavior state and are interpreted by theme-owned rendering.
- [ ] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [ ] Transcript or externally reviewable evidence distinguishes opening, meaningful state changes, submission attempts, validation/help, cancellation, interruption and input end.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
