# 12: Migrate DateInput, TimeInput, DurationInput and TimezoneSelect to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 04, 09

**What to build:** Migrate date, time, duration and timezone prompt families to environment-agnostic projection behaviors, extracting output-profile and calendar rendering concerns into theme-owned rendering.

## Acceptance criteria

- [ ] Date/calendar behavior no longer receives or branches on output-profile facts; calendar grids, widths, colour and glyphs are interpreted by rendering machinery.
- [ ] DateInput, TimeInput, DurationInput and TimezoneSelect use typed family projections for stage, editable fields, calendar or candidate state, validation, help and submission metadata.
- [ ] Locale/calendar conventions, Buddhist calendar behavior, typed values, duration modes, timezone canonical identity, validation recovery, cancellation, interruption, EOF and help behavior are preserved.
- [ ] Scripted parity evidence is captured before the projection implementations become default through public structural themes.
- [ ] Existing date/time/duration/timezone suites, including platform calendar oracle tests, remain green without weakening assertions.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
