# 19: Contract the legacy seam and complete the I/O environment rename

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: claimed
Blocked by: 18

**What to build:** Perform the final contraction gate only after migration and public evidence are green: delete the legacy direct-component/session compatibility seam, remove temporary migration flags/aliases/comparison oracles, complete the TerminalEnvironment-to-IoEnvironment domain rename, and update migration documentation.

## Acceptance criteria

- [ ] The concrete implementation type is named IoEnvironment; legacy TerminalEnvironment naming and prior adapter aliases are removed or reduced to documented historical references outside executable compatibility API.
- [ ] The public barrel exposes only intentional composition, theme, result, choice, component-value and feedback-control types; concrete environment instantiation, prompt/feedback surfaces, input events, projections, direct constructors and invocation-level I/O remain hidden.
- [ ] Legacy direct-component/session compatibility implementations, projectionTextInputSliceEnabled-style temporary switches, migration-only byte-comparison oracles and internal compatibility test seams are deleted after equivalent public evidence is green.
- [ ] Migration documentation clearly distinguishes stable public composition from removed temporary compatibility seams and describes the final ownership model.
- [ ] All specifications, tracker answers, compile fixtures, static analysis, formatting, documentation-link checks, issue-tracker validation and the full test suite are green after contraction.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Comments

### Progress checkpoint (branch component-ownership/19-legacy-contraction, in progress — NOT resolved)

Completed and verified milestones, each committed on this branch:

1. `5eab274` — TerminalEnvironment renamed to IoEnvironment repo-wide; the migration typedef alias is removed. Full analyze clean; targeted tests green.
2. `501f161` — All projection*SliceEnabled temporary switches and the legacy fallback branches in the six theme component libraries are deleted; the projection implementation is now the only themed route. The migration-only byte-comparison parity oracle suites (16 slice/edge files) are deleted as the ticket directs; the multiline resize file was rewritten to keep its two pure public-projection resize evidence tests while dropping its oracle legs. Full `dart test` run green (~6,060 tests, 0 failures), analyze clean, format clean.
3. `8580be8` — Environment-as-recipe compatibility removed: IoEnvironment no longer implements IoRecipe, instantiateIoRecipe no longer accepts a concrete environment, the compatibility seam test is deleted.
4. `0add1bf` — IoEnvironment hidden from the public barrel; composition is exclusively declarative IoRecipe values plus adapter interfaces. Negative compile inventory extended with concrete-environment factory cases (scripted/native/custom/nativeProfile). `dart run tool/check_public_api.dart` green.
5. `b73c006` — Themed network inputs (ipAddress/url/email kinds of ThemeFilesystemPrompt, the public route for all network inputs) migrated to the parity-proven projection functions. Known delta documented in the commit: the projection URL surface does not consume the instruction-display parameter.
6. `4806716` — Adaptive palette/theme presentation routes and tracers migrated off direct TextInput/Password/Select/MultiSelect construction: ascii_ink_blue_theme, rail_ink_blue_theme, block_theme_presentation, ledger_adaptive_theme, text_input_tracer, choice_tracer, plain adaptive presentation, form/line/minimal/round presentation tracers, and bracket/chevron/colon/double internal presentations now invoke the parity-proven session projection functions. Full `dart test` was green at 6,059 passing tests plus 4 skips; full analyze and format were clean. Choice instruction parameters were already dead in the legacy implementation, so their projection omission is not a behavior regression; Password instructions were likewise unused. Secret projection invocation omits that dead parameter.
7. `24bec79` — The two checkpoint-named embedded oracle sites were removed: the slider parity-oracle group and its four legacy/projection byte-comparison helpers were deleted because the kept file already carries public rich/linear slider behavior, modal-help and range evidence plus projection resize/rendering evidence; the text-input modal-feedback oracle comparisons were rewritten as projection-only ordering/geometry assertions and repointed off compat_api. Targeted slider/modal-feedback tests green (13 tests), full analyze clean.

Remaining work (large, not started or probed only):

- Strip legacy direct constructors/invocation-level params and delete the legacy component implementations in the text_input.dart part-file library (TextInput/Password/Multiline/booleans/choice/Select/Radio/MultiSelect/TimeInput/TagInput plus autocomplete, cron, date, duration, filesystem, key capture, masked, network, number, path, search_select, tree_order, color, timezone part files). CAUTION: TerminalSession, PromptSource/ScriptedInput and many private rendering helpers in that library are SHARED with the projection implementations and must survive; the surgery is per-class, not per-file. Additional entanglement probe findings: legacy components compose each other (Autocomplete/CronInput/network/URLEmail/KeyCapture wrap a private TextInput; NumberInput constructs TextInput directly). The adaptive palette/theme presentation routes and tracers named in milestone 6 no longer add to this entanglement; remaining non-compat production constructor uses are the composed legacy editors themselves.
- Triage the 184 test files still importing src/testing/compat_api.dart after milestone 7: roughly 101 still contain direct-looking invocation/session use (.prompt(source:/mode:/terminal:/session:) or feedback .present/.start(session:)); many are candidates for deletion as duplicated-by-projection/public evidence per the ticket, while the rest are internal unit/theme tests that only need their imports repointed at specific internal libraries. Verify per family that projection behavior/transcript/resize/modal-feedback/public evidence actually covers the behavior before deleting. Do not rely only on the rough lexical count; several files mix both patterns.
- Delete lib/src/testing/compat_api.dart and lib/src/testing/compat_themes/ once no consumer remains; remove the TerminalIo/TerminalIoOutputProfile/TerminalIoResizeObserver compat typedef aliases (still used by legacy component signatures) and drop them from the barrel show list.
- Continue removing embedded legacy-oracle legs inside kept files. Milestone 7 cleared text_input modal feedback and slider. A fresh grep found additional `projection: false` oracle branches in test/projection_boolean_modal_feedback_test.dart, projection_choice_modal_feedback_test.dart, projection_secret_input_modal_feedback_test.dart, projection_timezone_evidence_test.dart, projection_tree_search_modal_feedback_test.dart and projection_tree_search_resize_test.dart; these compare legacy and projection output and must be deleted or rewritten only after confirming equivalent projection/public evidence.
- Update docs/internal-component-compatibility.md and docs/adaptive-theme-public-api-migration.md for the final ownership model (docs currently still describe the compat seam because it still exists), update the spec's migration-order notes, then run all gates and write the final Answer.

Evidence limitation for the completed milestones: verification is scripted-suite evidence on Windows x64 (Dart SDK 3.13.2); no fresh real-console native evidence was gathered in this session — the native fixture seam is unchanged and was evidenced in tickets 17/18.
