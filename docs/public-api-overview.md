# Trelis public API overview

This repository is now a Dart package named **`trelis`**: a terminal prompting library with rich/linear interactions, structural themes, colour themes, scripted I/O, and explicit prompt outcomes.

There are **no HTTP/REST APIs** here. The public API is the Dart library export:

```dart
import 'package:trelis/trelis.dart';
```

The export barrel is `lib/trelis.dart`.

## Current project state

- Package: `trelis`
- Version: `1.0.0`
- Status: **official stable release**; accessibility remains unqualified because the interaction and colour release gates were waived, not passed
- Current architectural direction: separate component behavior from terminal ownership through theme-owned I/O environments and projection-based rendering.
- The package was renamed from `prompty` to `trelis`.

The main migration document is `docs/adaptive-theme-public-api-migration.md`.

## Core API shape

Everything starts with a **structural theme instance**:

```dart
import 'package:trelis/trelis.dart';

final theme = RailTheme();

final prompt = theme.textInput(
  'Name',
  initialValue: 'Ada',
  required: true,
);

final result = await prompt.prompt();

switch (result) {
  case Accepted<String>(:final value):
    print('Accepted: $value');
  case Cancelled<String>():
    print('Cancelled');
  case Interrupted<String>():
    print('Interrupted');
  case InputEnded<String>():
    print('Input ended');
  case Unavailable<String>(:final reason):
    print('Unavailable: $reason');
}
```

Important rules:

- Components are created through theme instances.
- `.prompt()` takes **no arguments**.
- I/O, interaction mode, colour, and environment configuration belong to the theme.
- There is no `theme.close()`.
- Terminal restoration happens automatically after the last active prompt/feedback participant.
- Static component factories and direct component constructors are no longer public API.

The central implementation is `StructuralTheme` in `lib/src/public_theme_api.dart`.

## 1. Structural theme APIs

There are **15 exported structural themes**:

```text
PlainTheme
RailTheme
AsciiTheme
DoubleTheme
ChevronTheme
ColonTheme
BoxTheme
BracketTheme
BlockTheme
BranchTheme
RoundTheme
LineTheme
MinimalTheme
FormTheme
LedgerTheme
```

They all expose the same component API. Constructors accept variations of:

```dart
RailTheme({
  io: IoRecipe.native(),
  interaction: const InteractionPreferences(),
  colors: const ColorPreferences(),
  selectionStyle: SingleSelectionStyle.circles,
  onResolved: myCallback,
  hints: myHints,
});
```

The structural theme controls layout/grammar, not the task type. So `RailTheme`, `BoxTheme`, `PlainTheme`, and the others all have `.textInput()`, `.select()`, `.spinner()`, and the rest of the shared component API.

## 2. Prompt handle APIs

Interactive component methods return a reusable typed handle:

```dart
final class ThemePrompt<T> {
  Future<PromptResult<T>> prompt();
  final PromptStructure structure;
}
```

Example:

```dart
final ThemePrompt<String> namePrompt = theme.textInput('Name');
final PromptResult<String> result = await namePrompt.prompt();
```

A prompt can be reused sequentially. Reusing it restarts from its configured initial value. Concurrent invocation of the same prompt is rejected.

Feedback has separate handle types:

```dart
final class ThemeFeedback {
  Future<void> present();
}

final class ThemeLiveFeedback<C extends ThemeLiveFeedbackControl> {
  Future<C> start();
}
```

## 3. Result APIs

Every interactive prompt resolves to `PromptResult<T>` with five distinguishable outcomes:

```text
Accepted<T>       — validated answer; carries value
Cancelled<T>      — user cancelled the prompt
Interrupted<T>    — user interrupted the whole prompt
InputEnded<T>     — input stream ended / EOF
Unavailable<T>    — prompt could not run; carries reason
```

Typical consumption:

```dart
final result = await theme.confirm('Continue?').prompt();

if (result case Accepted<bool>(value: true)) {
  // continue
}
```

## 4. Interactive component APIs

There are **34 interactive component families**. These are the current public methods.

### Text and secret entry

| Method | Result |
|---|---|
| `theme.textInput(label, ...)` | `ThemePrompt<String>` |
| `theme.password(label, ...)` | `ThemePrompt<String>` |
| `theme.multiline(label, ...)` | `ThemePrompt<String>` |

Common options include:

```text
initialValue
required
validate
maxLength
colors
instructions
supplementaryHelp
```

### Booleans and choices

| Method | Result |
|---|---|
| `theme.confirm(label, ...)` | `ThemePrompt<bool>` |
| `theme.checkbox(label, ...)` | `ThemePrompt<bool>` |
| `theme.toggle(label, ...)` | `ThemePrompt<bool>` |
| `theme.select<T>(label, choices, ...)` | `ThemePrompt<T>` |
| `theme.radio<T>(label, choices, ...)` | `ThemePrompt<T>` |
| `theme.multiSelect<T>(label, choices, ...)` | `ThemePrompt<List<T>>` |
| `theme.treeSelect<T>(label, nodes, ...)` | `ThemePrompt<T>` |
| `theme.sortableSelect<T>(label, choices, ...)` | `ThemePrompt<List<T>>` |
| `theme.autocomplete(label, suggestions: ...)` | `ThemePrompt<String>` |
| `theme.searchSelect<T>(label, choices, ...)` | `ThemePrompt<T>` |

