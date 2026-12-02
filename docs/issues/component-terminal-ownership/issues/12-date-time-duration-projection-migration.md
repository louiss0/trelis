# 12: Migrate DateInput, TimeInput and DurationInput to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 04

**What to build:** Migrate date, time and duration prompt families to environment-agnostic projection behaviors, extracting output-profile and calendar rendering concerns into theme-owned rendering.

## Acceptance criteria

- [x] Date/calendar behavior no longer receives or branches on output-profile facts; calendar grids, widths, colour and glyphs are interpreted by rendering machinery.
- [x] DateInput, TimeInput and DurationInput use typed family projections for stage, editable fields, validation, help and submission metadata.
- [x] Locale/calendar conventions, Buddhist calendar behavior, typed values, duration modes, validation recovery, cancellation, interruption, EOF and help behavior are preserved.
- [x] Scripted parity evidence is captured before the projection implementations become default through public structural themes.
- [x] Existing date/time/duration suites, including platform calendar oracle tests, remain green without weakening assertions.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/12-date-time-projection`. The branch merged integration in `2d992a8`; DurationInput and TimeInput projection migrations were already present in commits `67d1981` and `1173c51`. DateInput parity implementation and evidence were committed in `74ca211` with the themed default still disabled, then the public themed default was enabled in `879edaa`; `e63ca37` completed formatting normalization. Verification environment: Windows x64, Dart SDK 3.13.2 stable, redirected non-terminal shell output.

**What was built.**

- `lib/src/projection_date_input.dart` implements environment-agnostic `ProjectionDateInput` behavior over decoded text, logical keys, gesture chords, paste, lifecycle and failure events. It preserves explicit field orders, Gregorian and modern January-based Buddhist arithmetic, ASCII/Thai/Arabic-Indic digit repertoires, four-digit years, segmented rich editing, focus movement, non-carrying adjustment, detailed invalid-date recovery, linear whole-draft entry, review commands and keyboard review actions, paste literalness/provenance, help capture, cancellation, interruption, EOF and typed `CivilDate` results. The behavior imports no terminal, platform, session, output-profile, colour, width or glyph machinery.
- `lib/src/date_value.dart` holds the shared civil-date value and arithmetic boundary. `lib/src/date_input.dart` now uses that same boundary, so the temporary legacy comparison implementation and projection behavior cannot diverge in calendar conversion. The public barrel export is limited to the previously public `CivilDate`, `DateCalendar`, `DateDigits` and `DateFieldOrder` types; helper functions remain internal.
- `lib/src/prompt_surface.dart` adds immutable date projections for entry/review stage, cycle, editable region, caret, focus, calendar/order/digit state, valid-date metadata, review action, validation, help, notices, paste state and submission evidence. These are task facts only, not rendering facts.
- `lib/src/projection_date_input_surface.dart` owns session decoding, system locale-profile discovery, interaction resolution, modal help, structural stage presentation, live editable repainting, transcript events and cleanup. Output-profile, colour, width, geometry, glyph and structural-theme interpretation are renderer/adapter responsibilities. Linear interaction on rich-capable output keeps the legacy live-row rendering while screen-reader/sequential output keeps sequential reports.
- `lib/src/theme_formatted_components.dart` routes public themed date prompts through the projection implementation behind `projectionDateInputSliceEnabled`, default true after the parity commit. The legacy implementation remains temporarily selectable as migration comparison evidence.

**Evidence.** `test/projection_date_input_behavior_test.dart` gives direct decoded-event behavior evidence for typed rich segment/review projections, validation retention, pasted-command literal submission metadata, paste provenance across segment focus movement, decoded Ctrl+B gestures, cancellation, interruption and EOF. `test/projection_date_input_slice_test.dart` compares projection and legacy output byte-for-byte through public structural themes for linear, rich, screen-reader, rich-capable-linear, plain/rail/box structural rendering, validation and recovery, review edit/resubmission, help and command help, cancellation/interruption/EOF, paste acceptance/refusal/literalness, focus movement including the review control, adjustment, slash rules, initial values, alternate order/digits, Buddhist calendar/Thai digits, invalid review text, command edit and typed results.

**Actual verification results.**

- `dart test test/projection_duration_input_slice_test.dart test/projection_time_input_slice_test.dart test/projection_date_input_behavior_test.dart test/projection_date_input_slice_test.dart --reporter compact` - 63/63 passed.
- Existing date suites and Windows calendar/platform oracles: `dart test test/date_input_acceptance_test.dart test/date_input_action_focus_test.dart test/date_input_adjustment_test.dart test/date_input_boundaries_test.dart test/date_input_buddhist_test.dart test/date_input_default_test.dart test/date_input_digits_test.dart test/date_input_error_test.dart test/date_input_instructions_test.dart test/date_input_interactive_test.dart test/date_input_native_test.dart test/date_input_override_test.dart test/date_input_partial_override_test.dart test/date_input_profile_acceptance_test.dart test/date_input_provenance_test.dart test/date_input_reverse_navigation_test.dart test/date_input_review_navigation_test.dart test/date_input_rich_test.dart test/date_input_segment_test.dart test/date_input_system_instructions_test.dart test/date_input_test.dart test/date_input_windows_calendar_test.dart test/date_input_windows_cycle_test.dart test/date_input_windows_test.dart --reporter compact` - 32/32 passed, including the 400-year Windows Buddhist oracle.
- Existing time/duration and migration/runtime evidence: `dart test test/duration_input_test.dart test/time_input_test.dart test/date_time_migration_test.dart test/color_duration_rich_repaint_test.dart test/projection_runtime_test.dart --reporter compact` - 45/45 passed.
- `dart analyze` - no issues found.
- `dart format --output=none --set-exit-if-changed lib test` - 387 files checked, 0 changed. Commit `e63ca37` separately normalized the inherited DurationInput migration files' line layout before this clean check.
- `dart run tool/check_public_api.dart` - positive fixture and negative public API inventory passed.
- `git diff --check` - clean before the implementation commits.
- `dart run tool/check_issue_tracker.dart` - 225 Git-backed tracker files checked cleanly, including a rerun after this resolution publication.
- Post-formatting confirmation: `dart test test/projection_duration_input_slice_test.dart --reporter compact` - 12/12 passed.

**Limitations.** Evidence is deterministic scripted/public-theme evidence on Windows, not native-console or PTY interaction evidence. Byte parity is broad but representative rather than exhaustive across every structure, colour profile, width, resize and help permutation. Windows calendar oracle tests ran; Linux/glibc locale behavior was not exercised on this Windows host. The full repository suite was not run. DurationInput and TimeInput were inherited from earlier branch commits rather than reimplemented in this continuation; their current projection parity suites were rerun and passed, but any pre-existing limitations in those slices remain outside the DateInput work completed here.
