# 17: Consolidate native ownership in the I/O environment

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: resolved
Blocked by: 03, 04, 05, 06, 07, 08, 09, 10, 11, 12, 13, 14, 15, 16, 21, 22

**What to build:** Move native console acquisition, input observation, geometry/resize facts and restoration behind the theme-owned I/O environment rather than per-prompt legacy machinery, while preserving the narrow public native recipe.

## Acceptance criteria

- [x] The native recipe creates an environment whose acquisition/restoration, selected output, input observation, output-profile observation and resize facts are owned at the theme/environment boundary.
- [x] The usesNativeConsole special case and per-component native acquisition duplication are removed or reduced to internal compatibility implementation details with no behavioral bypass of environment ownership.
- [x] Native capability is observed from the selected output at use time; redirected output, dumb terminal, resize and standard-output/standard-error selection behave accurately.
- [x] Explicit rich interaction on a non-capable output produces an unavailable outcome, while automatic interaction falls back to linear interaction.
- [x] Native fixtures exercise public theme instances and native recipes rather than direct constructors or internal session relabelling.
- [x] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.

## Answer

Implemented on branch `component-ownership/17-native-ownership`. The implementation commit is `129af64` (`Consolidate native console ownership in the I/O environment`), based on integration tip `f0f69d9`; the final integration merge check reported `Already up to date`, so no merge commit or conflict resolution was needed. Verified on Windows x64 with Dart SDK 3.13.2 stable. `lib/trelis.dart` was not edited: the narrow public composition seam remains `IoRecipe.native`, while the new acquisition, relay, capture-control, lease and unavailable types are internal implementation API.

**What was built.**

- `lib/src/native_console_acquisition.dart` now centralizes native console acquisition at the I/O-environment boundary. It owns Windows console input/output mode acquisition and restoration, POSIX termios acquisition and restoration, bracketed-paste control, input decoding, Ctrl+C/Ctrl+D translation, native input EOF/error propagation, capture-control attachment, selected-output capability observation, output-profile observation and resize-observer construction.
- `lib/src/terminal_io.dart` routes the public native recipe through `TerminalEnvironment.nativeThemeDefault`. The environment owns the stable `NativeConsoleInputRelay`, prepares native capability facts before interaction resolution, invokes `acquireNativeConsoleInput` for each active input scope, records the active lease, exposes environment-mediated capture attachment, balances restoration, and treats nested acquisition as inert so the outer active-period lease remains authoritative.
- The relay buffers acquisition input that arrives before the session reader subscribes, permits sequential acquisition/session readers, and rejects overlapping readers as an ownership defect. This preserves early input without letting component code subscribe to stdin or console handles directly.
- Windows acquisition enables VT output and paste input only while acquired and restores the exact observed input/output modes afterwards. POSIX acquisition uses direct descriptor polling and termios restoration rather than Dart's process-wide stdin subscription, so cancelling one session does not close input for later sessions. Output profiles, colour disabling, geometry and resize facts are observed from the selected stdout/stderr object at acquisition time.
- Explicit rich interaction on a non-capable selected output is mapped to an unavailable outcome. Automatic interaction resolves to linear when rich is unavailable, including dumb-terminal and redirected-output cases.
- The per-component native acquisition duplication in `text_input.dart` was removed. The remaining direct-component compatibility route enters `TerminalEnvironment.nativeThemeDefault` and therefore uses the same environment-owned acquisition path; it is an internal compatibility adapter, not a behavioral bypass. The `usesNativeConsole` special-case symbol is absent from implementation code.
- Keypress capture no longer has a component-local `_CaptureControl`. `NativeConsoleCaptureControl` is owned by the acquisition layer and attached through the active environment lease, allowing Windows virtual-key/modifier records to be decoded without transferring terminal ownership to key-capture behavior.
- `lib/src/theme_session.dart` prepares automatic native interaction facts before acquisition. Automatic rich is selected only when the resolver has already chosen rich and screen-reader interaction is not required; explicit rich remains a refusal on incapable output rather than silently painting cursor-addressed output.

**Fixture and harness migration.**

