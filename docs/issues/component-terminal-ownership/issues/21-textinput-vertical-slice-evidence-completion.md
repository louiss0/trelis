# 21: Complete TextInput vertical-slice migration evidence

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 01, 04, 20

**What to build:** Close the remaining TextInput vertical-slice evidence gaps using the completed event/runtime and centralized rendering machinery. This ticket is evidence completion, not a redesign of the already default projection implementation.

## Acceptance criteria

- [x] Explicit automatic-mode evidence proves rich-capable behavior and linear fallback behavior through declarative recipes at the public structural-theme seam.
- [x] Projection-specific fragmented input evidence proves terminal sequence fragmentation and Unicode/code-point fragmentation are decoded and resegmented correctly before behavior observes events.
- [x] Input failure propagation, writer failure during resize repaint, fallback polling, and restoration/cleanup behavior are covered for the projection path.
- [x] Modal-help evidence includes linear and rich coordination, alternate-screen behavior where applicable, direct deferred-feedback ordering assertions, dismissal, abort, EOF, interruption and acquisition/restoration cleanup.
- [x] Cancellation, interruption, EOF, unavailability and acceptance outcomes are distinctly covered across the interaction forms the spec makes contractual.
- [x] Evidence uses declarative public recipes wherever economically possible; any remaining internal prompt-surface or legacy-oracle tests are explicitly labelled supplemental or temporary migration evidence.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented as evidence completion on branch `component-ownership/21-textinput-evidence`. The evidence commit is `70c6550` (`test(prompts): complete TextInput vertical-slice evidence`), based on and merged with the current integration tip `a48edcd` (the merge was already up to date). No production implementation change was needed: the new evidence passed against the already-default `ProjectionTextInput` path and did not expose a redesign or bug-fix requirement. Environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**Public declarative evidence added.** `test/projection_text_input_public_evidence_test.dart` imports only `package:trelis/trelis.dart` and composes public structural themes with `IoRecipe.scripted` or `IoRecipe.custom`:

- Automatic mode is byte-identical to explicit rich mode on a rich-capable declared profile, and byte-identical to explicit linear mode on a non-rich profile while producing linear current-view output and no rich repaint control sequence.
- Fragmented bracketed-paste frames and fragmented arrow sequences reassemble before behavior observes them; the pasted `/cancel` remains answer data rather than becoming a cancellation command, and a fragmented left-arrow sequence produces the correct caret edit. Unicode code-point fragmentation (`e` followed by its combining mark) is resegmented as one grapheme before editing, so one backspace removes the cluster.
- Acceptance, cancellation, interruption, EOF and unavailability are asserted as distinct result types across the contractual interaction forms: acceptance in linear, rich and screen-reader forms; cancellation in all three; interruption and EOF in rich and linear forms; and explicit rich interaction on non-capable output as `Unavailable` with empty output.
- Input-stream failure propagates as the original error through the projection prompt while custom-adapter lease restoration stays balanced. A controlled writer failure first observed during resize repaint reaches the public projection prompt as that writer failure, again with balanced restoration.
- Modal-help evidence now makes direct ordering assertions rather than relying only on byte equality: linear dismissal emits `Help dismissed.`, replays deferred feedback, then continues the prompt projection; rich alternate-screen dismissal enters the alternate screen before help, leaves it before replaying deferred feedback, and does not emit transcript dismissal text hidden by the alternate screen. EOF and interruption while help is open abort rather than dismiss help in both rich alternate-screen and linear forms, restore the deferred feedback after leaving help, and balance custom-adapter acquisition/restoration leases.

Existing public evidence retained in the focused run includes fallback polling repaint at the public scripted-recipe seam (`test/projection_text_input_resize_test.dart`) and balanced custom-adapter leases across accepted, cancelled, interrupted, EOF and validation-recovery outcomes (`test/io_recipe_test.dart`). Existing resize positive/invalid/unchanged/observer-error/cancellation cases, transcript evidence, rendering-session ownership tests and modal byte-parity tests remain green.

**Evidence seam labelling.** The remaining direct behavior/surface tests are explicitly labelled `supplemental internal prompt-surface evidence`; transcript, resize, decoding and rendering-session internals are explicitly labelled as supplemental internal evidence; projection-vs-legacy comparisons are labelled temporary migration or supplemental legacy-oracle evidence. `test/projection_runtime_test.dart` session-decoding cases now compose through `IoRecipe.scripted` rather than concrete `TerminalEnvironment` construction.

**Actual verification results.**

- Focused post-merge suite: the new public evidence file plus projection behavior, slice, transcript, resize, modal-feedback, runtime, rendering-session, input-decoding, I/O-recipe and public-theme-instance tests — 139/139 tests passed.
- `dart analyze`: no issues found.
- `dart format --set-exit-if-changed` over all changed Dart test files: clean.
- `git diff --check`: clean.
- `dart run tool/check_issue_tracker.dart`: clean (run after tracker publication).
- The public API checker was not applicable because this ticket changed no public API surface.

**Limitations.** This is deterministic scripted/custom-terminal evidence on Windows, not native console/PTY evidence; native re-establishment remains a later gate. Unicode fragmentation evidence is at the scripted `Stream<String>` code-point/grapheme boundary required by the current recipe design; it does not claim byte-level splitting inside one encoded Unicode scalar, which the string-stream seam cannot represent. Transcript and legacy byte-oracle evidence remains internal supplemental migration evidence, not the primary public seam. The full test suite was intentionally not run for this ticket.
