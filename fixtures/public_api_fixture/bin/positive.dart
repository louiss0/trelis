// External-package positive fixture: only the public barrel is imported.
import 'dart:async';
import 'dart:io';

import 'package:trelis/trelis.dart';

void exercise(StructuralTheme theme, List<Object> sink) {
  final ThemePrompt<String> text = theme.textInput('Name');
  final ThemePrompt<String> secret = theme.password('Secret');
  final ThemePrompt<String> multiline = theme.multiline('Notes');
  final ThemePrompt<bool> confirm = theme.confirm('Proceed?');
  final ThemePrompt<bool> checkbox = theme.checkbox('Accept');
  final ThemePrompt<bool> toggle = theme.toggle('Enable');
  final ThemePrompt<int> select = theme.select<int>('Choice', [Choice(1, 'A')]);
  final ThemePrompt<int> radio = theme.radio<int>('Choice', [Choice(1, 'A')]);
  final ThemePrompt<List<int>> multi = theme.multiSelect<int>('Choices', [
    Choice(1, 'A'),
  ]);
  final ThemePrompt<String> slider = theme.slider(
    'Volume',
    minimum: '0',
    maximum: '10',
    step: '1',
  );
  final ThemePrompt<(String, String)> range = theme.rangeSlider(
    'Window',
    minimum: '0',
    maximum: '10',
    step: '1',
  );
  final ThemePrompt<int> tree = theme.treeSelect<int>('Tree', [
    TreeNode(1, 'A'),
  ]);
  final ThemePrompt<({int hour, int minute, int? second})> time = theme
      .timeInput('Time');
  final ThemePrompt<List<String>> tags = theme.tagInput('Tags');
  final ThemePrompt<String> autocomplete = theme.autocomplete(
    'Package',
    suggestions: (_) async => const ['Ada'],
  );
  final ThemePrompt<int> search = theme.searchSelect<int>('Find', [
    Choice(1, 'A'),
  ]);
  final ThemePrompt<List<int>> order = theme.sortableSelect<int>('Order', [
    Choice(1, 'A'),
  ]);
  final ThemePrompt<MaskedValue> masked = theme.maskedInput(
    'Code',
    templates: [
      MaskTemplate('digit', [MaskSlot('d', (v) => v == '1')]),
    ],
  );
  final ThemePrompt<NumericAnswer?> number = theme.numberInput('Count');
  final ThemePrompt<int> port = theme.portInput('Port');
  final ThemePrompt<IPAddressValue> ip = theme.ipAddressInput('Address');
  final ThemePrompt<String> url = theme.urlInput(
    'URL',
    allowedSchemes: {'https'},
  );
  final ThemePrompt<String> email = theme.emailInput('Email');
  final ThemePrompt<ColorValue?> color = theme.colorInput('Color');
  final ThemePrompt<CronExpression> cron = theme.cronInput(
    'Schedule',
    profile: CronProfile.unix,
  );
  final ThemePrompt<String> timezone = theme.timezoneSelect('Zone');
  final ThemePrompt<String> path = theme.pathInput('Path');
  final ThemePrompt<String> file = theme.filePicker('File');
  final ThemePrompt<String> directory = theme.directoryPicker('Directory');
  final ThemePrompt<List<String>> files = theme.filesPicker('Files');
  final ThemePrompt<KeyGesture> key = theme.keypress('Shortcut');
  final ThemePrompt<List<String>> keybind = theme.keybind('Sequence');
  final ThemePrompt<String> joined = theme.joinedKeybind('Sequence');
  final ThemePrompt<DurationValue> duration = theme.durationInput(
    'Span',
    durationMode: DurationInputMode.elapsed,
  );
  final ThemePrompt<CivilDate> date = theme.dateInput('Date');
  final ThemeFeedback feedback = theme.text('Done');
  final ThemeLiveFeedback progress = theme.progress('Work');
  final ThemeLiveFeedback spinner = theme.spinner('Work');
  final ThemeLiveFeedback multiSpinner = theme.multiSpinner(['build', 'test']);

  sink.addAll([
    text,
    secret,
    multiline,
    confirm,
    checkbox,
    toggle,
    select,
    radio,
    multi,
    slider,
    range,
    tree,
    time,
    tags,
    autocomplete,
    search,
    order,
    masked,
    number,
    port,
    ip,
    url,
    email,
    color,
    cron,
    timezone,
    path,
    file,
    directory,
    files,
    key,
    keybind,
    joined,
    duration,
    date,
    feedback,
    progress,
    spinner,
    multiSpinner,
  ]);
}

