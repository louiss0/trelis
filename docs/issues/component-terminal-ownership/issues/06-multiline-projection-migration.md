# 06: Migrate Multiline input to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04

**What to build:** Migrate multiline input to immutable projection behavior, including multi-row editing, finish gestures, paste containing newlines, validation, help, transcript evidence and resize behavior.

## Acceptance criteria

- [ ] Multiline behavior consumes decoded events including the logical finish gesture; it does not parse CR/LF or terminal-specific byte sequences directly.
- [ ] Typed projections represent multi-line editable state, caret position, validation/help state and submission metadata without geometry or terminal ownership facts.
- [ ] Existing multiline finish, CRLF, paste, validation recovery, maximum length, initial value, cancellation, interruption, EOF and help behavior is preserved in rich, linear, automatic and screen-reader interaction.
- [ ] Scripted parity evidence against the legacy implementation is recorded before default-on migration, then the public theme path uses the projection implementation by default.
- [ ] Resize repaint and narrow-terminal behavior are renderer responsibilities demonstrated through public scripted recipes.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
