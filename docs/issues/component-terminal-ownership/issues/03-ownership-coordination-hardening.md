# 03: Harden ownership coordination and environment lifecycle

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: None

**What to build:** Close ownership gaps in the existing I/O environment and theme session without changing the public recipe boundary. Coordinate or conservatively refuse unidentifiable overlapping environments, audit acquisition/restoration balance, and prepare native ownership consolidation while retaining compatibility.

## Acceptance criteria

- [x] Unidentifiable adapters/environments cannot silently corrupt a shared terminal: overlapping active use is coordinated or refused predictably, with an understandable unavailable outcome or error.
- [x] Identifiable ownership conflicts retain existing predictable behavior; ownership identity contributions from scripted and custom adapters remain covered.
- [x] Acquisition/restoration leases are balanced for success, cancellation, interruption, EOF, validation recovery, acquisition failure, restoration failure, writer failure, and repeated active periods.
- [x] Native, scripted, and custom environment lifecycle behavior is documented in tests at the public theme seam where economically possible.
- [x] No low-level native fact overrides are added to the narrow native recipe.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/03-ownership-hardening` (work commit `6d894b8`, merge commit `fc8fd4f` integrating integration tip `eab5d62`), verified on Windows x64 with Dart SDK 3.13.2.

**What was built.**

- `lib/src/theme_session.dart`: cross-theme ownership now handles nullable ownership identity conservatively. A null identity is not treated as proof of a distinct terminal: an unidentifiable environment is refused before acquisition whenever any other theme owner is active, and an identifiable environment is refused while an unidentifiable owner is active. Identical identities retain the existing `This terminal already has an active theme owner.` conflict, while distinct identities may overlap. Ownership release is queued through the same serialization turn as claims, so a start racing cleanup observes restoration order rather than reusing a partially released owner.
- `lib/src/terminal_io.dart`: the adapter contract now documents acquisition as one owned input scope rather than one isolated prompt invocation, and documents the conservative refusal semantics for adapters that cannot contribute ownership identity.
- Lease compatibility is retained rather than contracted in this ticket: a theme active-period lease and the legacy per-prompt lease may both be acquired, and the audit expects both to be restored exactly once. Native ownership consolidation remains ticket 17 scope.
- `test/io_recipe_test.dart` now documents the behavior at the public `PlainTheme`/`IoRecipe` seam for scripted and custom environments: unidentifiable overlap is refused before acquisition or output, cross-direction identified/unidentifiable overlap is refused, same-identity conflicts remain predictable, distinct identities can overlap, acquisition failure does not retain ownership or a lease, outer restoration failure is recorded in `cleanupFailures` without erasing a committed answer, feedback plus a prompt share one active period, and leases balance for acceptance, cancellation, interruption, EOF, validation recovery, and repeated use after failure.
- `test/theme_session_cleanup_test.dart` now covers the internal owner cleanup seam for the unidentifiable-overlap refusal. Existing public writer-failure and repeated-active-period evidence remains in force; the focused verification included `theme_text_input_tracer_test.dart` cases for sequential periods, output failure, cleanup failure, and recovery after callback failure.

**Verification evidence.**

- Focused public-behavior run after the integration merge: `dart test test/io_recipe_test.dart test/theme_session_cleanup_test.dart test/theme_session_coordinated_feedback_test.dart test/theme_key_capture_components_test.dart test/theme_text_input_tracer_test.dart test/slider_test.dart test/projection_input_decoding_test.dart test/projection_runtime_test.dart` — 110/110 tests passed.
- `dart analyze` — no issues found.
- `dart format --output=none --set-exit-if-changed lib test tool` — 351 files checked, 0 changed.
- `dart run tool/check_public_api.dart` — positive fixture accepted; all negative internal/API-boundary cases rejected.
- `dart run tool/check_issue_tracker.dart` — 224 Git-backed tracker files checked; no legacy local tracker remains.
- Full suite after the integration merge: `dart test` — 5,786 tests passed, 4 skipped, 1 failed. The only failure was `test\date_input_windows_cycle_test.dart: Windows Buddhist calendar agrees across a 400-year month cycle`, a two-minute timeout in the pre-existing Windows calendar invariant evidence also identified as a baseline timeout in ticket 01's resolved evidence; no ownership or theme-lifecycle regression appeared in the full run.

**Limitations.**

- Verification is Windows scripted/custom-adapter evidence at the public theme seam plus existing native coverage in the full suite; no new platform-specific native console probe was added for this ticket.
- Native ownership consolidation was intentionally not implemented here; it remains ticket 17. The current nested active-period/prompt lease behavior is compatibility evidence, not a final ownership topology.
- The conservative rule can refuse overlap between two unidentifiable environments that are in fact distinct terminals. That false refusal is deliberate because the seam cannot prove they are distinct.
- No low-level native fact override was added to `IoRecipe.native`; its narrow surface is unchanged.
