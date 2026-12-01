# 01: Extend the prompt event vocabulary and shared projection runtime

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: None

**What to build:** Extend the internal projection architecture so non-TextInput behaviors can consume decoded logical input without parsing terminal byte sequences. Add the missing key/event vocabulary, reusable decoding helpers, and shared session-adapter/runtime scaffolding proven by the TextInput slice. Keep the vocabulary internal and keep raw terminal ownership outside behavior libraries.

## Acceptance criteria

- [ ] PromptInputEvent covers vertical navigation, paging, tab/backtab, multiline finish, modifier-bearing logical gestures, paste, EOF, ignored/rejected input, and input failure without exposing raw terminal byte sequences to component behavior.
- [ ] The key-capture design is resolved explicitly: capture components receive decoded logical gesture events with provenance rather than terminal-specific escape sequences, while ordinary components receive only semantically meaningful keys.
- [ ] Reusable decoding and projection-runtime helpers are shared instead of copied into every family adapter; TextInput continues to pass its existing projection behavior, resize, transcript, modal-feedback, and slice tests unchanged or with intentional semantic review.
- [ ] The runtime gives family adapters a sanctioned internal seam for session-coordinated writing, modal help, resize repaint, rich/linear/screen-reader interpretation, transcript evidence, and writer-failure propagation.
- [ ] New focused tests prove each added event decoding path and fragmented input/resegmentation behavior where applicable.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