Choices use:

```dart
Choice(value, label)
TreeNode(value, label, children: [...])
```

### Numeric, date, time, and formatted input

| Method | Result |
|---|---|
| `theme.slider(label, minimum: ..., maximum: ..., step: ...)` | `ThemePrompt<String>` |
| `theme.rangeSlider(label, minimum: ..., maximum: ..., step: ...)` | `ThemePrompt<(String, String)>` |
| `theme.numberInput(label, ...)` | `ThemePrompt<NumericAnswer?>` |
| `theme.portInput(label, ...)` | `ThemePrompt<int>` |
| `theme.timeInput(label, ...)` | `ThemePrompt<({int hour, int minute, int? second})>` |
| `theme.tagInput(label, ...)` | `ThemePrompt<List<String>>` |
| `theme.maskedInput(label, templates: ...)` | `ThemePrompt<MaskedValue>` |
| `theme.colorInput(label, ...)` | `ThemePrompt<ColorValue?>` |
| `theme.cronInput(label, profile: ...)` | `ThemePrompt<CronExpression>` |
| `theme.durationInput(label, durationMode: ...)` | `ThemePrompt<DurationValue>` |
| `theme.dateInput(label, ...)` | `ThemePrompt<CivilDate>` |
| `theme.timezoneSelect(label, ...)` | `ThemePrompt<String>` |

### Filesystem and network-shaped input

These are still terminal prompts, not network APIs.

| Method | Result |
|---|---|
| `theme.ipAddressInput(label, ...)` | `ThemePrompt<IPAddressValue>` |
| `theme.urlInput(label, allowedSchemes: ...)` | `ThemePrompt<String>` |
| `theme.emailInput(label, ...)` | `ThemePrompt<String>` |
| `theme.pathInput(label, ...)` | `ThemePrompt<String>` |
| `theme.filePicker(label, ...)` | `ThemePrompt<String>` |
| `theme.directoryPicker(label, ...)` | `ThemePrompt<String>` |

### Key capture

| Method | Result |
|---|---|
| `theme.keypress(label, ...)` | `ThemePrompt<KeyGesture>` |
| `theme.keybind(label, ...)` | `ThemePrompt<List<String>>` |
| `theme.joinedKeybind(label, ...)` | `ThemePrompt<String>` |

## 5. Feedback APIs

There are **4 feedback families**:

| Method | Handle |
|---|---|
| `theme.text(content, ...)` | `ThemeFeedback` |
| `theme.progress(label, ...)` | `ThemeLiveFeedback<ThemeProgressControl>` |
| `theme.spinner(label, ...)` | `ThemeLiveFeedback<ThemeSpinnerControl>` |
| `theme.multiSpinner(tasks, ...)` | `ThemeLiveFeedback<ThemeMultiSpinnerControl>` |

### Text feedback

```dart
await theme.text('Saved', kind: TextKind.success).present();
```

### Progress

```dart
final progress = await theme.progress('Downloading', total: 100).start();

progress.update(20);
progress.phase('Halfway there');
progress.setTotal(120, completed: 40);

await progress.finish(FeedbackOutcome.completed);
```

It also has convenience methods:

```dart
await progress.run((report) async {
  report(1);
  report(2);
  return 'done';
});

await progress.follow(streamOfCounts);
```

### Spinner

```dart
final spinner = await theme.spinner('Working').start();

spinner.update('Still working');

await spinner.finish(FeedbackOutcome.completed);
```

Convenience forms:

```dart
final value = await spinner.run(() async => doWork());

await spinner.follow(streamOfLabels);
```

### Multi-spinner

```dart
final tasks = await theme.multiSpinner(['build', 'test']).start();

tasks.update('build', TaskActivity.active, phase: 'Compiling');
tasks.finishTask('build', FeedbackOutcome.completed);

await tasks.run('test', () async => runTests());
await tasks.runAll({
  'build': () async => build(),
  'test': () async => test(),
});
```

## 6. I/O composition APIs

The narrow public composition type is `IoRecipe`.

### Native terminal

```dart
final theme = RailTheme(
  io: IoRecipe.native(),
);
```

Or select stderr:

```dart
final theme = RailTheme(
  io: IoRecipe.native(output: stderr),
);
```

If omitted, this is effectively the default:

```dart
RailTheme(); // uses native I/O
```

### Scripted input

```dart
final io = IoRecipe.scripted(
  input: Stream.value('Ada\n'),
  output: stdout,
  profile: const OutputProfile(colorDepth: ColorDepth.rgb),
  supportsRich: false,
);

final theme = RailTheme(io: io);
```

Important: this is **not** a supplied-answer shortcut. The input is still parsed as a stream: validation, help commands, editing, cancellation, and EOF semantics still apply.

### Custom embedded terminal

Advanced users can implement `IoAdapter`:

```dart
final io = IoRecipe.custom(
  createAdapter: () => MyEmbeddedTerminalAdapter(),
);
```