/// An external custom adapter using every optional adapter interface. The
/// fixture only needs the types to compile as intentional public API.
final class EmbeddedAdapter
    implements
        IoAdapter,
        IoAdapterOutputProfile,
        IoAdapterOwnershipIdentity,
        IoAdapterResizeObserver {
  final StringBuffer sink = StringBuffer();
  var acquired = 0;
  var restored = 0;

  @override
  Stream<String> get input => const Stream<String>.empty();

  @override
  StringSink get output => sink;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {'TERM': 'xterm-256color'};

  @override
  TerminalLease acquire() {
    acquired++;
    return TerminalLease(() => restored++);
  }

  @override
  OutputProfile get outputProfile => const OutputProfile(
    cursor: CapabilitySupport.supported,
    colorDepth: ColorDepth.rgb,
  );

  @override
  Object get ownershipIdentity => this;

  @override
  TerminalResizeObserver get resizeObserver => const EmbeddedResizeObserver();
}

final class EmbeddedResizeObserver implements TerminalResizeObserver {
  const EmbeddedResizeObserver();

  @override
  Stream<void> get notifications => const Stream<void>.empty();

  @override
  ({int columns, int rows})? readDimensions() => (columns: 80, rows: 24);

  @override
  Duration get fallbackInterval => const Duration(seconds: 1);
}

/// Compile references proving every intended public result, feedback,
/// preference, observation, composition and control type is nameable from
/// outside the package. Constructing a handful of result values proves the
/// constructors remain callable; the type literals prove every other
/// intentional type is exported through the barrel.
void referencePublicTypes(List<Object> sink) {
  // Result types produced by prompt invocation, including construction of
  // the concrete outcomes an application switches over.
  final PromptResult<String> accepted = Accepted('answer');
  final PromptResult<String> cancelled = Cancelled<String>();
  final PromptResult<String> interrupted = Interrupted<String>();
  final PromptResult<String> ended = InputEnded<String>();
  final PromptResult<String> unavailable = Unavailable<String>('reason');
  sink.addAll([accepted, cancelled, interrupted, ended, unavailable]);
  sink.addAll(<Type>[
    // Prompt handles, feedback handles and live-feedback controls.
    ThemePrompt<String>,
    ThemeFeedback,
    ThemeLiveFeedback<ThemeProgressControl>,
    ThemeLiveFeedbackControl,
    ThemeProgressControl,
    ThemeSpinnerControl,
    ThemeMultiSpinnerControl,
    StructuralTheme,
    // Colour and output description types.
    TerminalColor,
    ColorTheme,
    CapabilitySupport,
    ColorDepth,
    GlyphSet,
    AmbiguousWidth,
    OutputGeometry,
    OutputProfile,
    // Structure glyph declaration types.
    PromptStructure,
    StructureGlyphs,
    EnclosureGlyphs,
    StageEvent,
    HeadingGlyphs,
    // Recipe, adapter, lease and compatibility composition types.
    IoAdapter,
    IoAdapterOutputProfile,
    IoAdapterOwnershipIdentity,
    IoAdapterResizeObserver,
    IoRecipe,
    TerminalLease,
    TerminalOwnershipIdentity,
    TerminalResizeObserver,
    TerminalRestorationException,
    TerminalSessionCleanupException,
    // Colour resolution inputs and results.
    BackgroundObservation,
    BackgroundPreference,
    BackgroundVariant,
    ColorPreferences,
    ColorRoleOverrides,
    ComponentColors,
    ResolvedColors,
    // Interaction resolution inputs and results.
    InteractionPreferences,
    ResolvedInteraction,
    ScreenReaderObservation,
    ScreenReaderPreference,
    TerminalLocality,
    // Help, session-state and hint observation types.
    SingleSelectionStyle,
    ThemeInteractionState,
    ThemeResolvedCallback,
    ContainerObservation,
    HintPlatform,
    NativeHintObservations,
    RemoteSessionObservation,
    // Component answer and value types.
    Accepted<String>,
    Cancelled<String>,
    Choice<int>,
    CivilDate,
    ColorValue,
    HexColorValue,
    HslColorValue,
    CronCellFrame,
    CronExpression,
    CronPreview,
    CronPreviewConfig,
    CronPreviewStatus,
    CronProfile,
    DateCalendar,
    DateDigits,
    DateFieldOrder,
    DurationInputMode,
    DurationValue,
    IPAddressValue,
    InputEnded<String>,
    InstructionDisplay,
    Interrupted<String>,
    KeyGesture,
    KeyGestureProvenance,
    KeyModifier,
    MaskElement,
    MaskInterpretation,
    MaskLiteral,
    MaskSlot,
    MaskTemplate,
    MaskedValue,
    NumericAnswer,
    NumericConvention,
    NumericNegativePattern,
    NamedColorValue,
    RgbColorValue,
    PathTarget,
    PromptMode,
    PromptResult<String>,
    TagStyle,
    TreeNode<int>,
    Unavailable<String>,
    // Feedback authoring and outcome types.
    FeedbackClock,
    FeedbackLine,
    FeedbackOutcome,
    FeedbackRenderer,
    FeedbackState,
    FeedbackTimer,
    TaskActivity,
    TextKind,
  ]);
}

