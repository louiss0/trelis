# 13: Migrate CronInput to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04

**What to build:** Migrate cron entry, preview and review workflow to projection behavior while preserving the field-cell model and command-aware editing semantics.

## Acceptance criteria

- [ ] Cron behavior consumes decoded logical events and submits typed projections for field-cell editing, preview, review, validation, help and submission state.
- [ ] Raw escape-sequence parsing is removed from component behavior; fragmented text and paste are resegmented or rejected according to the existing field-cell contract.
- [ ] Unix/profile variants, preview/review transitions, validation recovery, literal entry, cancellation, interruption, EOF and acceptance semantics are preserved.
- [ ] Scripted parity evidence is captured before the projection implementation becomes default through public structural themes.
- [ ] Existing cron field-cell, workflow migration and linear parity tests remain green, with renderer ownership demonstrated for measurement, placement, colour and geometry.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
