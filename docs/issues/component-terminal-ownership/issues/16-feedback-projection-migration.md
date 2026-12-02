# 16: Migrate feedback components to output-only projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 02, 04

**What to build:** Migrate Text, Progress, Spinner and MultiSpinner onto the output-only feedback projection surface, preserving coordinated live regions and lifecycle behavior.

## Acceptance criteria

- [x] Feedback behavior submits typed semantic projections through the output-only surface and cannot consume prompt input or observe acquisition/restoration/ownership facts.
- [x] Environment detection, capability detection, glyph/colour selection, measurement, geometry and terminal writes are removed from feedback behavior and interpreted by theme-owned rendering/session machinery.
- [x] One-shot text, progress, spinner and multi-spinner cadence/lifecycle semantics, independent live-region updates, retirement, completion outcomes and cleanup ordering are preserved.
- [x] Coexistence with prompts, modal-help deferral/restoration ordering, writer failure propagation, active-period retirement and repeated feedback lifecycles are covered through public structural-theme tests.
- [x] Scripted parity or semantically reviewed output evidence is captured before the projection implementation becomes the default public path.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Resolved on branch `component-ownership/16-feedback-projection` in the dedicated ticket worktree.

**Source revision.** Migration work is represented by implementation commit `92bdb35` and corrective commit `2203166` (`Preserve feedback cadence across live-region fallbacks`). The ticket branch was then integrated with the current integration tip as merge commit `6c9db31`, merging `b47ef85`; final source verification was run at that merged revision. This resolution record is a tracker-only follow-up commit on the same branch.

**What was built.** `lib/src/projection_feedback.dart` now contains output-only projection implementations for feedback text, progress, spinner, and multi-spinner behavior. Feedback state is submitted as typed semantic projections through the feedback projection surface; projection behavior does not consume prompt input or observe acquisition, restoration, or ownership facts. Clock/timer abstraction lives in `lib/src/feedback_clock.dart`. `lib/src/theme_feedback_tracer.dart` and the public theme API now construct the projection-backed implementations, while the legacy feedback classes remain temporarily as the contraction seam.

Environment/capability detection, glyph and colour choice, measurement, geometry, and terminal writes are no longer performed by these feedback behaviors. Those decisions remain in theme-owned rendering/session machinery and in the projection surface/interpreter stack introduced by the dependency tickets. `lib/src/feedback_surface.dart` was extended with repaint-only projection submissions so animation frames and post-completion live re-emits can repaint an existing live region without advancing the committed transcript baseline. `ThemeFeedbackProjectionSurface` suppresses repaint-only snapshots when no repaintable live region exists, including the screen-reader/linear path.

**Public behavior verification.** Focused post-merge verification passed 171/171 tests across the feedback migration, feedback projection surface, feedback component, coordinated feedback/session lifecycle, modal-help, cleanup, and related projection/session suites. The covered behaviors include:

- one-shot text, progress, spinner, and multi-spinner cadence and completion outcomes;
- independent live-region updates, retirement, cleanup ordering, and repeated feedback lifecycles;
- no early transcript flush from multi-spinner animation while a rich prompt owns the screen;
- linear-transcript behavior for a screen-reader-capable terminal when automatic mode selects linear output;
- coexistence with prompts and modal-help deferral/restoration ordering;
- writer failure propagation and active-period retirement;
- repaint-only behavior and its fallback when no live repaint target exists;
- scripted parity/semantic output evidence for the migrated default public path.

Additional verification at the merged revision:

- `dart analyze` completed with `No issues found!`;
- `dart format` reported 367 files checked with 0 changes needed;
- `git diff --check` was clean;
- `dart run tool/check_issue_tracker.dart` passed (`Checked 224 Git-backed tracker files`);
- the public API checker had already passed on the same public surface at the pre-merge work revision, including the positive fixture and negative inventory for the hidden projection-feedback names; the merge did not change the public API surface.

**Environment.** Windows x64, Dart SDK 3.13.2, repository worktree `C:\Users\bvlou\projects\prompty-cto-16`.

**Evidence limitations.** Evidence is scripted/in-memory terminal evidence on Windows only. Native terminal evidence remains deferred to the later evidence/gate work rather than being claimed here. The legacy feedback implementation remains present intentionally under expand-migrate-contract and is not part of the default public path; removing it belongs to the contraction ticket. The display-safety comparison uses the projection implementation's `\u{001B}` escape spelling rather than the legacy `\u001b` spelling, with no intended semantic difference. Linear-on-rich-capable-terminal behavior follows the existing automatic-mode/screen-reader precedent rather than changing explicit rich-mode ownership rules.
