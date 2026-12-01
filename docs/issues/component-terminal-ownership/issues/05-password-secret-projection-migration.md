# 05: Migrate Password and secret entry to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04

**What to build:** Migrate the Password/secret-entry family to immutable environment-agnostic behavior using decoded prompt events and typed projections, preserving masking, protected draft metadata, validation, help, paste and outcome semantics.

## Acceptance criteria

- [ ] Password behavior is immutable blueprint logic that consumes prompt events and submits secret-specific projections; it does not parse raw escape sequences or know output-profile/terminal ownership facts.
- [ ] Raw private values, undisclosed length/caret metadata, paste provenance and validation canaries remain outside presentation output and transcript history except where the component contract intentionally discloses them.
- [ ] Rich, linear, automatic and screen-reader behavior preserve acceptance, validation recovery, cancellation, interruption, EOF, unavailable outcomes, literal/command-aware entry, help, supplementary help, modal feedback ordering, and restoration.
- [ ] Scripted byte-for-byte or semantically reviewed parity evidence against the legacy implementation is recorded before the projection implementation becomes the default internal path.
- [ ] The theme-level Password path is default-on through the public structural theme API after parity, with focused transcript evidence for opening, current view shape permitted for secrets, submissions, validation, help, cancellation, interruption and input end.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
