/// Environment-agnostic Select, Radio and MultiSelect behavior.
///
/// These implementations consume decoded prompt input events and submit
/// immutable typed choice projections. They own navigation, filtering,
/// command-aware entry, restrictions, bounds, validation and outcomes; they do
/// not know terminal bytes, geometry, glyphs, colour, measurement, acquisition
/// or output ownership.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

void _checkChoiceBehaviorText(String label, String? reason) {
  if (label.trim().isEmpty ||
      label.runes.any((c) => c < 32 || c == 127) ||
      (reason != null &&
          (reason.trim().isEmpty ||
              reason.runes.any((c) => c < 32 || c == 127)))) {
    throw ArgumentError(
      'Choice labels and reasons must be nonempty safe text.',
    );
  }
}

List<ChoiceProjectionOption<T>> _options<T>(
  Iterable<({T value, String label, String? disabledReason})> choices,
) {
  final result = [
    for (final choice in choices)
      ChoiceProjectionOption<T>(
        value: choice.value,
        label: DisplayText.from(choice.label),
        disabledReason: choice.disabledReason == null
            ? null
            : DisplayText.from(choice.disabledReason!),
      ),
  ];
  for (var index = 0; index < result.length; index++) {
    _checkChoiceBehaviorText(
      result[index].label.value,
      result[index].disabledReason?.value,
    );
  }
  if (result.map((choice) => choice.value).toSet().length != result.length) {
    throw ArgumentError('Choice identities must be unique.');
  }
  return List.unmodifiable(result);
}

/// Grapheme-correct command/filter entry state used by choice behaviors.
final class _ChoiceEntry {
  var chars = <String>[];
  var pos = 0;
  var provenance = <bool>[];
  var synthetic = -1;

  void reset() {
    chars = <String>[];
    pos = 0;
    provenance = <bool>[];
    synthetic = -1;
  }

  String get text => chars.join();
  bool get containsPaste => provenance.contains(true);

  TextInputEditableRegion get region => TextInputEditableRegion(
    beforeCaret: DisplayText.from(chars.take(pos).join()),
    afterCaret: DisplayText.from(chars.skip(pos).join()),
  );

  void insert(String data, bool isPaste, void Function(String) notice) {
    if (isPaste && data.runes.any((rune) => rune < 32 || rune == 127)) {
      notice('Paste rejected: single-line printable text only.');
      return;
    }
    final added = data.characters.toList();
    chars.insertAll(pos, added);
    if (synthetic >= pos) synthetic += added.length;
    provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
    pos += added.length;

    // Input may arrive as code-point fragments. Editing is defined over
    // grapheme clusters, so re-split the complete entry and carry caret,
    // paste provenance and synthetic command protection across the join.
    final caretOffset = chars.take(pos).join().length;
    final syntheticOffset = synthetic < 0
        ? -1
        : chars.take(synthetic).join().length;
    final flags = <bool>[];
    for (var index = 0; index < chars.length; index++) {
      flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
    }
    chars = chars.join().characters.toList();
    provenance = <bool>[];
    var offset = 0;
    pos = 0;
    synthetic = -1;
    for (var index = 0; index < chars.length; index++) {
      final end = offset + chars[index].length;
      provenance.add(flags.sublist(offset, end).contains(true));
      if (offset < caretOffset) pos = index + 1;
      if (syntheticOffset >= offset && syntheticOffset < end) {
        synthetic = index;
      }
      offset = end;
    }
  }

  void erase(bool backward) {
    if (backward) {
      if (pos <= 0) return;
      pos--;
    } else if (pos >= chars.length) {
      return;
    }
    chars.removeAt(pos);
    provenance.removeAt(pos);
    if (pos == synthetic) {
      synthetic = -1;
    } else if (pos < synthetic) {
      synthetic--;
    }
  }

