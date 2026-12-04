import 'package:trelis/trelis.dart';
import 'package:trelis/src/text_input.dart';

import 'support/structural_theme_fixture.dart';

/// One public component's real render/task path for a structural theme.
///
/// The matrix is the whole public interactive surface (34 components), not a
/// family sample: a structure that frames one choice list but not another is a
/// defect this matrix has to catch. A case supplies display input for both
/// interaction modes and, where a component's linear command set differs from
/// its rich key set, the rich spelling separately.
class ThemeMatrixCase {
  const ThemeMatrixCase(
    this.name,
    this.label,
    this.answer,
    this.run, {
    this.richAnswer,
    this.outcome,
  });

  /// The component name, used as the test name.
  final String name;

  /// The label the component must present as its stage heading.
  final String label;

  /// Input that completes the task in linear output.
  final String answer;

  /// Input that completes the task in rich output, when it differs.
  final String? richAnswer;

  /// A reported outcome or notice that must be presented outside a closed
  /// frame, never swallowed as a body row of a frame left open.
  final String? outcome;

  /// Runs the component's real task through its public theme instance.
  final Future<Object?> Function(StructuralTheme theme) run;

  /// The input spelling this case needs in [mode].
  String answerFor(PromptMode mode) =>
      mode == PromptMode.rich ? (richAnswer ?? answer) : answer;
}

