# 04: Centralize projection resize and modal-help rendering ownership

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 01

**What to build:** Move projection interpretation responsibilities that currently sit in the TextInput adapter or legacy component loops into theme-owned session/rendering machinery. This is the shared rendering foundation used by subsequent family migrations.

## Acceptance criteria

- [x] Resize observation subscription, dimension validation, fallback polling, cancellation on prompt exit, repaint scheduling, observer-error handling, and writer-failure propagation are owned centrally rather than duplicated per component behavior.
- [x] Modal-help open, dismissal, abort, alternate-screen use, deferred-feedback ordering, EOF/interruption cleanup, and rich/linear coordination are interpreted by shared session/rendering machinery rather than component behavior.
- [x] The existing projection TextInput path uses the centralized machinery and preserves its behavior, transcript, resize, modal-feedback, and byte-parity evidence.
- [x] Rich repaint decisions use terminal facts carried through the environment/adapter; component behavior does not receive geometry, glyphs, colour depth, measurement, acquisition, restoration, ownership identity, or cleanup facts.
- [x] Coverage includes positive repaint, unchanged dimensions, invalid dimensions, observer errors, writer failure, fallback polling, cancellation of observation, modal dismissal/abort, deferred ordering, EOF and interruption while help is open.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/04-rendering-session` (work commit `a0089d8`, merge commit `afcfcb5` integrating integration tip `6f676b1`), verified on Windows x64 with Dart SDK 3.13.2. Post-merge verification: `dart analyze` no issues, `dart format` clean, focused projection/resize/modal/session/multiline suites all green.

**What was built.**

- `lib/src/projection_session_runtime.dart`: the runtime now owns the whole rendering-session lifecycle.
  - Resize ownership: `startRendering()` starts one centrally owned observation (`_ProjectionResizeObservation`, now private) carrying the environment-supplied `TerminalResizeObserver`. The runtime owns subscription lifetime, dimension validation (null/zero/negative/throwing probes rejected), unchanged-geometry suppression, bounded fallback polling (clamped 100ms–30s), observer-error isolation (stream errors treated as lost notifications), geometry replacement plus session geometry push, repaint scheduling through the registered repaint closure, and writer-failure propagation through the input reader with observation stopped exactly once. `finishRendering()` stops observation before any other cleanup so no late resize can repaint into a closing prompt.
  - Repaint ownership: `registerPromptRepaint`/`repaintPrompt`/`promptRepaintRegistered` replace direct `TerminalSession` repaint manipulation in the family adapter; resize and deferred work paint through the registered closure and are suppressed while modal help owns the frame.
  - Modal-help ownership: `presentModalHelp(helpActive:, writeHelp:, repaintPrompt:)` interprets one projection's help state centrally — exactly-once open/dismiss/abort state machine, alternate-screen use (session-coordinated or standalone fallback), deferred-feedback restoration ordering through the owning session, and the rich/linear difference as a typed result (`ProjectionModalHelpPresentation`): linear dismissal continues the same projection while rich dismissal consumes it because the dismissal itself repaints the live frame. `finishRendering()` orders prompt-exit cleanup centrally: stop observation → family frame cleanup → abort modal help without dismissal evidence → release repaint registration.
- `lib/src/projection_text_input_surface.dart`: the TextInput adapter no longer holds `_helpWritten`/`_helpOpen`/`_repaintRegistered` flags, its own `resizeTo`, or its own observation wiring; it supplies only help-content and paint closures to the runtime. Component behavior still sees no geometry, glyphs, colour depth, acquisition, restoration, ownership, or cleanup facts.
- `lib/src/text_input.dart`: the legacy `_watchIdleResize` helper and the two duplicated inline resize-observation blocks in the legacy TextInput/Multiline editing loops now delegate to the same central `_ProjectionResizeObservation` instead of copying subscription/validation/polling/failure logic per loop. The only remaining direct notification listeners are the intentional key_capture/cron broadcast forwarders.

**Verification evidence.**

- New direct runtime tests: `test/projection_rendering_session_test.dart` (10 tests — positive repaint with geometry update; unchanged/unknown/zero/throwing probes do not repaint; bounded fallback polling repaints without notifications; finish cancels subscription and fallback exactly; a failed repaint stops observation instead of writing again; resize never paints into an open modal help frame while geometry still updates centrally; rich alternate-screen help opens/dismisses/repaints exactly once through a real session with no duplicate re-entry; linear dismissal continues the same projection; abort on finish restores the alternate screen exactly once with no dismissal evidence; finish releases repaint registration).
- Extended integration evidence: `test/projection_text_input_resize_test.dart` (writer failure during resize repaint fails the active prompt through a controlled failing sink; public structural theme API tests — `PlainTheme` rich input repaints at observed resize geometry; fallback polling repaints a public themed rich input) and `test/projection_text_input_modal_feedback_test.dart` (interruption while help is open aborts and restores feedback in legacy byte order; rich resize geometry coordinates feedback compaction exactly, projection vs legacy byte parity).
- Focused suite green (all through the centralized machinery): projection rendering-session, resize, modal-feedback, slice byte-parity vs legacy, behavior, transcript, runtime, input-decoding, terminal-session modal-help, idle text-input resize, multiline, multiline/tag migration, key-capture, cron — 204/204 tests pass across the focused files.
- `dart analyze`: no issues. `dart format` clean. `git diff --check` clean.

**Limitations.**

- Verification is scripted-input evidence on Windows; native console evidence is not claimed here (native evidence re-establishment is a later gate).
- Direct runtime tests exercise modal-help coordination through a real `TerminalSession` for the rich path; the scripted input in those tests is deliberately left open because no prompt consumes it (closing a controller whose transformed subscription was retired mid-pipe never delivers its done event).
- Legacy component loops still request modal help through `TerminalSession` methods directly; interpreting their per-component help *state* remains a family concern until those families migrate behind the prompt surface (tickets 05+). The shared session machinery they call already owns open/dismiss/abort, alternate-screen use, and deferred-feedback ordering.
- The runtime seam still lives inside the legacy `text_input.dart` library during the expand phase because session coordination primitives are `TerminalSession` internals; contraction is a later gate.