- Every `test/*_native_app.dart` route audited in this change now uses the public barrel and public theme instances over `IoRecipe.native` (or, for the intentionally non-interactive numeric locale probe, `IoRecipe.scripted`). No native fixture imports `package:trelis/src`, `compat_api`, direct component constructors, supplied answers, or `usesNativeConsole`.
- `test/text_input_native_app.dart` is now only a compatibility-spelling shim into `runPublicTextInputScenario`; both spellings execute the same public implementation in `test/text_input_public_native_app.dart`. The `public-` prefix remains only so existing Windows, POSIX and workflow harnesses do not need scenario renames.
- The Windows text-input harness, key-capture harness, feedback harness, multiline ConPTY harness, POSIX PTY harness and platform-regression workflow were updated to describe and exercise the public theme/native-recipe route. The numeric locale-changing probe was split into `test/number_input_preferences_app.dart` because it needs controlled stream input while native lifecycle routes use `IoRecipe.native`. Linear help probes were corrected to use the exact `/help` command and reviewable transcript semantics rather than rich cursor-row restoration assumptions.
- The public API compile checker inventory now explicitly rejects the native lease/acquisition/relay/capture types and `acquireNativeConsoleInput` in addition to the existing hidden prompt/projection machinery.

**Actual verification results.**

- Full repository suite `dart test`: 6,401 tests passed, 4 skipped, no failures (`All tests passed!`). This includes the new native input relay regression coverage and the existing ownership/session/component suites.
- `dart analyze`: no issues found. `dart format`: 1,001 files checked/formatted with 0 final changes. `git diff --check`: clean.
- `dart run tool/check_public_api.dart`: positive public fixture accepted; direct constructors, invocation-level I/O/mode/session parameters, hidden concrete components, hidden projection machinery and the newly added hidden native acquisition symbols were all rejected; negative inventory finished `ok`.
- `dart run tool/check_issue_tracker.dart` before resolution: `Checked 225 Git-backed tracker files; no legacy local tracker remains.`
- Real Windows console text-input harness passes through public themes were observed for all 23 lifecycle scenarios: `rich`, `linear-cursor`, `linear-long`, `help-text-linear`, `help-text-rich`, `help-password-linear`, `help-password-rich`, `help-password-interrupt-linear`, `help-text-eof-rich`, `redirected`, `stdout`, `dumb-auto`, `dumb-rich`, `escape`, `interrupt`, `eof`, `error`, `repeat`, `concurrent`, `paste`, `unicode`, `session-retire`, `resize`; standard error is the fixture default, while `stdout` explicitly selects standard output and the concurrent/session-retire routes use deliberate test wrappers around the native output seam. Representative exact results include rich `alpha` with console state `503:7:25:1 -> 1008:7:25:1 -> 503:7:25:1`; dumb automatic `alpha` with state `503:7:25:1 -> 496:7:25:1 -> 503:7:25:1`; dumb explicit rich `unavailable:Rich interaction is unavailable on the selected output.`; stdout and redirected `alpha`; concurrent ownership `busy,alpha`; shared-writer retirement `retired`; Unicode `1f600`; and resize acceptance of the long default after the harness observed an idle width-change repaint, with acquisition state restored.
- The real Windows key-capture harness passed linear keybind capture (`Ctrl,B`), rich keybind capture (`Ctrl,B`) and native keypress observation (`observed:control+B`), with console state restored in each case.
- The real Windows feedback harness passed with the application result visible, live/final feedback coexisting on the console and the console input mode unchanged.
- The Windows ConPTY multiline harness passed all eight cases: `framed-command`, `typed-command`, `framed-multiline`, `editing`, `f1-modal-help`, `unassigned-function-key`, `application-navigation` and `rich-enter-ctrl-j`.
- Public native fixture smoke routes passed for the migrated autocomplete, colour, date, duration, filesystem, masked, multi-select, network, number, password, path, search-select, slider, sortable-select, tag, time, timezone, tree and URL/email families, plus the feedback, key-capture, multiline and text-input fixtures above. The Windows numeric-preference harness passed both the initial user-preference override probe and the changed-preference probe through the public scripted-theme route.
- PowerShell harness static syntax checks and Python harness compilation (`python -m py_compile test/posix_terminal_pty.py`) passed.

**Evidence limitations.** The real interactive evidence gathered in this session is Windows-only: the POSIX PTY harness was migrated and statically compiled, but no POSIX host, WSL distribution or Docker runtime was available here to execute it. POSIX acquisition therefore has unit/scripted coverage and updated harness coverage but not fresh real-PTY execution evidence in this Answer. The Windows evidence uses real attached consoles and ConPTY automation rather than manual Windows Terminal + NVDA qualification. Fixture smoke evidence is representative rather than an exhaustive pass through every scenario of every component family. Bracketed-paste behavior is directly covered by the text paste and ConPTY framed-paste cases; terminals that do not support the protocol retain the documented unframed-paste limitations. The legacy direct-component compatibility seam still exists until the later contraction ticket, but its native path now enters the same theme-owned environment acquisition machinery rather than owning native terminal state itself.