/// The interactive components, each with a real render/task path per structure
/// and mode.
///
/// The case table is shared by the per-ticket framing suites and the
/// consolidated theme matrix, so a new component or a new structure is added
/// once and both proofs cover it. [pickerBase] is read when a case runs, not
/// when the table is built, because the fixture directory is created in
/// `setUpAll`.
List<ThemeMatrixCase> themeMatrixCases({
  required String Function() pickerBase,
}) => [
  ThemeMatrixCase(
    'TextInput',
    'Deployment target',
    'Ada\r',
    (theme) => theme.textInput('Deployment target').prompt(),
  ),
  ThemeMatrixCase(
    'Password',
    'Passphrase',
    'secret\rsubmit\r',
    (theme) => theme.password('Passphrase').prompt(),
  ),
  ThemeMatrixCase(
    'Confirm',
    'Decision',
    'yes\r',
    (theme) => theme.confirm('Decision').prompt(),
    richAnswer: 'y\r',
    outcome: 'Accepted: Yes.',
  ),
  ThemeMatrixCase(
    'Checkbox',
    'Terms',
    'yes\r',
    (theme) => theme.checkbox('Terms').prompt(),
    richAnswer: 'y\r',
  ),
  ThemeMatrixCase(
    'Toggle',
    'Cache',
    'yes\r',
    (theme) => theme.toggle('Cache').prompt(),
    richAnswer: 'y\r',
  ),
  ThemeMatrixCase(
    'Multiline',
    'Notes',
    'abc\r/done\r',
    (theme) => theme.multiline('Notes').prompt(),
    richAnswer: 'abc\t\r',
  ),
  ThemeMatrixCase(
    'Select',
    'Choice',
    '2\r',
    (theme) => theme.select<String>('Choice', [
      Choice('a', 'First'),
      Choice('b', 'Second'),
    ]).prompt(),
    richAnswer: '\x1b[B\r',
    outcome: 'Accepted: Second.',
  ),
  ThemeMatrixCase(
    'Radio',
    'Signal',
    '2\r',
    (theme) => theme.radio<String>('Signal', [
      Choice('a', 'Red'),
      Choice('b', 'Green'),
    ]).prompt(),
    richAnswer: '\x1b[B\r',
    outcome: 'Accepted: Green.',
  ),
  ThemeMatrixCase(
    'MultiSelect',
    'Choices',
    '2\r1\r/done\r',
    (theme) => theme.multiSelect<String>('Choices', [
      Choice('a', 'Alpha'),
      Choice('b', 'Beta'),
    ]).prompt(),
    richAnswer: '\x1b[B \x1b[A \r',
    outcome: 'Beta: checked.',
  ),
  ThemeMatrixCase(
    'Slider',
    'Volume',
    '\x7f\x7f\x7f0.6\r',
    (theme) => theme
        .slider(
          'Volume',
          minimum: '0',
          maximum: '1',
          step: '0.2',
          initialValue: '0.4',
        )
        .prompt(),
    richAnswer: '\x1b[C\t\t\r',
  ),
  ThemeMatrixCase(
    'RangeSlider',
    'Window',
    '\x7f2\r\x7f8\r\r',
    (theme) => theme
        .rangeSlider(
          'Window',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialLower: '3',
          initialUpper: '5',
          minimumGap: '2',
        )
        .prompt(),
    richAnswer: '\x1b[C\t\x1b[C\t\t\t\r',
  ),
  ThemeMatrixCase(
    'TreeSelect',
    'Tree',
    '/choose\r2\r',
    (theme) => theme.treeSelect<String>('Tree', [
      TreeNode('a', 'A'),
      TreeNode('b', 'B'),
    ], defaultValue: 'b').prompt(),
    richAnswer: '\r',
    outcome: 'Accepted: B.',
  ),
  ThemeMatrixCase(
    'SortableSelect',
    'Order',
    '/move\r2\r1\r/done\r',
    (theme) => theme.sortableSelect<String>('Order', [
      Choice('a', 'A'),
      Choice('b', 'B'),
    ]).prompt(),
    richAnswer: ' \x1b[B\r\r',
    outcome: 'moved to position ',
  ),
  ThemeMatrixCase(
    'TimeInput',
    'Time',
    '\r',
    (theme) => theme.timeInput('Time', initialValue: '23:59').prompt(),
    richAnswer: '+\t+\t\t\r',
  ),
  ThemeMatrixCase(
    'TagInput',
    'Tags',
    'NewTag\r/done\r',
    (theme) => theme.tagInput('Tags').prompt(),
    richAnswer: 'NewTag\r\t\r',
  ),
  ThemeMatrixCase(
    'Autocomplete',
    'Suggestion',
    'A\r1\r/submit\r',
    (theme) =>
        theme.autocomplete('Suggestion', suggestions: (_) => ['Ada']).prompt(),
    richAnswer: 'A\x1b[B\r\r',
  ),
  ThemeMatrixCase(
    'SearchSelect',
    'Fruit',
    '\r1\r',
    (theme) =>
        theme.searchSelect<String>('Fruit', [Choice('a', 'Apple')]).prompt(),
    richAnswer: '\r\r',
  ),

  ThemeMatrixCase(
    'TimezoneSelect',
    'Zone',
    'US/Eastern\r105\r',
    (theme) => theme.timezoneSelect('Zone').prompt(),
    richAnswer: 'US/Eastern\r\r',
  ),
  ThemeMatrixCase(
    'MaskedInput',
    'Code',
    '/value\r\x7f3\r/done\r',
    (theme) => theme
        .maskedInput(
          'Code',
          templates: [
            MaskTemplate('code', [
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
              MaskLiteral('-'),
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
            ]),
          ],
          initialValue: MaskedValue('code', ['1', '2'], '1-2'),
        )
        .prompt(),
    richAnswer: '\x7f3\r',
  ),
  ThemeMatrixCase(
    'NumberInput',
    'Count',
    '12\r',
    (theme) => theme
        .numberInput('Count', convention: NumericConvention.ascii())
        .prompt(),
  ),
  ThemeMatrixCase(
    'PortInput',
    'Port',
    '99999\r\x7f\x7f\x7f\x7f\x7f443\r',
    (theme) => theme.portInput('Port').prompt(),
  ),
  ThemeMatrixCase(
    'IPAddressInput',
    'Address',
    '192.0.2.7/24\r',
    (theme) => theme.ipAddressInput('Address', cidr: true).prompt(),
  ),
  ThemeMatrixCase(
    'URLInput',
    'URL',
    'https://example.com/\r',
    (theme) => theme.urlInput('URL', allowedSchemes: {'https'}).prompt(),
  ),
  ThemeMatrixCase(
    'EmailInput',
    'Email',
    'Case@example.com\r',
    (theme) => theme.emailInput('Email').prompt(),
  ),
  ThemeMatrixCase(
    'ColorInput',
    'Colour',
    '\r',
    (theme) => theme.colorInput('Colour', initialValue: '#fff').prompt(),
  ),
  ThemeMatrixCase(
    'DurationInput',
    'Span',
    '1s\r',
    (theme) => theme
        .durationInput('Span', durationMode: DurationInputMode.elapsed)
        .prompt(),
  ),
  ThemeMatrixCase(
    'DateInput',
    'Date',
    '29/02/2024\r/submit\r',
    (theme) =>
        theme.dateInput('Date', order: DateFieldOrder.dayMonthYear).prompt(),
  ),
  ThemeMatrixCase(
    'CronInput',
    'Schedule',
    '* * * * *\r/submit\r',
    (theme) => theme.cronInput('Schedule', profile: CronProfile.unix).prompt(),
    richAnswer: '*\t*\t*\t*\t*\r',
  ),
  ThemeMatrixCase(
    'PathInput',
    'Path',
    '\r\r',
    (theme) => theme
        .pathInput('Path', initialValue: 'draft', allowNonexistent: true)
        .prompt(),
  ),
  ThemeMatrixCase(
    'FilePicker',
    'Workspace',
    'choose 1\r\r',
    (theme) => theme.filePicker('Workspace', base: pickerBase()).prompt(),
  ),
  ThemeMatrixCase(
    'DirectoryPicker',
    'Workspace',
    'choose\r\r',
    (theme) => theme.directoryPicker('Workspace', base: pickerBase()).prompt(),
  ),
  ThemeMatrixCase(
    'Keypress',
    'Shortcut',
    '/capture\ra/done\r',
    (theme) => theme.keypress('Shortcut').prompt(),
    richAnswer: 'ca\r',
  ),
  ThemeMatrixCase(
    'Keybind',
    'Sequence',
    'Ctrl,B\r',
    (theme) => theme.keybind('Sequence', symbols: const ['A', 'B']).prompt(),
    richAnswer: '\x1b[B\t\x1b[B\x1b[B\r',
  ),
  ThemeMatrixCase(
    'JoinedKeybind',
    'Sequence',
    'Ctrl,B\r',
    (theme) =>
        theme.joinedKeybind('Sequence', symbols: const ['A', 'B']).prompt(),
    richAnswer: '\x1b[B\t\x1b[B\x1b[B\r',
  ),
];

