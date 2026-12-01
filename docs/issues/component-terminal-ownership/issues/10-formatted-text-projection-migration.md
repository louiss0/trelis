# 10: Migrate formatted text-like inputs to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 05

**What to build:** Migrate MaskedInput, TagInput, NumberInput, PortInput, IPAddressInput, URLInput, EmailInput and ColorInput to environment-agnostic projection behaviors.

## Acceptance criteria

- [ ] Each family has immutable blueprint behavior and typed projections appropriate to its editing/validation/task state; no behavior imports terminal ownership or output-profile machinery.
- [ ] Formatting, masking, tag manipulation, numeric/network/color validation, protected URL draft rules, paste provenance, literal commands, validation recovery and documented defaults are preserved.
- [ ] Rich, linear, automatic and screen-reader presentations derive from the same behavior state and use shared rendering for measurement, glyphs, width, colour and placement.
- [ ] Scripted parity evidence against the legacy implementation is captured before each family becomes default through the public structural-theme path.
- [ ] Transcript evidence covers opening, current editable views, submission attempts, validation occurrences, paste provenance, help, cancellation, interruption and input end where applicable.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