  /// Restarts entry editing with a retained answer. Radio re-enters the
  /// shared line editor without its submission provenance, which is exactly
  /// what enables its synthetic command protection; Select carries the
  /// submitted per-grapheme provenance forward and therefore does not add
  /// another synthetic prefix.
  void retain(
    String text,
    Set<String> extraCommands, {
    required bool protectCommands,
    required List<bool> submittedProvenance,
  }) {
    chars = text.characters.toList();
    provenance = [
      for (var index = 0; index < chars.length; index++)
        !protectCommands &&
            index < submittedProvenance.length &&
            submittedProvenance[index],
    ];
    pos = chars.length;
    synthetic = -1;
    if (protectCommands &&
        (text == '/cancel' ||
            text == '/help' ||
            extraCommands.contains(text) ||
            text.startsWith(r'\'))) {
      chars.insert(0, r'\');
      provenance.insert(0, false);
      pos++;
      synthetic = 0;
    }
  }

  /// Resolves command quoting and returns the answer text plus provenance.
  ///
  /// Command unquoting is a linear-line-editor fact. Rich filter entry submits
  /// its text unchanged, while retained-provenance evidence follows the shared
  /// editor: an untransformed value keeps its exact per-grapheme flags, and a
  /// value unquoted or synthetically unprotected is marked literal as a whole.
  ({String text, bool literal, bool containsPaste, List<bool> provenance})
  submitted(Set<String> extraCommands, {bool linear = true}) {
    final original = text;
    var value = original;
    final literal =
        synthetic >= 0 ||
        provenance.contains(true) ||
        (linear &&
            (value.startsWith(r'\\') ||
                (value.startsWith(r'\') &&
                    {
                      '/cancel',
                      '/help',
                      ...extraCommands,
                    }.contains(value.substring(1)))));
    if (synthetic >= 0) {
      final answer = chars.toList();
      answer[synthetic] = answer[synthetic].substring(1);
      value = answer.join();
    } else if (linear &&
        !provenance.contains(true) &&
        (value.startsWith(r'\\') ||
            (value.startsWith(r'\') &&
                {
                  '/cancel',
                  '/help',
                  ...extraCommands,
                }.contains(value.substring(1))))) {
      value = value.substring(1);
    }
    return (
      text: value,
      literal: literal,
      containsPaste: provenance.contains(true),
      provenance: value == original
          ? List<bool>.of(provenance)
          : List<bool>.filled(value.characters.length, literal),
    );
  }
}

String _filterLinearHelp(List<String> supplementaryHelp) => HelpMenu(
  title: 'MultiSelect — Filter',
  restrictions: const ['An empty value clears the label filter.'],
  commands: standardLinearCommands,
  commandNote: standardCommandQuotingNote,
  notes: supplementaryHelp,
).render();

/// Immutable single-choice configuration; each invocation creates its own
/// runtime state.
final class ProjectionSingleChoice<T> {
  ProjectionSingleChoice(
    this.label,
    Iterable<({T value, String label, String? disabledReason})> choices, {
    required this.kind,
    this.defaultValue,
    List<String> supplementaryHelp = const [],
  }) : choices = _options(choices),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (defaultValue != null &&
        !this.choices.any((choice) => choice.value == defaultValue)) {
      throw ArgumentError('Default identity is not a choice.');
    }
  }

  final String label;
  final List<ChoiceProjectionOption<T>> choices;
  final ChoiceProjectionKind kind;
  final T? defaultValue;
  final List<String> supplementaryHelp;

  String get _kindName =>
      kind == ChoiceProjectionKind.radio ? 'Radio' : 'Select';

  String _help({required bool linear, required bool screenReader}) {
    final unavailable = [
      for (var i = 0; i < choices.length; i++)
        if (choices[i].disabledReason != null)
          '${i + 1}. ${choices[i].label.value} is unavailable '
              '(${choices[i].disabledReason!.value}) and cannot be accepted.',
    ];
    final defaultIndex = defaultValue == null
        ? -1
        : choices.indexWhere((choice) => choice.value == defaultValue);
    final defaultText = defaultIndex < 0
        ? 'No choice is marked as the default.'
        : 'Default: ${defaultIndex + 1}. ${choices[defaultIndex].label.value}.';
    return HelpMenu(
      title: _kindName,
      restrictions: unavailable.isEmpty
          ? const ['Every choice is currently available.']
          : unavailable,
      shortcuts: linear
          ? const []
          : const [
              HelpEntry('Up/Down', 'Move focus'),
              HelpEntry('Enter', 'Accept focused enabled choice'),
              HelpEntry('F1', 'Open help'),
              HelpEntry('Escape', 'Dismiss help or cancel'),
              HelpEntry('Ctrl+C', 'Interrupt'),
            ],
      commands: linear
          ? const [
              HelpEntry('/next', 'Show next page of ten'),
              HelpEntry('/previous', 'Show previous page of ten'),
              HelpEntry('/help', 'Show this help'),
              HelpEntry('/cancel', 'Cancel prompt'),
            ]
          : const [],
      commandNote: linear ? shortCommandQuotingNote : null,
      format: linear
          ? const ['Enter a stable choice number to accept that choice.']
          : const [],
      notes: [defaultText],
    ).render();
  }

  Future<PromptResult<T>> prompt(PromptSurface surface) async {
    const extraCommands = {'/next', '/previous'};
    const pageSize = 10;
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final screenReader =
        surface.interaction == PromptSurfaceInteraction.screenReader;
    var focus = defaultValue == null
        ? -1
        : choices.indexWhere((choice) => choice.value == defaultValue);
    if (focus < 0) {
      focus = choices.indexWhere((choice) => choice.disabledReason == null);
    }
    if (focus < 0 && choices.isNotEmpty) focus = 0;
    var page = 0;
    var helpVisible = false;
    final entry = _ChoiceEntry();

    String? validation;
    var validationIsNotice = false;
    String? transcriptHelp;

    void emit({
      bool redrawFrame = false,
      ChoiceSubmission<T>? submission,
      bool includeEntry = true,
    }) {
      surface.present(
        ChoiceProjection<T>(
          label: DisplayText.from(label),
          kind: kind,
          options: choices,
          visibleReferences: List.unmodifiable([
            for (var index = 0; index < choices.length; index++) index + 1,
          ]),
          focusReference: focus < 0 ? 0 : focus + 1,
          defaultReferences: {
            if (defaultValue != null)
              choices.indexWhere((choice) => choice.value == defaultValue) + 1,
          },
          selectedReferences: const {},
          page: page,
          pageSize: pageSize,
          filter: '',
          stage: ChoiceProjectionStage.choices,
          entry: linear ? entry.region : null,
          entryVisible: includeEntry,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          redrawFrame: redrawFrame,
          validation: validation == null ? null : DisplayText.from(validation!),
          validationIsNotice: validationIsNotice,
          help: helpVisible
              ? [
                  for (final line in _help(
                    linear: linear,
                    screenReader: screenReader,
                  ).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          transcriptHelp: transcriptHelp == null
              ? null
              : [
                  for (final line in transcriptHelp!.split('\n'))
                    DisplayText.from(line),
                ],
          submission: submission,
        ),
      );
      validation = null;
      validationIsNotice = false;
      transcriptHelp = null;
    }

    if (linear) emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<T>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<T>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit(redrawFrame: !linear);
          continue;
        }
        return Cancelled<T>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;

      if (!linear) {
        if (event is PromptKeyEvent) {
          switch (event.key) {
            case PromptSurfaceKey.arrowUp:
              if (focus > 0) {
                focus--;
                emit(redrawFrame: true);
              }
            case PromptSurfaceKey.arrowDown:
              if (focus >= 0 && focus < choices.length - 1) {
                focus++;
                emit(redrawFrame: true);
              }
            case PromptSurfaceKey.enter:
              if (focus < 0) {
                validation = 'No choice available.';
                emit();
                continue;
              }
              final choice = choices[focus];
              if (choice.disabledReason != null) {
                validation =
                    'Unavailable: ${choice.disabledReason!.value}. Navigate to an enabled choice.';
                emit(
                  submission: ChoiceSubmission<T>(
                    entry: '',
                    references: [focus + 1],
                    values: [choice.value],
                    isLiteral: false,
                    containsPaste: false,
                    accepted: false,
                  ),
                );
                continue;
              }
              emit(
                includeEntry: false,
                submission: ChoiceSubmission<T>(
                  entry: '',
                  references: [focus + 1],
                  values: [choice.value],
                  isLiteral: false,
                  containsPaste: false,
                  accepted: true,
                ),
              );
              return Accepted<T>(choice.value);
            default:
              break;
          }
        }
        continue;
      }

      // Linear and screen-reader interaction: command-aware entry editing.
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        validationIsNotice = true;
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        entry.insert(event.text, event.paste, (message) {
          validation = message;
          validationIsNotice = true;
        });
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final submitted = entry.submitted(extraCommands);
        final text = submitted.text;
        if (!entry.containsPaste && entry.synthetic < 0) {
          if (entry.text == '/help') {
            transcriptHelp = _help(linear: true, screenReader: screenReader);
            entry.reset();
            emit();
            continue;
          }
          if (entry.text == '/cancel') return Cancelled<T>();
          if (extraCommands.contains(entry.text)) {
            if (entry.text == '/next' &&
                (page + 1) * pageSize < choices.length) {
              page++;
            }
            if (entry.text == '/previous' && page > 0) page--;
            entry.reset();
            emit(redrawFrame: true);
            continue;
          }
        }
        final reference = int.tryParse(text);
        if (reference == null || reference < 1 || reference > choices.length) {
          validation = 'Enter a valid choice reference.';
          entry.retain(
            text,
            extraCommands,
            protectCommands: kind == ChoiceProjectionKind.radio,
            submittedProvenance: submitted.provenance,
          );
          emit(
            submission: ChoiceSubmission<T>(
              entry: text,
              references: const [],
              values: const [],
              isLiteral: submitted.literal,
              containsPaste: submitted.containsPaste,
              accepted: false,
            ),
          );
          continue;
        }
        final choice = choices[reference - 1];
        if (choice.disabledReason != null) {
          validation =
              'Unavailable: ${choice.disabledReason!.value}. Choose an enabled reference.';
          entry.retain(
            text,
            extraCommands,
            protectCommands: kind == ChoiceProjectionKind.radio,
            submittedProvenance: submitted.provenance,
          );
          emit(
            submission: ChoiceSubmission<T>(
              entry: text,
              references: [reference],
              values: [choice.value],
              isLiteral: submitted.literal,
              containsPaste: submitted.containsPaste,
              accepted: false,
            ),
          );
          continue;
        }
        emit(
          includeEntry: false,
          submission: ChoiceSubmission<T>(
            entry: text,
            references: [reference],
            values: [choice.value],
            isLiteral: submitted.literal,
            containsPaste: submitted.containsPaste,
            accepted: true,
          ),
        );
        return Accepted<T>(choice.value);
      }
      if (event is PromptKeyEvent) {
        switch (event.key) {
          case PromptSurfaceKey.arrowLeft:
            if (entry.pos > 0) entry.pos--;
          case PromptSurfaceKey.arrowRight:
            if (entry.pos < entry.chars.length) entry.pos++;
          case PromptSurfaceKey.home:
            entry.pos = 0;
          case PromptSurfaceKey.end:
            entry.pos = entry.chars.length;
          case PromptSurfaceKey.backspace:
            entry.erase(true);
          case PromptSurfaceKey.delete:
            entry.erase(false);
          default:
            break;
        }
      } else if (event is PromptGestureEvent &&
          event.modifiers.contains(PromptKeyModifier.control)) {
        if (event.key == 'A') entry.pos = 0;
        if (event.key == 'E') entry.pos = entry.chars.length;
      }
      emit();
    }
  }
}

/// Immutable MultiSelect configuration; each invocation creates its own
/// runtime state.
final class ProjectionMultiSelect<T> {
  ProjectionMultiSelect(
    this.label,
    Iterable<({T value, String label, String? disabledReason})> choices, {
    List<T> defaultValues = const [],
    List<T>? initialSelection,
    this.min = 0,
    this.max,
    this.allowDisabledDefaults = false,
    List<String> supplementaryHelp = const [],
  }) : choices = _options(choices),
       defaultValues = List.unmodifiable(defaultValues),
       initialSelection = List.unmodifiable(initialSelection ?? defaultValues),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (min < 0 || (max != null && (max! < min || max! < 0))) {
      throw ArgumentError('Invalid selection bounds.');
    }
    bool defaultMember(T value) => this.choices.any(
      (choice) =>
          choice.value == value &&
          (allowDisabledDefaults || choice.disabledReason == null),
    );
    bool enabledMember(T value) => this.choices.any(
      (choice) => choice.value == value && choice.disabledReason == null,
    );
    if (this.defaultValues.toSet().length != this.defaultValues.length ||
        this.defaultValues.any((value) => !defaultMember(value)) ||
        (max != null && this.defaultValues.length > max!)) {
      throw ArgumentError('Invalid default choices.');
    }
    if (this.initialSelection.toSet().length != this.initialSelection.length ||
        this.initialSelection.any((value) => !enabledMember(value)) ||
        (max != null && this.initialSelection.length > max!)) {
      throw ArgumentError('Invalid initial selection.');
    }
  }

  final String label;
  final List<ChoiceProjectionOption<T>> choices;
  final List<T> defaultValues;
  final List<T> initialSelection;
  final int min;
  final int? max;

  /// Whether structured restriction presentation allows a disabled choice to
  /// carry the independent default marker. Initial selections always require
  /// an enabled choice, exactly as the legacy component contract did.
  final bool allowDisabledDefaults;
  final List<String> supplementaryHelp;

  String _help({required bool linear}) {
    final unavailable = [
      for (var i = 0; i < choices.length; i++)
        if (choices[i].disabledReason != null)
          '${i + 1}. ${choices[i].label.value} is unavailable '
              '(${choices[i].disabledReason!.value}) and cannot be toggled.',
    ];
    final bounds =
        'Bounds: minimum $min${max == null ? '' : ', maximum $max'}.';
    return HelpMenu(
      title: 'MultiSelect',
      restrictions: [
        bounds,
        if (unavailable.isEmpty)
          'Every choice is currently available.'
        else
          ...unavailable,
      ],
      shortcuts: linear
          ? const []
          : const [
              HelpEntry('Up/Down', 'Move focus'),
              HelpEntry('Space', 'Toggle focused choice'),
              HelpEntry('Enter', 'Submit selection'),
              HelpEntry('/', 'Filter labels'),
              HelpEntry('Ctrl+A', 'Select visible enabled choices'),
              HelpEntry('Ctrl+X', 'Clear visible choices'),
              HelpEntry('Ctrl+R', 'Review current selection'),
              HelpEntry('F1', 'Open help'),
              HelpEntry('Escape', 'Dismiss help or cancel'),
              HelpEntry('Ctrl+C', 'Interrupt'),
            ],
      commands: linear
          ? const [
              HelpEntry('/done', 'Submit selection'),
              HelpEntry('/selected', 'Review current selection'),
              HelpEntry('/filter', 'Edit label filter'),
              HelpEntry(
                '/select-visible',
                'Select enabled results across pages',
              ),
              HelpEntry('/clear-visible', 'Clear enabled results across pages'),
              HelpEntry('/next', 'Show next page'),
              HelpEntry('/previous', 'Show previous page'),
              HelpEntry('/help', 'Show this help'),
              HelpEntry('/cancel', 'Cancel prompt'),
            ]
          : const [],
      commandNote: linear ? shortCommandQuotingNote : null,
      format: linear ? const ['Enter a choice number to toggle it.'] : const [],
    ).render();
  }

  Future<PromptResult<List<T>>> prompt(PromptSurface surface) async {
    const extraCommands = {
      '/done',
      '/selected',
      '/filter',
      '/select-visible',
      '/clear-visible',
      '/next',
      '/previous',
    };
    const pageSize = 10;
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final selected = <int>{
      for (var index = 0; index < choices.length; index++)
        if (initialSelection.contains(choices[index].value)) index,
    };
    var filter = '';
    var focus = 0;
    var page = 0;
    var stage = ChoiceProjectionStage.choices;
    var helpVisible = false;
    final entry = _ChoiceEntry();

    String? validation;
    var validationIsNotice = false;
    var validationIsPlain = false;
    ChoiceProjectionStateChange? stateChange;
    var reviewRequested = false;
    var filterPrompt = false;
    String? transcriptHelp;

    List<int> visible() => [
      for (var index = 0; index < choices.length; index++)
        if (choices[index].label.value.toLowerCase().contains(
          filter.toLowerCase(),
        ))
          index,
    ];

    int focusReference() {
      final items = visible();
      return items.isEmpty || focus >= items.length ? 0 : items[focus] + 1;
    }

    void emit({
      bool redrawFrame = false,
      ChoiceSubmission<T>? submission,
      bool includeEntry = true,
    }) {
      final editing = linear || stage == ChoiceProjectionStage.filter;
      surface.present(
        ChoiceProjection<T>(
          label: DisplayText.from(label),
          kind: ChoiceProjectionKind.multiSelect,
          options: choices,
          visibleReferences: List.unmodifiable([
            for (final index in visible()) index + 1,
          ]),
          focusReference: focusReference(),
          defaultReferences: {
            for (var index = 0; index < choices.length; index++)
              if (defaultValues.contains(choices[index].value)) index + 1,
          },
          selectedReferences: {for (final index in selected) index + 1},
          page: page,
          pageSize: pageSize,
          filter: filter,
          stage: stage,
          entry: editing ? entry.region : null,
          entryVisible: includeEntry,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          redrawFrame: redrawFrame,
          validation: validation == null ? null : DisplayText.from(validation!),
          validationIsNotice: validationIsNotice,
          validationIsPlain: validationIsPlain,
          stateChange: stateChange,
          reviewRequested: reviewRequested,
          filterPrompt: filterPrompt,
          help: helpVisible
              ? [
                  for (final line
                      in (stage == ChoiceProjectionStage.filter
                              ? _filterLinearHelp(const [])
                              : _help(linear: linear))
                          .split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          transcriptHelp: transcriptHelp == null
              ? null
              : [
                  for (final line in transcriptHelp!.split('\n'))
                    DisplayText.from(line),
                ],
          submission: submission,
        ),
      );
      validation = null;
      validationIsNotice = false;
      validationIsPlain = false;
      stateChange = null;
      reviewRequested = false;
      filterPrompt = false;
      transcriptHelp = null;
    }

    ChoiceSubmission<T> submissionEvidence({
      required String entryText,
      required bool literal,
      required bool containsPaste,
      required bool accepted,
    }) {
      final references = [
        for (var index = 0; index < choices.length; index++)
          if (selected.contains(index)) index + 1,
      ];
      return ChoiceSubmission<T>(
        entry: entryText,
        references: references,
        values: [
          for (final reference in references) choices[reference - 1].value,
        ],
        isLiteral: literal,
        containsPaste: containsPaste,
        accepted: accepted,
      );
    }

    void toggle(int index) {
      final choice = choices[index];
      if (choice.disabledReason != null) {
        validation = 'Unavailable: ${choice.disabledReason!.value}.';
        return;
      }
      if (selected.contains(index)) {
        selected.remove(index);
      } else if (max != null && selected.length >= max!) {
        validation = 'Maximum $max selections.';
        return;
      } else {
        selected.add(index);
      }
      stateChange = ChoiceProjectionStateChange(
        reference: index + 1,
        label: choice.label,
        checked: selected.contains(index),
      );
    }

    void bulk(bool add) {
      final enabled = visible()
          .where((index) => choices[index].disabledReason == null)
          .toSet();
      if (add && max != null && selected.union(enabled).length > max!) {
        validation = 'Maximum $max selections; no changes made.';
        return;
      }
      if (add) {
        selected.addAll(enabled);
      } else {
        selected.removeAll(enabled);
      }
    }

    bool submitAllowed() => selected.length >= min;

    List<T> acceptedValue() => [
      for (var index = 0; index < choices.length; index++)
        if (selected.contains(index)) choices[index].value,
    ];

    if (linear) emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<List<T>>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<List<T>>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit(redrawFrame: !linear && stage == ChoiceProjectionStage.choices);
          continue;
        }
        if (stage == ChoiceProjectionStage.filter && !linear) {
          // The legacy rich filter editor swallowed escape and returned to the
          // choice stage without applying the draft filter.
          stage = ChoiceProjectionStage.choices;
          entry.reset();
          emit(includeEntry: false);
          continue;
        }
        return Cancelled<List<T>>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;

      final editing = linear || stage == ChoiceProjectionStage.filter;
      if (editing) {
        if (event is PromptRejectedInputEvent) {
          validation = event.reason;
          validationIsNotice = true;
          emit();
          continue;
        }
        if (event is PromptTextEvent) {
          entry.insert(event.text, event.paste, (message) {
            validation = message;
            validationIsNotice = true;
          });
          emit();
          continue;
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          final submitted = entry.submitted(
            stage == ChoiceProjectionStage.filter ? const {} : extraCommands,
            linear: linear,
          );
          final text = submitted.text;
          if (stage == ChoiceProjectionStage.filter) {
            if (linear &&
                !entry.containsPaste &&
                entry.synthetic < 0 &&
                entry.text == '/help') {
              transcriptHelp = _filterLinearHelp(const []);
              entry.reset();
              emit();
              continue;
            }
            if (linear &&
                !entry.containsPaste &&
                entry.synthetic < 0 &&
                entry.text == '/cancel') {
              return Cancelled<List<T>>();
            }
            filter = text;
            page = 0;
            focus = 0;
            stage = ChoiceProjectionStage.choices;
            entry.reset();
            emit(redrawFrame: true, includeEntry: linear);
            continue;
          }

          // Linear choice commands.
          if (!entry.containsPaste && entry.synthetic < 0) {
            if (entry.text == '/help') {
              transcriptHelp = _help(linear: true);
              entry.reset();
              emit();
              continue;
            }
            if (entry.text == '/cancel') return Cancelled<List<T>>();
            if (extraCommands.contains(entry.text)) {
              switch (entry.text) {
                case '/done':
                  final accepted = submitAllowed();
                  if (!accepted) {
                    validation = 'Minimum $min selections required.';
                  }
                  entry.reset();
                  emit(
                    includeEntry: !accepted,
                    submission: submissionEvidence(
                      entryText: text,
                      literal: submitted.literal,
                      containsPaste: submitted.containsPaste,
                      accepted: accepted,
                    ),
                  );
                  if (accepted) return Accepted<List<T>>(acceptedValue());
                  continue;
                case '/selected':
                  reviewRequested = true;
                case '/select-visible':
                  bulk(true);
                case '/clear-visible':
                  bulk(false);
                case '/next':
                  if ((page + 1) * pageSize < visible().length) page++;
                case '/previous':
                  if (page > 0) page--;
                case '/filter':
                  stage = ChoiceProjectionStage.filter;
                  filterPrompt = true;
              }
              final redraw = switch (entry.text) {
                '/select-visible' ||
                '/clear-visible' ||
                '/next' ||
                '/previous' => true,
                _ => false,
              };
              entry.reset();
              emit(redrawFrame: redraw);
              continue;
            }
          }
          final reference = int.tryParse(text);
          final visibleReferences = visible().map((index) => index + 1).toSet();
          if (reference == null ||
              reference < 1 ||
              reference > choices.length ||
              !visibleReferences.contains(reference)) {
            validation = 'Enter a visible choice reference.';
            validationIsPlain = true;
          } else {
            toggle(reference - 1);
          }
          entry.reset();
          emit(
            submission: ChoiceSubmission<T>(
              entry: text,
              references: reference == null ? const [] : [reference],
              values:
                  reference == null ||
                      reference < 1 ||
                      reference > choices.length
                  ? const []
                  : [choices[reference - 1].value],
              isLiteral: submitted.literal,
              containsPaste: submitted.containsPaste,
              accepted: false,
            ),
          );
          continue;
        }
        if (event is PromptKeyEvent) {
          switch (event.key) {
            case PromptSurfaceKey.arrowLeft:
              if (entry.pos > 0) entry.pos--;
            case PromptSurfaceKey.arrowRight:
              if (entry.pos < entry.chars.length) entry.pos++;
            case PromptSurfaceKey.home:
              entry.pos = 0;
            case PromptSurfaceKey.end:
              entry.pos = entry.chars.length;
            case PromptSurfaceKey.backspace:
              entry.erase(true);
            case PromptSurfaceKey.delete:
              entry.erase(false);
            default:
              break;
          }
        } else if (event is PromptGestureEvent &&
            event.modifiers.contains(PromptKeyModifier.control)) {
          if (event.key == 'A') entry.pos = 0;
          if (event.key == 'E') entry.pos = entry.chars.length;
        }
        emit();
        continue;
      }

      // Rich choice-stage controls.
      final items = visible();
      if (event is PromptKeyEvent) {
        switch (event.key) {
          case PromptSurfaceKey.arrowUp:
            if (focus > 0) {
              focus--;
              emit(redrawFrame: true);
            }
          case PromptSurfaceKey.arrowDown:
            if (focus < items.length - 1) {
              focus++;
              emit(redrawFrame: true);
            }
          case PromptSurfaceKey.enter:
            final accepted = submitAllowed();
            if (!accepted) validation = 'Minimum $min selections required.';
            emit(
              includeEntry: false,
              submission: submissionEvidence(
                entryText: '',
                literal: false,
                containsPaste: false,
                accepted: accepted,
              ),
            );
            if (accepted) return Accepted<List<T>>(acceptedValue());
          default:
            break;
        }
        continue;
      }
      if (event is PromptTextEvent) {
        if (!event.paste && event.text == ' ' && items.isNotEmpty) {
          toggle(items[focus]);
          emit(redrawFrame: true);
        } else if (!event.paste && event.text == '/') {
          stage = ChoiceProjectionStage.filter;
          entry.reset();
          filterPrompt = true;
          emit();
        }
        continue;
      }
      if (event is PromptGestureEvent &&
          event.modifiers.contains(PromptKeyModifier.control)) {
        switch (event.key) {
          case 'A':
            bulk(true);
            emit(redrawFrame: true);
          case 'X':
            bulk(false);
            emit(redrawFrame: true);
          case 'R':
            reviewRequested = true;
            emit();
        }
      }
    }
  }
}
