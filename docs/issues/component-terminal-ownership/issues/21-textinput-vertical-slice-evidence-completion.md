# 21: Complete TextInput vertical-slice migration evidence

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 01, 04, 20

**What to build:** Close the remaining TextInput vertical-slice evidence gaps using the completed event/runtime and centralized rendering machinery. This ticket is evidence completion, not a redesign of the already default projection implementation.

## Acceptance criteria

- [ ] Explicit automatic-mode evidence proves rich-capable behavior and linear fallback behavior through declarative recipes at the public structural-theme seam.
- [ ] Projection-specific fragmented input evidence proves terminal sequence fragmentation and Unicode/code-point fragmentation are decoded and resegmented correctly before behavior observes events.
- [ ] Input failure propagation, writer failure during resize repaint, fallback polling, and restoration/cleanup behavior are covered for the projection path.
- [ ] Modal-help evidence includes linear and rich coordination, alternate-screen behavior where applicable, direct deferred-feedback ordering assertions, dismissal, abort, EOF, interruption and acquisition/restoration cleanup.
- [ ] Cancellation, interruption, EOF, unavailability and acceptance outcomes are distinctly covered across the interaction forms the spec makes contractual.
- [ ] Evidence uses declarative public recipes wherever economically possible; any remaining internal prompt-surface or legacy-oracle tests are explicitly labelled supplemental or temporary migration evidence.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
