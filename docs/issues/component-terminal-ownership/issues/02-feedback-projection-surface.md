# 02: Create the output-only feedback projection surface

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: None

**What to build:** Introduce the internal output-only feedback role surface and typed immutable feedback projections required by the spec. The surface must not expose prompt input, environment facts, output-profile facts, acquisition, restoration, ownership identity, or cleanup controls.

## Acceptance criteria

- [x] An internal feedback surface exists beside the prompt surface and exposes only output projection submission plus lifecycle completion semantics needed by feedback behavior.
- [x] Feedback projections carry semantic state (message, kind/status, progress, spinner frame/task state) rather than pre-rendered terminal strings, glyphs, colours, geometry, or output-profile facts.
- [x] Theme-owned rendering interprets the projections using structure, palette, output profile, geometry, live-region and modal-help state.
- [x] Negative compile coverage or equivalent internal API checks ensure the feedback surface and projection types are not exported from the public barrel.
- [x] Focused tests prove the surface cannot read prompt input and preserves feedback occurrence ordering.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/02-feedback-surface` (work commit `e9b9445`, merge commit `fb35223` integrating integration tip `eab5d62`), verified on Windows x64 with Dart SDK 3.13.2.

**What was built.**

- `lib/src/feedback_surface.dart`: the internal output-only `FeedbackSurface` exposes only `present(FeedbackProjection)` and exact-once `complete()`. It has no input-reading operation, environment or output-profile fact, acquisition/restoration hook, ownership identity, stream-cleanup control, or terminal writer. The sealed projection family covers literal messages, determinate/indeterminate progress, meaningful phases and recalculated totals, spinner activity frames and outcomes, stable task-group snapshots, committed task outcomes, and reviewable summaries. Values are immutable typed semantic state (display-safe literal content, kind/status, counts, phase/detail, outcome, activity and frame), never pre-rendered terminal strings, glyphs, colours, geometry, or profile facts. Constructors preserve the task invariants used by feedback behavior: nonempty visually distinct task names, valid progress counts, nonnegative frames, and outcome projections only for completed tasks.
- `lib/src/feedback.dart`: the existing feedback state/outcome/text-kind/activity vocabulary moved to the projection library and is re-exported internally so legacy feedback behavior remains source-compatible during the expand phase. The public barrel still exposes only the enum types it intentionally exposed before; the surface, projections, helpers, frame sentinel, and adapter remain hidden.
- `lib/src/theme_feedback_tracer.dart`: `ThemeFeedbackRenderer.renderProjection` interprets projections through the active period's structure, palette, output profile, geometry, glyph set and screen-reader/mode facts. `ThemeFeedbackProjectionSurface` adapts submissions to the session feedback region in occurrence order, uses live repaint only for repaintable spinner/task snapshots, suppresses frame-only snapshots as transcript noise when no live repaint exists, commits semantic phase/activity/outcome changes, and retires output exactly once.
- `lib/src/text_input.dart`: `TerminalSessionFeedbackRegion.writeLiveSnapshot` retains a complete live/modal snapshot while allowing a narrower transcript fallback, so modal dismissal or later live restoration can restore a complete task block without duplicating unchanged rows in linear transcript output.
- `tool/check_public_api.dart`: negative public-barrel fixtures now reject `FeedbackSurface`, every projection type/kind, the frame sentinel and helpers, and `ThemeFeedbackProjectionSurface` as `UNDEFINED_IDENTIFIER`.

**Verification evidence.**

- `dart test test/feedback_projection_surface_test.dart`: 11/11 pass. Coverage includes occurrence ordering; semantic spinner frames and task state; rich live-region repaint and completion; frame-only suppression in linear output; palette/geometry/glyph interpretation; immutable display-safe values and constructor invariants; the output-only surface shape; a source scan proving no input/ownership seam; exact-once completion; modal-help ordering; and restoration of a complete task snapshot rather than only the changed row.
- Regression feedback suites `test/feedback_test.dart`, `test/theme_feedback_components_test.dart`, `test/theme_session_coordinated_feedback_test.dart`, and `test/theme_session_feedback_lifecycle_test.dart` together with the new surface tests: 88/88 pass before merge.
- `dart run tool/check_public_api.dart` at work commit `e9b9445`: positive fixture ok and negative public API inventory ok, including every new hidden feedback name.
- `dart format --set-exit-if-changed lib test tool`: clean. `dart analyze`: no issues.
- After the clean merge commit `fb35223`, `dart format --set-exit-if-changed lib test tool` remained clean and the five feedback suites plus merged ticket-01 projection tests passed (114/114). Full-analysis evidence is the pre-merge run at `e9b9445`; the merge introduced no conflict or feedback-surface change.

**Limitations.**

- This is the projection-surface foundation only. Legacy `Text`, `Progress`, `Spinner`, and `MultiSpinner` behavior still renders through `FeedbackRenderer`/`FeedbackLine`; no public feedback behavior migration or byte-parity claim is made here (ticket 16).
- Evidence is deterministic scripted/in-memory terminal evidence on Windows. Native console evidence is not claimed by this ticket and remains part of the later native gate.
- The adapter still delegates painting, deferral and cleanup to the existing `TerminalSessionFeedbackRegion` during the expand phase. Centralizing resize/modal-help ownership and contracting the legacy session seam remain later tickets.
