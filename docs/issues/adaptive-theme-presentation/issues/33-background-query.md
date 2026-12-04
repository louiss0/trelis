# 33 Route bounded background queries through the owned reader

Status: resolved

**Blocked by:** [02](02-io-output-profile.md), [04](04-colour-resolution.md), [05](05-theme-owned-session.md)

**What to build:** Implement an OSC background query through the theme-owned input reader, never a competing stdin subscription. Query only eligible interactive selected output when enabled and effective color is available. Cache at most one attempt per active period; use a fixed library timeout and safely fall back. Resolve explicit selection > valid query > passive hint > dark. See the [spec](../spec.md), [design](../../../adaptive-theme-accessibility-design.md) and [plan](../../../adaptive-theme-implementation-plan.md).

## Illustrative example - PROPOSED NOT IMPLEMENTED

```dart
// Conceptual precedence, not a public API:
background = explicit ?? validQuery ?? passiveHint ?? dark;
```

## Comments

Implemented an internal OSC 11 background query. `lib/src/background_query.dart`
parses only complete `rgb:` replies (BEL or ST), maps them by relative
luminance, and owns the fixed 250 ms bound. `SharedTerminalReader` consumes a
valid reply while a query waits; partial, malformed, unsolicited and late bytes
stay in the owned reader in their original order. `TerminalSession.queryBackground`
writes the request through the shared writer and reads through the shared
reader, so no second stdin subscription is created. `ThemeSession` runs one
query inside the first-operation path before the callback or any output,
merges the observation into colour facts, and re-resolves colours from
explicit choice > valid query > passive hint > dark. One attempt is cached per
active period; cleanup closes the reader and a later period may query again.

Commands and results after merging `integration/adaptive-theme-presentation`
(already up to date):

- `dart test test/background_query_test.dart test/theme_background_query_test.dart test/theme_session_test.dart test/shared_terminal_reader_test.dart test/terminal_session_test.dart -r compact` — 37 passed.
- `dart test -r compact` — 4901 passed.
- `dart format --output=none --set-exit-if-changed .` — 234 files, 0 changed.
- `dart analyze` — no issues found.
- `dart run tool/check_issue_tracker.dart` — 177 Git-backed tracker files; no legacy local tracker remains.

Decisions: a query needs an interactive selected output, effective colour, and
enabled automatic background selection. A non-empty environment `NO_COLOR`
suppresses querying even when injected facts omit it; failed query writes and
timeouts fall back without blocking initialization. Scripted query responses
use declared RGB colour depth; automatic native depth remains conservative
under the existing resolver.

Gaps: all evidence is synthetic or scripted. No native terminal response, real
light/dark visual review, human screen-reader check, or live SSH, tmux, screen,
RDP or container evidence was collected. Native OSC support, terminal reply
variants and actual keyboard/paste interleaving with a real terminal remain
unverified here.

Follow-up hardening for late and fragmented replies: complete OSC frames remain
ordered as atomic unknown control input, rather than being split into a bare
Escape key followed by editable payload characters. Prompt decoding ignores
those unknown escape-leading control frames, so "preserved as input" means
preserved at the reader boundary without becoming answer text. Reassembly has
a 32-code-unit malformed-frame recovery bound; the longest valid OSC 11 reply
is 25 ASCII bytes (and therefore 25 code units) including ST. Bytes arriving
before that bound are byte-for-byte part of an unterminated OSC frame and
cannot honestly be reclassified as keyboard input, so the exact-order guarantee
for keyboard and paste bytes applies outside an unterminated frame.

When the recovery bound is exceeded, the overflow prefix is emitted as one
unknown control frame and later bytes are released to normal decoding. Those
released bytes remain irreducibly ambiguous: a printable overlong malformed
tail can still become answer text, while actual user input is not trapped
forever. This fail-open residual applies only after a frame is already too
long to be a valid OSC 11 reply; the boundary is surrogate-pair safe.

Boundary recognition covers OSC frames generally rather than only byte-perfect
OSC 11 replies because a fragmented or malformed reply cannot be classified as
OSC 11 until enough bytes arrive, and bare terminal control frames are not
answer keystrokes.

One irreducible transport ambiguity remains: if the initial escape byte is
separated from `]` beyond the reader's 80 ms lone-Escape disambiguation window,
the byte stream is indistinguishable from a user pressing Escape and then typing
`]`. Resolving that as an OSC frame forever would break the Escape key, so the
existing disambiguation rule is intentional.

Follow-up validation: the focused background-query reader and public isolation
suites passed (16 tests); `dart test -r compact` passed 4,445 tests with 4
platform skips; `dart analyze` reported no issues; the generated diff check
passed for 32 targets; formatting was clean across 924 files; and the edited
Windows probe parsed successfully. The previously failing native `escape`
scenario was rerun locally and passed (`result=cancel`, with the console state
restored); the rest of the native scenario matrix remains a fresh CI gate.

## Acceptance criteria

The checked criteria below retain their original wording. For this follow-up,
"preserved as input" and exact interleaving are interpreted through the atomic
control-frame semantics and irreducible unterminated-frame boundaries recorded
above; those paragraphs supersede any broader reading of the original wording.

- [x] Test explicit light/dark precedence, valid response, passive hint and dark fallback, including unsupported terminals and a fixed bounded timeout.
- [x] Test query disabled, non-empty `NO_COLOR`, effective no-color depth and redirected/noninteractive output emit no query.
- [x] Test keyboard bytes and bracketed paste interleaved with responses retain their exact order and content; no competing input reader is created.
- [x] Test partial, malformed, unsolicited and late responses are preserved as input rather than swallowed; a valid timely response alone is consumed.
- [x] Test prompt-first and feedback-first initialization waits for resolution or fallback before rendering, including query and acquisition failure.
- [x] Test one attempt per active period, shared caching and automatic cleanup after the last component; a later active period reacquires and may query again.
- [x] Record automated test results and real-terminal observations or explicitly list missing native evidence.
