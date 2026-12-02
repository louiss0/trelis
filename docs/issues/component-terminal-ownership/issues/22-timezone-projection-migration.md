# 22: Migrate TimezoneSelect to projections

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 09

**What to build:** Migrate TimezoneSelect to environment-agnostic projection behavior on top of the migrated search/choice seam, preserving canonical timezone identity and candidate/filtering behavior while rendering owns geometry, glyphs, colour and placement.

## Acceptance criteria

- [x] TimezoneSelect behavior consumes decoded events through the migrated search/choice projection architecture and does not parse raw terminal input or measure/paint terminal rows.
- [x] Typed projections represent timezone candidate state, search/filter text where applicable, validation, help and submission metadata without terminal ownership facts.
- [x] Canonical timezone identity, candidate ordering/filtering, defaults, validation recovery, cancellation, interruption, EOF, automatic fallback, screen-reader presentation and acceptance outcomes are preserved.
- [x] Scripted parity evidence against the legacy implementation is captured before the projection implementation becomes default through public structural themes.
- [x] Existing timezone suites remain green without weakening assertions, and resize/modal-help coordination use centralized rendering machinery.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/22-timezone-projection`. The implementation commit is `e3e86a2` (`Migrate timezone select to projection search`), based on integration tip `8d76d44`; the integration merge check reported `Already up to date`, so no merge commit or conflict resolution was needed. Verified on Windows x64 with Dart SDK 3.13.2 stable using redirected non-terminal shell output. The public API surface is unchanged: `lib/trelis.dart` was not edited, the timezone projection factory/session entry point remain internal implementation API, and `dart run tool/check_public_api.dart` completed with exit code 0.

**What was built.**

- `lib/src/timezone_select.dart`: timezone semantics are centralized in `_timezoneConfiguration`, shared by the legacy compatibility component and the projection behavior. The configuration preserves the existing fixed tzdata 2025c snapshot, candidate order, display labels, canonical IANA identity through `_canonicalZone`, alias/city/identifier matching, default canonicalization, unknown-default/duplicate-unavailable validation, and unavailable reasons. `createProjectionTimezoneSelectBehavior` builds an internal `ProjectionSearchSelect<String>` with `component: 'TimezoneSelect'`; `promptProjectionTimezoneSelectWithSession` is the ticket-09-style entry point through `_promptProjectionQueryWithSession`.
- `lib/src/theme_formatted_components.dart`: public structural themes route `ThemeFormattedPrompt.timezone` through the projection entry point behind the internal migration switch `projectionTimezoneSelectSliceEnabled` (default `true`). The legacy `TimezoneSelect` remains temporarily available as the comparison/compatibility oracle while the migration seam exists.
- Behavior is environment-agnostic: `ProjectionSearchSelect<String>` consumes decoded `PromptInputEvent`s and emits immutable `QueryProjection<String>` values. Those typed projections carry the timezone component discriminator, query/filter text, result/query stage, source-stable candidate references, canonical `String` values, labels, default and unavailable state, focus/paging, validation/submission evidence, help text, and cancellation/interruption/input-end outcomes. They carry no terminal bytes, geometry, glyphs, colour, measurement, acquisition, cleanup or ownership facts.
- Rendering remains centralized in the query session adapter and rendering session. Resize observation/repaints, modal-help acquisition and restoration, deferred feedback, feedback coexistence, glyph/placement interpretation, width handling and editable-row painting are adapter/renderer responsibilities rather than timezone behavior.
- `lib/src/projection_tree_search.dart` and `lib/src/projection_tree_search_surface.dart` received the compatibility corrections exposed by timezone parity evidence: rich help is stage-aware for query versus results rounds; linear `/help` transcript output appends exact-command grammar only for results rounds that have extra commands; timezone query rows retain the legacy compact guidance treatment; and the query-family editable row/live hints use the legacy terminal-default colour behavior because the reference editor never threaded the component palette into that row. These are renderer/session compatibility decisions, not behavior-owned terminal facts.

**Public-behavior and migration evidence.**

- `test/projection_timezone_slice_test.dart` composes public structural themes with scripted I/O recipes and compares outcome type, accepted canonical value, unavailable reason and exact output bytes between the default projection path and the legacy implementation selected only as a migration oracle. Coverage includes linear identifier, alias and city filtering; source-stable stale-reference rejection and recovery; canonical alias defaults; unavailable defaults and unavailable focus recovery; linear and rich help; cancellation, interruption and EOF; automatic fallback; explicit rich unavailability on a non-capable profile; screen-reader interaction; narrow rich output; ANSI-16 colour output; plain/box/ascii structural placement; and canonical identity (`US/Eastern` accepts as `America/New_York`).
- Rich modal help is deliberately not byte-identical in one case: the projection path correctly uses centralized modal rendering, while the legacy query component painted its modal path differently. The slice test therefore asserts outcome and timezone help-content equivalence and explicitly expects different bytes, which also proves the public theme is exercising the projection path rather than accidentally still running legacy code. Linear modal-help ordering remains byte-parity.
- `test/projection_timezone_evidence_test.dart` adds typed behavior evidence independent of terminal bytes. It proves decoded-event consumption; typed query/filter/candidate/submission state; canonical source-stable reference 105 for `America/New_York`; linear rejection followed by recovery; semantic default/unavailable projection state; typed timezone help; distinct cancellation, interruption and input-end outcomes; and validation of unknown defaults, duplicate canonical unavailable identities and blank labels.
- The session evidence in the same file proves transcript events for timezone results, focused results, reference submission and candidate acceptance; byte-parity rich resize repaint through centralized resize machinery; byte-parity linear modal-help deferred-feedback ordering; and byte-parity rich feedback-coexistence repaint ordering.
- Existing `test/timezone_select_test.dart`, tree/search/order projection suites, formatted-component tests, theme factories and structural acceptance matrices were kept without weakening assertions.

**Actual verification results.**

- Focused timezone projection slice plus behavior/session evidence: 21/21 tests passed.
- Combined focused migration regression run covering the timezone tests, the new slice/evidence suites, and the tree/search/order behavior, slice, edge, transcript, resize and modal-feedback suites: 200/200 tests passed.
- Focused public theme/formatted-component/factory/structure/acceptance-matrix run, including timezone cases: 169/169 tests passed.
- Full repository suite `dart test`: 6,400 tests passed, 4 skipped, no failures (`All other tests passed!`).
- `dart analyze`: no issues found. `dart analyze lib` was also clean during implementation.
- `dart format --output=none --set-exit-if-changed lib test`: 431 files checked, 0 changed.
- `git diff --check`: clean.
- `dart run tool/check_public_api.dart`: positive fixture accepted, all negative/hidden API cases rejected, exit code 0.
- `dart run tool/check_issue_tracker.dart`: clean after tracker resolution (`Checked 225 Git-backed tracker files; no legacy local tracker remains.`).

**Evidence limitations.** The evidence is deterministic scripted/custom-terminal evidence on Windows, not native-console or PTY interaction evidence; native ownership re-establishment remains a later migration gate. Byte parity is representative rather than an exhaustive proof of every width, colour depth, glyph set, structural grammar, help, modal, resize and feedback permutation, although narrow output, screen-reader interaction, ANSI-16 colour, plain/box/ascii structures, resize repaint, modal/deferred feedback and feedback coexistence are directly covered. Public-theme slice comparisons use the internal migration switch solely to select the legacy oracle; direct behavior, transcript and session-adapter tests are supplemental internal evidence rather than the primary public seam. The rich modal byte difference is intentional and limited to centralized modal presentation; outcome, canonical value, timezone help content, dismissal/feedback coordination and non-modal bytes are preserved. The compatibility legacy component remains during the migration phase; the default-on claim is for the public structural-theme `ThemeFormattedPrompt.timezone` path required by this ticket.