The adapter API exposes:

```dart
Stream<String> get input;
StringSink get output;
bool get supportsRich;
Map<String, String?> get environment;
TerminalLease acquire();
```

Optional adapter interfaces:

```text
IoAdapterOutputProfile
IoAdapterOwnershipIdentity
IoAdapterResizeObserver
```

Relevant file: `lib/src/terminal_io.dart`.

## 7. Interaction configuration APIs

Use `InteractionPreferences` on the theme:

```dart
final theme = RailTheme(
  interaction: const InteractionPreferences(
    mode: PromptMode.linear,
    screenReader: ScreenReaderPreference.automatic,
  ),
);
```

Relevant types:

```text
InteractionPreferences
ResolvedInteraction
PromptMode
ScreenReaderPreference
ScreenReaderObservation
TerminalLocality
```

`PromptMode` supports automatic, rich, and linear interaction. Screen-reader presentation forces linear interaction when enabled.

Relevant file: `lib/src/interaction_resolution.dart`.

## 8. Colour APIs

Colour has three layers:

1. Theme-level `ColorPreferences`
2. Structural theme light/dark defaults
3. Component-level `ComponentColors`

Example:

```dart
final theme = RailTheme(
  colors: const ColorPreferences(
    background: BackgroundPreference.automatic,
    colors: ComponentColors(
      roles: ColorRoleOverrides(
        accent: TerminalColor.rgb(120, 180, 255),
      ),
    ),
  ),
);
```

Per component:

```dart
final prompt = theme.textInput(
  'Name',
  colors: ComponentColors.palette(ColorThemes.paper),
);
```

Important types:

```text
TerminalColor
ColorTheme
ColorThemes
ColorPreferences
ComponentColors
ColorRoleOverrides
ResolvedColors
BackgroundPreference
BackgroundObservation
BackgroundVariant
```

`TerminalColor` constructors:

```dart
TerminalColor.terminalDefault()
TerminalColor.indexed(index)
TerminalColor.rgb(red, green, blue)
```

Built-in palettes live in `ColorThemes`, for example:

```text
ColorThemes.terminalDefault
ColorThemes.signal
ColorThemes.paper
ColorThemes.mainframe
ColorThemes.blueprint
ColorThemes.orchid
```

Relevant files:

- `lib/src/color_theme.dart`
- `lib/src/color_resolution.dart`
- `lib/src/color_theme_palettes.g.dart`

## 9. Output capability APIs

`OutputProfile` describes what an output can do:

```dart
const OutputProfile(
  cursor: CapabilitySupport.supported,
  alternateScreen: CapabilitySupport.automatic,
  styles: CapabilitySupport.supported,
  colorDepth: ColorDepth.indexed256,
  glyphs: GlyphSet.unicode,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
  ambiguousWidth: AmbiguousWidth.narrow,
);
```

Related public types:

```text
CapabilitySupport
ColorDepth
GlyphSet
AmbiguousWidth
OutputGeometry
OutputProfile
```

Relevant file: `lib/src/output_profile.dart`.

## 10. Important value and answer types

The public barrel exports the typed answer model, including:

```text
Choice<T>
TreeNode<T>
KeyGesture
KeyModifier
KeyGestureProvenance
CivilDate
DurationValue
DurationInputMode
ColorValue
CronExpression
CronProfile
CronPreview
CronPreviewConfig
CronPreviewStatus
CronCellFrame
DateCalendar
DateDigits
DateFieldOrder
IPAddressValue
MaskedValue
MaskTemplate
MaskSlot
MaskLiteral
MaskElement
MaskInterpretation
NumericAnswer
NumericConvention
NumericNegativePattern
PathTarget
TagStyle
InstructionDisplay
PromptMode
```

These are mostly immutable value/configuration types used by component methods and results.

## 11. What is intentionally not public API

Despite the many files under `lib/src/`, these are **internal implementation details**, not public authoring APIs:

- `projection_*` files
- prompt surfaces
- presentation projections
- direct component constructors
- `ThemeSession` construction
- concrete `IoEnvironment` construction
- renderer/session internals
- legacy compatibility constructors
- raw terminal ownership machinery

The public API is deliberately funneled through:

```dart
package:trelis/trelis.dart
```

The compile-checked external inventory is `fixtures/public_api_fixture/bin/positive.dart`. It proves what an external package can actually import and use.

## 12. Best orientation files

Read in this order:

1. `lib/trelis.dart` — public API barrel
2. `lib/src/public_theme_api.dart` — main theme/component API implementation
3. `README.md` — user-facing overview
4. `docs/adaptive-theme-public-api-migration.md` — migration guide
5. `fixtures/public_api_fixture/bin/positive.dart` — external compile fixture
6. `docs/issues/component-terminal-ownership/spec.md` — current architecture spec

Short version: **Trelis is now a theme-instance-based Dart terminal prompt library. The public API is `theme.<component>().prompt()` for input and `theme.<feedback>().present()/start()` for output. Everything else in `src/` is mostly implementation machinery unless explicitly exported by `lib/trelis.dart`.**