/// The legacy render/task path for the same public component surface.
///
/// Strict structural suites keep this route while the entangled per-class
/// editors are contracted. The public-route table above is the end-state
/// smoke matrix; deleting one of these rows therefore requires either a
/// per-class migration or an explicit structural parity proof.
///
/// This is deliberately a transition table, not a compatibility facade:
/// every closure names the legacy class it still depends on, so later
/// per-class surgery can contract exactly those rows.
class LegacyThemeMatrixCase {
  const LegacyThemeMatrixCase(
    this.name,
    this.label,
    this.answer,
    this.run, {
    this.richAnswer,
    this.outcome,
  });

  /// The component name, used as the test name.
  final String name;

  /// The label the component must present as its stage heading.
  final String label;

  /// Input that completes the task in linear output.
  final String answer;

  /// Input that completes the task in rich output, when it differs.
  final String? richAnswer;

  /// A reported outcome or notice that must be presented outside a closed
  /// frame, never swallowed as a body row of a frame left open.
  final String? outcome;

  /// Runs the component's real task against [input] and returns its result.
  final Future<Object?> Function(
    PromptMode mode,
    ScriptedInput input,
    PromptStructure structure,
  )
  run;

  /// The input spelling this case needs in [mode].
  String answerFor(PromptMode mode) =>
      mode == PromptMode.rich ? (richAnswer ?? answer) : answer;
}

/// The public end-state route for one migrated strict-matrix row.
///
/// Strict framing suites still pass their original scripted input record. This
/// adapter turns that record into declarative theme-owned I/O so the row
/// exercises the public composition route instead of constructing a legacy
/// component. It is test-fixture plumbing only; no invocation-level source or
/// mode reaches the prompt itself.
StructuralTheme _strictPublicTheme(
  PromptMode mode,
  ScriptedInput input,
  PromptStructure structure,
) => structuralThemeForIO(
  structure,
  mode,
  input: input.input,
  output: input.output,
  profile: input.outputProfile,
  resizeObserver: input.resizeObserver,
);

