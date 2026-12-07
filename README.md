# Trelis

<!-- Release channel: stable 1.0.2 -->

Trelis is a Dart library for building terminal prompts with a distinct
visual structure. Its fifteen structural themes turn the same editable,
typed prompt components into anything from a quiet plain-text conversation to
a framed form, branching configuration flow or diagnostic console. 

It is for
Dart developers building CLIs, setup flows, administration tools and other
terminal interfaces who want their prompts to feel like part of the
application. This README starts with the big picture—how structures,
components and terminal environments fit together—then provides quick starts,
configuration guidance and links to deeper references.

![Pub version](https://img.shields.io/pub/v/trelis.svg)
![Platform regression](https://github.com/louiss0/trelis/actions/workflows/platform-regression.yml/badge.svg)
![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)


![Trelis terminal prompt cycling through its structural themes](assets/brand/trelis-brand.gif)


## Contents

- [Concepts](#concepts)
- [Structural themes](#structural-themes)
- [Architecture](#architecture)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Component guide](#component-guide)
- [Examples and visual reference](#examples-and-visual-reference)
- [Recipes](#recipes)
- [Interaction contract](#interaction-contract)
- [Accessibility status](#accessibility-status)
- [Project handbook](#project-handbook)
- [FAQ](#faq)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## Concepts

A Trelis prompt separates the application's task, the component that performs
it, the structure that presents it and the terminal environment that runs it.
Keeping those concerns separate lets the same component behave consistently
across themes, output capabilities and interaction modes.

### Structural themes are presentation, not component types

A **structural theme** defines framing, symbols, spacing and where guidance
appears. A **colour theme** assigns colours to presentation roles. Neither
changes the task being performed.

`RailTheme.textInput()`, `BoxTheme.textInput()` and `PlainTheme.textInput()`
all collect a single-line string. Their layouts differ; their answer model
does not. Every structural theme exposes the same component methods.


| Concern     | Examples                                          | Where it belongs                        |
| ----------- | ------------------------------------------------- | --------------------------------------- |
| Task        | Ask for a name, choose a file, show progress      | Component method and its options        |
| Structure   | Rail framing, box drawing, plain output           | Structural theme instance               |
| Colour      | Semantic roles, light/dark palettes               | `ColorPreferences` or component colours |
| Interaction | Rich, linear, automatic; screen-reader preference | `InteractionPreferences` on the theme   |
| Terminal    | Native console, scripted stream, custom adapter   | `IoRecipe` on the theme                 |


The [glossary](GLOSSARY.md) defines the project's vocabulary, including prompt
surfaces, presentation projections, shared sessions, protected content and
live regions.

### A theme owns the active period

Construct a theme once and keep it for the active period of your application.
Its component methods create reusable prompt or feedback handles. Starting a
handle acquires the terminal; the last active component ending restores it.

```dart
final theme = RailTheme();
final prompt = theme.textInput('Name', initialValue: 'Ada');

// Each run uses the same configuration and starts from the initial value.
final first = await prompt.prompt();
final second = await prompt.prompt();
```

There is no public `theme.close()`. Concurrent invocations of the same prompt
are rejected; separate prompts can coordinate through the theme's shared
session.

### Every answer has an explicit outcome

Interactive prompts return `PromptResult<T>` with five layered outcomes:


| Outcome          | Meaning                                                      |
| ---------------- | ------------------------------------------------------------ |
| `Accepted<T>`    | The answer passed validation; carries the typed value        |
| `Cancelled<T>`   | The user cancelled the prompt                                |
| `Interrupted<T>` | The user interrupted the whole prompt                        |
| `InputEnded<T>`  | Input was exhausted or reached EOF; a draft is not submitted |
| `Unavailable<T>` | The prompt could not run; carries the reason                 |


Cancellation, interruption, EOF and unsupported interaction are not empty
strings or exceptions to reinterpret. They are distinct application outcomes.

### Rich and linear are two presentations of the same task

**Rich interaction** edits the active answer in place. **Linear interaction**
uses a sequential, reviewable transcript. Linear is not “non-interactive”: it
still asks for answers and applies the same validation and outcome semantics.

Automatic mode chooses rich interaction only when the output can support it.
Redirected output is sequential. `TERM=dumb` is not rich-capable, so explicitly
requesting rich interaction there returns `Unavailable` rather than emitting
cursor-control sequences.

## Structural themes

Structural themes are Trelis's main composition choice. Pick one for the way
your application asks questions; then use its component methods without
learning a different prompt API for each layout.


| Theme          | Visual grammar                                          | Best suited to                               |
| -------------- | ------------------------------------------------------- | -------------------------------------------- |
| `PlainTheme`   | Bare question, indentation and explicit text symbols    | Monochrome and minimal environments          |
| `RailTheme`    | A vertical spine links question, choices and help       | Sequential prompts and focused selections    |
| `AsciiTheme`   | ASCII-only question marks, indentation and status words | Restricted terminals and portable output     |
| `DoubleTheme`  | Double rules and reverse-video selection                | Strongly grouped decisions                   |
| `ChevronTheme` | A leading chevron keeps attention moving forward        | Fast setup and action-oriented flows         |
| `ColonTheme`   | Key:value field names and explicit hint prefixes        | Developer tools and diagnostics              |
| `BoxTheme`     | A square enclosure contains the whole interaction       | Contained forms and grouped decisions        |
| `BracketTheme` | A bracketed title above compact answers                 | Concise command-line interactions            |
| `BlockTheme`   | A filled uppercase label establishes hierarchy          | Decisive wizards and high-contrast workflows |
| `BranchTheme`  | A branching context line connects the options           | Nested configuration and hierarchical flows  |
| `RoundTheme`   | Rounded corners soften a complete enclosure             | Friendly forms with clear boundaries         |
| `LineTheme`    | A restrained rule separates question and answer         | Calm forms and long sessions                 |
| `MinimalTheme` | Conversational inline prompts with almost no frame      | Friendly defaults and lightweight flows      |
| `FormTheme`    | Uppercase labels, rules and a fixed left edge           | Configuration and dense data entry           |
| `LedgerTheme`  | Numbered steps, dotted rules and indented answers       | Repeatable setup and review-oriented forms   |


### Choose structure independently of colour and task

The structure does not dictate a palette or component. The same
`textInput`, `select`, `treeSelect` or `spinner` is available on every theme,
and each structure has authored light/dark colour defaults that can be replaced
through colour configuration.

Changing structure can be as small as changing the constructor:

```dart
final rail = RailTheme();
final boxed = BoxTheme();
final plain = PlainTheme();

// All three create the same kind of prompt with different presentation.
final fromRail = rail.textInput('Project name');
final fromBox = boxed.textInput('Project name');
final fromPlain = plain.textInput('Project name');
```

For applications that expose a user-selectable style, construct the chosen
theme at the composition boundary:

```dart
StructuralTheme themeFor(String style) => switch (style) {
  'box' => BoxTheme(),
  'branch' => BranchTheme(),
  'plain' => PlainTheme(),
  _ => RailTheme(),
};

final name = await themeFor(selectedStyle)
    .textInput('Project name', initialValue: 'my-app')
    .prompt();
```

Keep one selected theme for the active period rather than constructing a new
one for every question. Its instance owns shared I/O and coordinates feedback
with prompts.

### Compare structures before choosing

The [15 prompt structures](assets/prototype-themes/structures.html) page isolates
visual grammar from colour. It renders the same Select, TextInput, StepperForm
and MultiSpinner specimens under every structure, making it the fastest way to
compare framing, focus and guidance placement.

The [45-theme atlas](assets/prototype-themes/index.html) then combines those
structures with colour palettes. It is a visual reference, not a second API or
a catalog of additional components.

## Architecture

The public model follows one workflow:

```text
IoRecipe + interaction/colour preferences
                    │
                    ▼
            structural theme
                    │
        creates component blueprint
                    │
        prompt() / present() / start()
                    │
        shared session + I/O environment
                    │
     decoded input events → component behavior
                    │
       typed presentation projections
                    │
        theme-owned rendering + output
                    │
         typed result or feedback control
```

A theme creates and owns its concrete I/O environment. Component behavior does
not acquire terminals, detect output capabilities or own restoration. During a
run, the component receives decoded prompt input events and submits immutable,
display-safe presentation projections. Shared rendering machinery interprets
those projections using the structural theme's declarations.

This boundary matters for three reasons:

- Native, scripted and custom terminals share the same component semantics.
- Terminal acquisition and cleanup have one owner instead of being repeated
in every component.
- Tests can exercise behavior without conflating it with native console state.

The decision is recorded in
[ADR-0001](docs/adr/0001-separate-components-from-terminal-ownership.md).

### Terminal backend

Trelis uses its in-repository terminal/session backend with Dart FFI. For this
library's contract, it is a better fit than the evaluated Dart TUI 3.0.0
adapter: it owns the selected streams independently, exposes explicit EOF and
cancellation outcomes, checks and restores exact native state, supports
repeated sessions, and shares component semantics across rich and linear modes
without patching a general-purpose TUI runtime.

This is not a claim of universal superiority. Dart
TUI retains general rendering and stock-model advantages. Read the
[requirements-based comparison, limitations and archived patch
evidence](assets/terminal-backend.md).

## Quick start

Add the stable release to `pubspec.yaml`:

```yaml
dependencies:
  trelis: ^1.0.0
```

Then fetch dependencies:

```console
dart pub get
```

Create a theme, ask a question and handle all outcomes:

```dart
import 'package:trelis/trelis.dart';

Future<void> main() async {
  final theme = RailTheme();

  final prompt = theme.textInput(
    'Name',
    initialValue: 'Ada',
    required: true,
    validate: (text) =>
        text.contains('@') ? 'Enter a name, not an address.' : null,
  );

  final result = await prompt.prompt();

  switch (result) {
    case Accepted<String>(:final value):
      print('Hello, $value');
    case Cancelled<String>():
      print('Prompt cancelled.');
    case Interrupted<String>():
      print('Application interrupted.');
    case InputEnded<String>():
      print('No more input.');
    case Unavailable<String>(:final reason):
      print('Prompt unavailable: $reason');
  }
}
```

The public import is `package:trelis/trelis.dart`. Concrete component classes,
direct component constructors, session construction and projection machinery
are internal details, even though their implementations live under `lib/src/`.

## Configuration

Configuration belongs at composition time. A theme captures its I/O, mode,
colour and resolution preferences; `prompt()`, `present()` and `start()` take
no runtime configuration arguments.

### Theme constructor

All fifteen structural themes accept the same named arguments:

```dart
final theme = RailTheme(
  io: IoRecipe.native(),
  interaction: const InteractionPreferences(),
  colors: const ColorPreferences(),
  selectionStyle: SingleSelectionStyle.circles,
  onResolved: onResolved,
  hints: nativeHints,
);
```


| Argument         | Purpose                                   | Default behavior                    |
| ---------------- | ----------------------------------------- | ----------------------------------- |
| `io`             | Declarative terminal recipe               | `IoRecipe.native()`                 |
| `interaction`    | Mode and screen-reader preference         | Automatic resolution                |
| `colors`         | Background and whole-palette preference   | Structural theme's authored palette |
| `selectionStyle` | Single-choice selection presentation      | Theme default                       |
| `onResolved`     | Observe resolved theme configuration      | No callback                         |
| `hints`          | Supply immutable environment observations | Passive/default resolution          |


Collection arguments—choices, multi-select defaults, supplementary help and
multi-spinner task names—are snapshotted when the component is created. Later
mutation of the caller's collection does not change an existing prompt.

### I/O recipes

Use `IoRecipe` to select native terminal I/O, scripted streams or a custom
embedded terminal adapter:

```dart
// Native console; omit `io` for the same default.
final native = RailTheme(io: IoRecipe.native());

// Select standard error as the presentation output.
final stderrTheme = RailTheme(io: IoRecipe.native(output: stderr));

// Deterministic input and a captured output sink.
final scripted = RailTheme(
  io: IoRecipe.scripted(
    input: Stream.value('Ada\n'),
    output: stdout,
    profile: const OutputProfile(colorDepth: ColorDepth.rgb),
    supportsRich: false,
  ),
);

// Advanced embedded-terminal composition.
final embedded = RailTheme(
  io: IoRecipe.custom(createAdapter: () => MyEmbeddedTerminalAdapter()),
);
```

The default native recipe uses a handle-preserving native console transport and
re-observes the selected output's geometry and colour facts on each use. It
does not subscribe Dart's marker stream, so the session-owned background query
is unavailable; background resolution then uses the passive hint and dark
default. Custom adapters can declare output profile, ownership identity and
live resize observation through the exported optional adapter interfaces.

See the [public API overview](docs/public-api-overview.md#6-io-composition-apis)
for the `IoAdapter` port.

### Interaction preferences

```dart
final theme = RailTheme(
  interaction: const InteractionPreferences(
    mode: PromptMode.linear,
    screenReader: ScreenReaderPreference.automatic,
  ),
);
```

`PromptMode` supports automatic, rich and linear interaction. Screen-reader
presentation forces linear interaction when enabled. If automatic mode detects
output that cannot support a cursor-addressed screen, it falls back to linear;
explicit rich mode returns an `Unavailable` outcome instead.

### Colour precedence

Colour resolution has three layers:

1. The structural theme supplies authored light/dark defaults.
2. Theme-level `ColorPreferences` can select a background or replace the whole
 palette.
3. Component-level `ComponentColors` can replace a palette or override semantic
 roles for one component.

```dart
final theme = RailTheme(
  colors: const ColorPreferences(
    colors: ComponentColors(
      roles: ColorRoleOverrides(
        accent: TerminalColor.rgb(120, 180, 255),
      ),
    ),
  ),
);

final name = theme.textInput(
  'Name',
  colors: ComponentColors.palette(ColorThemes.paper),
);
```

An explicit whole palette replaces the structural default. An explicit
`ColorThemes.terminalDefault` retains terminal-native colour behavior. A
component override cannot change background selection, colour detection, query
control, I/O or mode.

When no background query ran, the theme consults `COLORFGBG` as a conservative
advisory hint. Only its exact two- or three-integer form is accepted, and only
well-known final values map: `0` means dark; `7` or `15` mean light. Explicit
background preferences and a bounded background query take precedence. A
non-empty `NO_COLOR` remains a hard restriction at the final output boundary.

### Output profiles

Custom and scripted recipes can declare output capabilities explicitly:

```dart
const profile = OutputProfile(
  cursor: CapabilitySupport.supported,
  alternateScreen: CapabilitySupport.automatic,
  styles: CapabilitySupport.supported,
  colorDepth: ColorDepth.indexed256,
  glyphs: GlyphSet.unicode,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
  ambiguousWidth: AmbiguousWidth.narrow,
);
```

The profile describes what the selected output can do; it is not a theme or an
interaction preference. In native use, the theme re-observes the selected
output rather than retaining an arbitrary application-supplied snapshot.

## Component guide

Every structural theme exposes **34 interactive component families** and **four
feedback families**. Components define the task; the selected structure defines
how that task looks. Interactive methods return reusable `ThemePrompt<T>`
handles; feedback methods return handles whose presentation is explicitly
presented, started, finished or stopped.


| Workflow               | Methods                                                                  | Answer type                                  |
| ---------------------- | ------------------------------------------------------------------------ | -------------------------------------------- |
| Text and secrets       | `textInput`, `password`, `multiline`                                     | `String`                                     |
| Booleans               | `confirm`, `checkbox`, `toggle`                                          | `bool`                                       |
| Single choice          | `select`, `radio`                                                        | `T`                                          |
| Multiple choice        | `multiSelect`                                                            | `List<T>`                                    |
| Hierarchical choice    | `treeSelect`                                                             | `T`                                          |
| Ordering               | `sortableSelect`                                                         | `List<T>`                                    |
| Search and suggestions | `autocomplete`, `searchSelect`                                           | `String` / `T`                               |
| Continuous values      | `slider`, `rangeSlider`                                                  | `String` / `(String, String)`                |
| Numbers                | `numberInput`                                                            | `NumericAnswer?`                             |
| Network-shaped values  | `portInput`, `ipAddressInput`, `urlInput`, `emailInput`                  | `int`, `IPAddressValue`, `String`            |
| Dates and time         | `dateInput`, `timeInput`, `durationInput`, `timezoneSelect`, `cronInput` | Typed value models                           |
| Structured entry       | `tagInput`, `maskedInput`, `colorInput`                                  | `List<String>`, `MaskedValue`, `ColorValue?` |
| Filesystem             | `pathInput`, `filePicker`, `directoryPicker`                             | `String`                                     |
| Key capture            | `keypress`, `keybind`, `joinedKeybind`                                   | `KeyGesture`, `List<String>`, `String`       |


Feedback methods are `text`, `progress`, `spinner` and `multiSpinner`. They
present information or an operation's state rather than requesting an answer.

For constructors, options, result types and typed value models, use the
[public API overview](docs/public-api-overview.md). The inventory in
[theme-components.md](assets/theme-components.md) describes names depicted in
the visual atlas; it is not a list of additional implemented APIs.

### Feedback lifecycle

```dart
await theme.text('Saved', kind: TextKind.success).present();

final spinner = await theme.spinner('Working').start();
spinner.update('Still working');
await spinner.finish(FeedbackOutcome.completed);
```

Use `finish()` when an operation has a truthful outcome and `stop()` when
presentation ends without one. Live feedback can remain active while a prompt
runs, sharing the same output and session. The final active component ending
restores terminal resources.

## Recipes

### Drive a prompt deterministically without bypassing behavior

Scripted input is a stream, not a supplied-answer shortcut:

```dart
import 'dart:io';
import 'package:trelis/trelis.dart';

Future<void> main() async {
  final io = IoRecipe.scripted(
    input: Stream.value('Ada\n'),
    output: stdout,
    profile: const OutputProfile(colorDepth: ColorDepth.rgb),
    supportsRich: false,
  );

  final result = await RailTheme(io: io)
      .textInput('Name', required: true)
      .prompt();

  if (result case Accepted<String>(:final value)) {
    print('Accepted: $value');
  }
}
```

The bytes still pass through input parsing, editing, validation, help commands
and EOF handling. Values can be rejected or interpreted as commands; only
completed lines submit; exhaustion produces `InputEnded`. For application
logic that already has an answer, use that value directly rather than faking
interaction.

### Show progress alongside an interactive prompt

```dart
final theme = RailTheme();

final download = await theme.progress('Downloading', total: 100).start();
final destination = await theme.textInput('Save as', initialValue: 'output.bin')
    .prompt();

download.update(100);
await download.finish(FeedbackOutcome.completed);

if (destination case Accepted<String>(:final value)) {
  print('Ready to save to $value');
}
```

Both handles belong to the same theme, so they coordinate one output lifetime
instead of competing as independent terminal writers.

### Embed Trelis in a custom terminal

Implement the exported `IoAdapter` port and return it from `IoRecipe.custom`.
The adapter supplies an input stream, output sink, rich capability, environment
and terminal lease. Optional interfaces expose output profile, ownership
identity and resize observation.

```dart
final theme = RailTheme(
  io: IoRecipe.custom(createAdapter: () => MyEmbeddedTerminalAdapter()),
);
```

Use this seam for embedded hosts or deterministic harnesses—not to construct
internal sessions or render projections yourself.

### Migrate from static factories and direct constructors

```dart
// Before: static construction and invocation-level configuration.
final name = await RailTheme.textInput(
  'Name',
  colors: ColorThemes.paper,
).prompt(source: SuppliedAnswer('Ada'), mode: PromptMode.linear);

// After: theme-owned composition and a parameterless run.
final theme = RailTheme(
  interaction: const InteractionPreferences(mode: PromptMode.linear),
);
final prompt = theme.textInput(
  'Name',
  colors: ComponentColors.palette(ColorThemes.paper),
);
final result = await prompt.prompt();
```

The package was renamed from `prompty` to `trelis`; the import is now
`package:trelis/trelis.dart`. Static component factories, public direct
component constructors, invocation-level I/O/session/mode configuration,
`SuppliedAnswer` and `SuppliedTags` are gone from the public surface. Read the
[theme-instance migration guide](docs/adaptive-theme-public-api-migration.md)
for the supported alternatives.

The older constructor seam survives for the internal component test suite. It
is documented in the [internal compatibility
reference](docs/internal-component-compatibility.md) and is **not** public
authoring usage or a compatibility promise.

## Interaction contract

### Editing, geometry and Unicode

Rich interaction displays a visible caret. Long answers scroll horizontally
with `<` and `>` markers for hidden text. A declared output geometry bounds
editing and wrapping within the narrower of that geometry and a documented
120-column total-width cap. Trelis never splits a grapheme to meet the bound.
Idle resize notifications reflow the painted line without editing the draft.

Trelis pins `termunicode` exactly at `0.2.0` (Unicode 16 table basis) behind its
own measurement adapter. Grapheme, width and property data must not shift
silently beneath an application because a transitive dependency allowed a newer
Unicode table. The exact constraint produces a `dart pub publish` warning; that
warning is an accepted tradeoff of the Unicode-data policy. Do not loosen the
pin without a new Unicode-data policy decision.

Character limits count grapheme clusters. Initial values and framed pasted text
normalize CRLF and CR to LF. EOF never submits a draft, and failed validation
retains it.

### Help and protected content

F1 opens component- and stage-specific help in rich interaction on capable
terminals; `/help` is the linear route. Escape dismisses temporary help and
restores the previous input view and caret before it cancels anything.

The compact primary-action/help hint is protected content.
`InstructionDisplay.hidden` suppresses optional editing guidance only, never
the route to help. Hidden-entry components keep F1 as that route because a
typed `/help` line is answer data there.

### Multiline, paste and line endings

In rich Multiline interaction, Enter inserts a newline into the draft (or
activates the focused action), and **Ctrl+J finishes the answer**. Ctrl+Enter
arrives as the same LF on the Windows console path.

Line endings are decoded input-event-locally. CRLF bytes delivered together in
one input event are treated as Enter's newline gesture; an LF delivered
separately from CR is the Ctrl+J finish gesture. CR state never persists across
input events, so a later Ctrl+J cannot be consumed by an earlier Enter.

Framed (bracketed) paste is the lossless route for multiline pasted text. CRLF
and CR inside a paste frame normalize to newline data and never finish the
answer. Paste frames are bounded to 4096 UTF-16 code units; oversized frames
are rejected as a unit. **Unframed paste cannot be distinguished from typing.**
If a terminal coalesces two physical keypresses into one unframed CRLF byte
pair, those bytes are indistinguishable from pasted CRLF data. Use bracketed
paste when multiline paste fidelity matters.

### Linear commands

Linear `/help` and `/cancel` are exact commands. Prefix either with `\` to
enter it literally, and double an initial backslash to enter one. Identified
framed paste is literal data and never executes commands.

## Accessibility status

Accessibility qualification rests on human assessment, not on the automated
tests alone. The independent interaction and colour release gates passed on
2026-12-06 by maintainer verdict; the earlier `1.0.0` waiver is superseded.

A focused human check of Password entry with real keyboard typing at one
historical revision completed both sessions without NVDA character or length
disclosure. That verifies one recorded Windows Terminal/NVDA configuration
only. See the [editable probe](assets/editable-probe.md) for evidence and
limitations.

## Project handbook

The repository includes the library, runnable component matrix, static theme
atlas, design documents, architecture decisions and a Git-backed issue tracker.
Use this section when working on Trelis itself rather than consuming it.

### Find the right document


| Goal                                        | Start here                                                                         |
| ------------------------------------------- | ---------------------------------------------------------------------------------- |
| Use the Dart API                            | [Public API overview](docs/public-api-overview.md)                                 |
| Understand terminology                      | [GLOSSARY.md](GLOSSARY.md)                                                         |
| Migrate an existing application             | [Theme-instance migration guide](docs/adaptive-theme-public-api-migration.md)      |
| Understand terminal ownership               | [ADR-0001](docs/adr/0001-separate-components-from-terminal-ownership.md)           |
| Review presentation architecture            | [Adaptive-theme implementation plan](docs/adaptive-theme-implementation-plan.md)   |
| Review accessibility design                 | [Adaptive-theme accessibility design](docs/adaptive-theme-accessibility-design.md) |
| Follow implementation work                  | [Git-backed issue tracker](docs/issues/)                                           |
| Check internal test-only component behavior | [Internal compatibility reference](docs/internal-component-compatibility.md)       |


Issues and specs are versioned Markdown under `docs/issues/<feature-slug>/`.
Each feature has a `spec.md` and numbered issue files under `issues/`. Claim,
resolution and gate updates are committed with the work; do not maintain a
second local-only tracker. See [docs/agents/issue-tracker.md](docs/agents/issue-tracker.md)
for the conventions.

### Verify the package

Use Dart SDK `^3.13.2`:

```console
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze
dart run tool/check_issue_tracker.dart
dart run tool/check_doc_links.dart
dart run tool/check_public_api.dart
dart test --reporter expanded
```

The external public API checker analyzes a positive fixture against only
`package:trelis/trelis.dart` and requires negative cases to produce their
expected diagnostics. Windows native console regressions can also be run with
the PowerShell scripts in `test/`, including `text_input_windows.ps1`.

### Release status and evidence

Trelis `1.0.1` is the official stable release, using the theme-instance public
API described in this README. The independent interaction and colour release
gates passed on 2026-12-06 by maintainer verdict, superseding the scoped
`1.0.0` waiver.

The prerelease `dart pub publish --dry-run` output is retained as historical
evidence in the
[publish dry-run evidence](assets/evidence/release-readiness/publish-dry-run.md),
including accepted packaging warnings. That output is evidence only, not
authorization to publish. The repository intentionally keeps its Git-based
`docs/` tracker even though it produces a documentation-directory publish
warning.

The [release-candidate workflow](.github/workflows/release-candidate.yml) runs
the platform regression battery, then validates version, changelog, tag,
release-channel agreement, release-gate status and the publish dry run. It
uploads the summary and complete dry-run output as evidence and never publishes
to pub.dev. Actions artifacts are transient; archive evidence under
`assets/evidence/` before using a run as the permanent record of a release
decision.

### Archived prototypes

- Branch: `prototype/cli-theme-atlas`
- Commit: `8483a5a343bb595fdbeb3b3b5881e5233c285e90`

That commit preserves both backend trials, their real Windows-console tests and
the locally patched Dart TUI snapshot. Main retains only the visual references
and the conclusions needed for implementation.

## FAQ

### Is Trelis a UI framework or a terminal renderer?

It is a prompting library. It supplies task-oriented components, structural and
colour themes, and terminal lifecycle management. It does not provide a general
widget tree, screen manager or application framework.

### Why must I construct a theme instead of calling a component factory?

The theme owns one I/O environment and the active period shared by prompts and
feedback. That gives terminal acquisition, capability resolution and cleanup a
single owner while keeping component behavior reusable and testable.

### Do I need to close the theme?

No. Terminal resources are restored automatically after the last active prompt
or feedback participant ends. There is intentionally no public `close()`.

### Can I pass an answer directly to `prompt()`?

No. `prompt()` takes no arguments. Use `IoRecipe.scripted` to exercise real
input behavior deterministically, or use application logic directly when no
interaction is needed. Scripted input is not equivalent to the removed
supplied-answer shortcut.

### Does linear mode work without a terminal?

Linear prompts still require an input stream and output sink. A scripted recipe
is the explicit way to provide them. Automatic mode falls back to linear for
non-capable output, but input exhaustion still produces `InputEnded`.

### Does rich mode imply accessibility?

No. Rich describes in-place presentation. Accessibility qualification comes
from the human release-gate assessment, not from the interaction mode.

## Troubleshooting

### `Unavailable` in rich mode

**Likely cause:** the output cannot support cursor-addressed interaction, for
example because it is redirected or `TERM=dumb`.

**Resolution:** use `PromptMode.linear`, leave the mode automatic, or select a
capable terminal. Do not disable rich behavior by forcing escape sequences into
a sequential stream.

### A scripted prompt returns `InputEnded`

**Likely cause:** the stream ended before a completed line submitted an answer.

**Resolution:** provide the line ending expected by the interaction, such as
`Stream.value('Ada\n')`. Remember that validation can reject a value and that
stream exhaustion never submits a draft.

### Multiline paste finishes or corrupts the answer

**Likely cause:** the terminal sent unframed paste, whose bytes are interpreted
as key gestures.

**Resolution:** use a terminal that supports bracketed paste and keep the paste
frame intact. Use Ctrl+J to finish rich Multiline input; Enter inserts a newline.

### `/help` becomes answer data

**Likely cause:** the component uses literal or hidden entry, where typed help
text is answer data.

**Resolution:** use F1 in capable rich interaction. In linear command-aware
components, ensure `/help` is the exact whole-line command.

### Colour output is missing or differs from the atlas

**Likely cause:** `NO_COLOR`, a terminal-native palette, background resolution,
or the selected output's colour depth is affecting presentation.

**Resolution:** check the final-output restriction and colour precedence before
changing component roles. The static atlas is a visual reference, not evidence
of real-terminal colour quality.

### Native regression tests fail locally

**Likely cause:** the test requires a real Windows console or a correctly
configured POSIX pseudoterminal.

**Resolution:** run the platform-specific harness rather than only `dart test`.
Use CI's Windows and POSIX jobs for comparable native lifecycle coverage, and
inspect the uploaded failure artifacts for terminal state and transcripts.

## License

MIT; see [LICENSE](LICENSE).