/// The invocation seam is parameterless and typed: prompt invocation returns
/// the typed result future, feedback presentation returns completion, and
/// live feedback start returns the typed control handle.
void invocationSeam(StructuralTheme theme, List<Object> sink) {
  final Future<PromptResult<String>> text = theme.textInput('Name').prompt();
  final Future<PromptResult<bool>> confirm = theme.confirm('Proceed?').prompt();
  final Future<PromptResult<KeyGesture>> key = theme.keypress('Key').prompt();
  final Future<PromptResult<List<String>>> tags = theme
      .tagInput('Tags')
      .prompt();
  final Future<void> presented = theme.text('done').present();
  final Future<ThemeProgressControl> progress = theme.progress('job').start();
  final Future<ThemeSpinnerControl> spinner = theme.spinner('job').start();
  final Future<ThemeMultiSpinnerControl> multi = theme.multiSpinner([
    'a',
  ]).start();
  sink.addAll([text, confirm, key, tags, presented, progress, spinner, multi]);
}

void main() {
  final io = IoRecipe.scripted(
    input: const Stream<String>.empty(),
    output: stdout,
  );
  // Native and custom declarative recipes are intentional composition API.
  final native = IoRecipe.native();
  final nativeStderr = IoRecipe.native(output: stderr);
  final embedded = EmbeddedAdapter();
  final custom = IoRecipe.custom(createAdapter: EmbeddedAdapter.new);
  final customClosing = IoRecipe.custom(
    createAdapter: () => embedded,
    closeInput: () {},
  );
  final recipes = <IoRecipe>[io, native, nativeStderr, custom, customClosing];
  stdout.writeln('${recipes.length} recipes');
  // Themes compose declaratively through every recipe variant.
  final composed = <StructuralTheme>[
    PlainTheme(io: native),
    PlainTheme(io: nativeStderr),
    PlainTheme(io: custom),
    PlainTheme(io: customClosing),
  ];
  stdout.writeln('${composed.length} recipe-composed themes');
  final themes = <StructuralTheme>[
    PlainTheme(io: io),
    RailTheme(io: io),
    AsciiTheme(io: io),
    DoubleTheme(io: io),
    ChevronTheme(io: io),
    ColonTheme(io: io),
    BoxTheme(io: io),
    BracketTheme(io: io),
    BlockTheme(io: io),
    BranchTheme(io: io),
    RoundTheme(io: io),
    LineTheme(io: io),
    MinimalTheme(io: io),
    FormTheme(io: io),
    LedgerTheme(io: io),
  ];
  final sink = <Object>[];
  for (final theme in themes) {
    exercise(theme, sink);
  }
  referencePublicTypes(sink);
  invocationSeam(themes.first, sink);
  stdout.writeln('${themes.length} themes, ${sink.length} public members');
}
