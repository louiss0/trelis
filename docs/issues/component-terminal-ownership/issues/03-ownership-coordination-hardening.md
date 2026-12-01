# 03: Harden ownership coordination and environment lifecycle

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: None

**What to build:** Close ownership gaps in the existing I/O environment and theme session without changing the public recipe boundary. Coordinate or conservatively refuse unidentifiable overlapping environments, audit acquisition/restoration balance, and prepare native ownership consolidation while retaining compatibility.

## Acceptance criteria

- [ ] Unidentifiable adapters/environments cannot silently corrupt a shared terminal: overlapping active use is coordinated or refused predictably, with an understandable unavailable outcome or error.
- [ ] Identifiable ownership conflicts retain existing predictable behavior; ownership identity contributions from scripted and custom adapters remain covered.
- [ ] Acquisition/restoration leases are balanced for success, cancellation, interruption, EOF, validation recovery, acquisition failure, restoration failure, writer failure, and repeated active periods.
- [ ] Native, scripted, and custom environment lifecycle behavior is documented in tests at the public theme seam where economically possible.
- [ ] No low-level native fact overrides are added to the narrow native recipe.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
