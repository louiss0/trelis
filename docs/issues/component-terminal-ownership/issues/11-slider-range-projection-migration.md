# 11: Migrate Slider and RangeSlider to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04

**What to build:** Migrate slider and range-slider behavior to immutable projections with logical adjustment events and renderer-owned visual presentation.

## Acceptance criteria

- [ ] Slider behavior consumes decoded logical adjustment, paging, boundary, submission, cancellation, interruption, EOF and help events rather than raw keys.
- [ ] Typed projections represent minimum/maximum/step/current values, range endpoints, validation and help state without glyph, width, colour or geometry facts.
- [ ] Decimal/numeric formatting, stepping, boundary behavior, initial values, validation and outcome types remain exact.
- [ ] Scripted parity evidence is captured before the projection implementation becomes the default public theme path.
- [ ] Narrow-terminal presentation, repaint, measurement, colour and glyph selection are renderer responsibilities covered by scripted resize/profile tests.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