/// The interactive components, each with a real render/task path per structure
/// and mode.
///
/// The case table is shared by the per-ticket framing suites and the
/// consolidated theme matrix, so a new component or a new structure is added
/// once and both proofs cover it. [pickerBase] is read when a case runs, not
/// when the table is built, because the fixture directory is created in
/// `setUpAll`.
List<LegacyThemeMatrixCase> legacyThemeMatrixCases({
  required String Function() pickerBase,
}) => [
  LegacyThemeMatrixCase(
    'TextInput',
    'Deployment target',
    'Ada\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).textInput('Deployment target').prompt(),
  ),
  LegacyThemeMatrixCase(
    'Password',
    'Passphrase',
    'secret\rsubmit\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).password('Passphrase').prompt(),
  ),
  LegacyThemeMatrixCase(
    'Confirm',
    'Decision',
    'yes\r',
    (mode, input, structure) => structuralThemeForIO(
      structure,
      mode,
      input: input.input,
      output: input.output,
      profile: input.outputProfile,
      resizeObserver: input.resizeObserver,
    ).confirm('Decision').prompt(),
    richAnswer: 'y\r',
    outcome: 'Accepted: Yes.',
  ),
  LegacyThemeMatrixCase(
    'Checkbox',
    'Terms',
    'yes\r',
    (mode, input, structure) => structuralThemeForIO(
      structure,
      mode,
      input: input.input,
      output: input.output,
      profile: input.outputProfile,
      resizeObserver: input.resizeObserver,
    ).checkbox('Terms').prompt(),
    richAnswer: 'y\r',
  ),
  LegacyThemeMatrixCase(
    'Toggle',
    'Cache',
    'yes\r',
    (mode, input, structure) => structuralThemeForIO(
      structure,
      mode,
      input: input.input,
      output: input.output,
      profile: input.outputProfile,
      resizeObserver: input.resizeObserver,
    ).toggle('Cache').prompt(),
    richAnswer: 'y\r',
  ),
  LegacyThemeMatrixCase(
    'Multiline',
    'Notes',
    'abc\r/done\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).multiline('Notes').prompt(),
    richAnswer: 'abc\t\r',
  ),
  LegacyThemeMatrixCase(
    'Select',
    'Choice',
    '2\r',
    (mode, input, structure) => _strictPublicTheme(mode, input, structure)
        .select<String>('Choice', [Choice('a', 'First'), Choice('b', 'Second')])
        .prompt(),
    richAnswer: '\x1b[B\r',
    outcome: 'Accepted: Second.',
  ),
  LegacyThemeMatrixCase(
    'Radio',
    'Signal',
    '2\r',
    (mode, input, structure) => _strictPublicTheme(mode, input, structure)
        .radio<String>('Signal', [Choice('a', 'Red'), Choice('b', 'Green')])
        .prompt(),
    richAnswer: '\x1b[B\r',
    outcome: 'Accepted: Green.',
  ),
  LegacyThemeMatrixCase(
    'MultiSelect',
    'Choices',
    '2\r1\r/done\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).multiSelect<String>(
          'Choices',
          [Choice('a', 'Alpha'), Choice('b', 'Beta')],
        ).prompt(),
    richAnswer: '\x1b[B \x1b[A \r',
    outcome: 'Beta: checked.',
  ),
  LegacyThemeMatrixCase(
    'Slider',
    'Volume',
    '\x7f\x7f\x7f0.6\r',
    (mode, input, structure) =>
        structuralThemeForIO(
              structure,
              mode,
              input: input.input,
              output: input.output,
              profile: input.outputProfile,
              resizeObserver: input.resizeObserver,
            )
            .slider(
              'Volume',
              minimum: '0',
              maximum: '1',
              step: '0.2',
              initialValue: '0.4',
            )
            .prompt(),
    richAnswer: '\x1b[C\t\t\r',
  ),
  LegacyThemeMatrixCase(
    'RangeSlider',
    'Window',
    '\x7f2\r\x7f8\r\r',
    (mode, input, structure) =>
        structuralThemeForIO(
              structure,
              mode,
              input: input.input,
              output: input.output,
              profile: input.outputProfile,
              resizeObserver: input.resizeObserver,
            )
            .rangeSlider(
              'Window',
              minimum: '0',
              maximum: '10',
              step: '1',
              initialLower: '3',
              initialUpper: '5',
              minimumGap: '2',
            )
            .prompt(),
    richAnswer: '\x1b[C\t\x1b[C\t\t\t\r',
  ),
  LegacyThemeMatrixCase(
    'TreeSelect',
    'Tree',
    '/choose\r2\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).treeSelect<String>('Tree', [
          TreeNode('a', 'A'),
          TreeNode('b', 'B'),
        ], defaultValue: 'b').prompt(),
    richAnswer: '\r',
    outcome: 'Accepted: B.',
  ),
  LegacyThemeMatrixCase(
    'SortableSelect',
    'Order',
    '/move\r2\r1\r/done\r',
    (mode, input, structure) => _strictPublicTheme(mode, input, structure)
        .sortableSelect<String>('Order', [Choice('a', 'A'), Choice('b', 'B')])
        .prompt(),
    richAnswer: ' \x1b[B\r\r',
    outcome: 'moved to position ',
  ),
  LegacyThemeMatrixCase(
    'TimeInput',
    'Time',
    '\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).timeInput('Time', initialValue: '23:59').prompt(),
    richAnswer: '+\t+\t\t\r',
  ),
  LegacyThemeMatrixCase(
    'TagInput',
    'Tags',
    'NewTag\r/done\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).tagInput('Tags').prompt(),
    richAnswer: 'NewTag\r\t\r',
  ),
  LegacyThemeMatrixCase(
    'Autocomplete',
    'Suggestion',
    'A\r1\r/submit\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).autocomplete('Suggestion', suggestions: (_) => ['Ada']).prompt(),
    richAnswer: 'A\x1b[B\r\r',
  ),
  LegacyThemeMatrixCase(
    'SearchSelect',
    'Fruit',
    '\r1\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).searchSelect<String>('Fruit', [Choice('a', 'Apple')]).prompt(),
    richAnswer: '\r\r',
  ),

  LegacyThemeMatrixCase(
    'TimezoneSelect',
    'Zone',
    'US/Eastern\r105\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).timezoneSelect('Zone').prompt(),
    richAnswer: 'US/Eastern\r\r',
  ),
  LegacyThemeMatrixCase(
    'MaskedInput',
    'Code',
    '/value\r\x7f3\r/done\r',
    (mode, input, structure) => _strictPublicTheme(mode, input, structure)
        .maskedInput(
          'Code',
          templates: [
            MaskTemplate('code', [
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
              MaskLiteral('-'),
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
            ]),
          ],
          initialValue: MaskedValue('code', ['1', '2'], '1-2'),
        )
        .prompt(),
    richAnswer: '\x7f3\r',
  ),
  LegacyThemeMatrixCase(
    'NumberInput',
    'Count',
    '12\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).numberInput('Count', convention: NumericConvention.ascii()).prompt(),
  ),
  LegacyThemeMatrixCase(
    'PortInput',
    'Port',
    '99999\r\x7f\x7f\x7f\x7f\x7f443\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).portInput('Port').prompt(),
  ),
  LegacyThemeMatrixCase(
    'IPAddressInput',
    'Address',
    '192.0.2.7/24\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).ipAddressInput('Address', cidr: true).prompt(),
  ),
  LegacyThemeMatrixCase(
    'URLInput',
    'URL',
    'https://example.com/\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).urlInput('URL', allowedSchemes: {'https'}).prompt(),
  ),
  LegacyThemeMatrixCase(
    'EmailInput',
    'Email',
    'Case@example.com\r',
    (mode, input, structure) =>
        _strictPublicTheme(mode, input, structure).emailInput('Email').prompt(),
  ),
  LegacyThemeMatrixCase(
    'ColorInput',
    'Colour',
    '\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).colorInput('Colour', initialValue: '#fff').prompt(),
  ),
  LegacyThemeMatrixCase(
    'DurationInput',
    'Span',
    '1s\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).durationInput('Span', durationMode: DurationInputMode.elapsed).prompt(),
  ),
  LegacyThemeMatrixCase(
    'DateInput',
    'Date',
    '29/02/2024\r/submit\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).dateInput('Date', order: DateFieldOrder.dayMonthYear).prompt(),
  ),
  LegacyThemeMatrixCase(
    'CronInput',
    'Schedule',
    '* * * * *\r/submit\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).cronInput('Schedule', profile: CronProfile.unix).prompt(),
    richAnswer: '*\t*\t*\t*\t*\r',
  ),
  LegacyThemeMatrixCase(
    'PathInput',
    'Path',
    '\r\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).pathInput('Path', initialValue: 'draft', allowNonexistent: true).prompt(),
  ),
  LegacyThemeMatrixCase(
    'FilePicker',
    'Workspace',
    'choose 1\r\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).filePicker('Workspace', base: pickerBase()).prompt(),
  ),
  LegacyThemeMatrixCase(
    'DirectoryPicker',
    'Workspace',
    'choose\r\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).directoryPicker('Workspace', base: pickerBase()).prompt(),
  ),
  LegacyThemeMatrixCase(
    'Keypress',
    'Shortcut',
    '/capture\ra/done\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).keypress('Shortcut').prompt(),
    richAnswer: 'ca\r',
  ),
  LegacyThemeMatrixCase(
    'Keybind',
    'Sequence',
    'Ctrl,B\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).keybind('Sequence', symbols: const ['A', 'B']).prompt(),
    richAnswer: '\x1b[B\t\x1b[B\x1b[B\r',
  ),
  LegacyThemeMatrixCase(
    'JoinedKeybind',
    'Sequence',
    'Ctrl,B\r',
    (mode, input, structure) => _strictPublicTheme(
      mode,
      input,
      structure,
    ).joinedKeybind('Sequence', symbols: const ['A', 'B']).prompt(),
    richAnswer: '\x1b[B\t\x1b[B\x1b[B\r',
  ),
];
