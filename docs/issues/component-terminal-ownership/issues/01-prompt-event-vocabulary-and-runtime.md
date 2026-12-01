# 01: Extend the prompt event vocabulary and shared projection runtime

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: None

**What to build:** Extend the internal projection architecture so non-TextInput behaviors can consume decoded logical input without parsing terminal byte sequences. Add the missing key/event vocabulary, reusable decoding helpers, and shared session-adapter/runtime scaffolding proven by the TextInput slice. Keep the vocabulary internal and keep raw terminal ownership outside behavior libraries.

## Acceptance criteria

- [x] PromptInputEvent covers vertical navigation, paging, tab/backtab, multiline finish, modifier-bearing logical gestures, paste, EOF, ignored/rejected input, and input failure without exposing raw terminal byte sequences to component behavior.
- [x] The key-capture design is resolved explicitly: capture components receive decoded logical gesture events with provenance rather than terminal-specific escape sequences, while ordinary components receive only semantically meaningful keys.
- [x] Reusable decoding and projection-runtime helpers are shared instead of copied into every family adapter; TextInput continues to pass its existing projection behavior, resize, transcript, modal-feedback, and slice tests unchanged or with intentional semantic review.
- [x] The runtime gives family adapters a sanctioned internal seam for session-coordinated writing, modal help, resize repaint, rich/linear/screen-reader interpretation, transcript evidence, and writer-failure propagation.
- [x] New focused tests prove each added event decoding path and fragmented input/resegmentation behavior where applicable.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/01-prompt-runtime` (work commit `b7b421d`, merge commit `eee39a7` integrating integration tip `548af17`), verified on Windows x64 with Dart SDK 3.13.2.

**What was built.**

- `lib/src/prompt_surface.dart`: the key vocabulary now covers vertical navigation (`arrowUp`/`arrowDown`), paging (`pageUp`/`pageDown`), `tab`/`backtab`, `insert`, and the multiline `finish` chord, alongside the pre-existing editing keys, paste, end-of-input, ignored/rejected input and input failure events. New `PromptGestureEvent` carries a logical key name, a `PromptKeyModifier` set, and `PromptGestureProvenance` (`observed`/`ambiguous`) — decoded logical gestures with provenance, never raw terminal byte sequences.
- Key-capture design resolution (documented in `lib/src/prompt_input_decoding.dart` and on `PromptGestureEvent`): capture components receive decoded logical gesture events with provenance; workflow keys (enter, escape, interrupt, help, EOF) stay semantic events even in capture decoding so capture behavior finishes/cancels without parsing bytes. Ordinary components receive only semantically meaningful `PromptSurfaceKey` keys, text, paste and lifecycle events; modifier-bearing chords reach them only when the family decoding profile opts in (`gestureChords`), always in decoded gesture form. Provenance is `observed` only for the native console capture record, `ambiguous` for byte-stream decoding, matching the legacy Keypress semantics.
- `lib/src/prompt_input_decoding.dart`: one shared internal decoding library (`decodePromptInputKey` + `PromptInputDecoding` profiles: `singleLine`, `multiline`, `capture`) used by the TextInput session adapter instead of a private copy. It decodes plain and modifier-bearing CSI/SS3 sequences, control-byte chords, bracketed paste frames and rejection, the native capture record, and family-specific line-ending meaning (LF = multiline finish chord, CR = newline text in multiline decoding). Not exported from the public barrel.
- `lib/src/projection_session_runtime.dart`: shared projection-runtime scaffolding — `ProjectionSessionRuntime` (session-coordinated writing via the owning session writer, modal-help open/dismiss/abort with alternate-screen and standalone fallbacks, resize geometry replacement), `resolveProjectionInteraction` (rich-unavailable outcome, automatic-to-linear fallback, screen-reader interpretation), and `ProjectionResizeObservation` (notification subscription, bounded fallback polling, dimension validation, unchanged-geometry suppression, writer-failure propagation through the input reader). `ProjectionTextInputSessionAdapter` now consumes all of these rather than holding private copies; transcript evidence continues to flow through the adapter's scripted-input transcript channel (transcript types remain family-specific typed evidence by design).
- `lib/src/projection_text_input.dart`: keys a component does not use are treated as ignored input — they neither edit the draft nor clear validation (intentional semantic review: previously unreachable in practice because the decoder emitted ignored-input events for them; this preserves byte parity with the legacy path).

**Verification evidence.**

- New focused tests: `test/projection_input_decoding_test.dart` (19 tests — every added decoding path: vertical navigation, paging, tab/backtab, insert, multiline finish/newline, modifier-bearing CSI chords, control-byte chords, native observed capture record, capture-profile gestures with provenance, ignored-input defaults) and `test/projection_runtime_test.dart` (unused keys preserve validation, gesture events do not capture editing, fragmented Unicode resegmentation across separate input events with caret and paste-provenance preservation, fragmented paste frames and arrow sequences reassembling across stream chunks end-to-end, vertical navigation keys reaching behavior through the real adapter).
- Pre-existing TextInput evidence unchanged and green: behavior, slice byte-parity vs legacy, transcript, resize, modal-feedback tests all pass (63/63 in the focused run).
- `dart analyze lib test`: no issues. `dart format --set-exit-if-changed lib test`: clean.
- Full suite: 5777+ tests pass; the only two failures — `cron_large_step_test.dart` (30s timeout) and `date_input_windows_cycle_test.dart` (2min timeout) — were reproduced on the unmodified integration tip `548af17` in the base worktree, so they are pre-existing environment/baseline timeouts unrelated to this ticket.

**Limitations.**

- Verification is scripted-input evidence on Windows; native console evidence for the new vocabulary is not claimed here (native evidence re-establishment is a later gate).
- Writer-failure-during-resize coverage rides on the pre-existing resize tests now exercising the extracted `ProjectionResizeObservation`; the deeper evidence gaps (writer failure during resize repaint, automatic-mode evidence, declarative-recipe migration) belong to tickets 20/21 by design.
- `` (Ctrl+B) deliberately decodes to a gesture chord only when a family opts in; the legacy keybind/cron "previous field" meaning is a family concern for their migration tickets.
- The runtime seam lives inside the legacy `text_input.dart` library during the expand phase because session coordination primitives are still `TerminalSession` internals; contraction is a later gate.
