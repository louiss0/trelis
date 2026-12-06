/// Environment-agnostic template-constrained masked input behavior.
///
/// The immutable blueprint composes the general command-aware line editor for
/// interpretation, correction and choice entry, and owns slot-focused editing
/// as task state. It consumes decoded prompt events and emits immutable
/// projections; it does not know terminal acquisition, geometry, glyphs,
/// colour or output ownership.
library;

import 'package:characters/characters.dart';

import 'formatted_values.dart';
import 'help_menu.dart';
import 'masked_value_decoding.dart';
import 'presentation.dart';
import 'projection_line_editor.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// The interaction stage that requested component help.
enum ProjectionMaskHelpStage { slot, submit, interpretation, template, review }

/// Immutable masked-input configuration; each invocation creates its own state.
final class ProjectionMaskedInput {
  ProjectionMaskedInput(
    this.label, {
    required List<MaskTemplate> templates,
    this.initialValue,
    this.interpretation = MaskInterpretation.automatic,
    List<String> supplementaryHelp = const [],
  }) : templates = List.unmodifiable(templates),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty ||
        label.runes.any((c) => c < 32 || c == 127) ||
        templates.isEmpty ||
        templates.map((t) => t.name).toSet().length != templates.length) {
      throw ArgumentError('Invalid label or templates.');
    }
    if (initialValue != null) {
      final matching = templates.where((t) => t.name == initialValue!.template);
      if (matching.length != 1) {
        throw ArgumentError.value(initialValue, 'initialValue');
      }
      final template = matching.single;
      final rules = template.elements.whereType<MaskSlot>().toList();
      final slots = initialValue!.slots;
      if (slots.length != rules.length ||
          slots.indexed.any(
            (e) =>
                e.$2.isNotEmpty &&
                (e.$2.characters.length != 1 ||
                    e.$2.runes.any((c) => c < 32 || c == 127) ||
                    !rules[e.$1].accepts(e.$2)),
          )) {
        throw ArgumentError.value(initialValue, 'initialValue');
      }
      var i = 0;
      final formatted = template.elements
          .map((e) => e is MaskLiteral ? e.text : slots[i++])
          .join();
      if (formatted != initialValue!.formatted) {
        throw ArgumentError.value(initialValue, 'initialValue');
      }
    }
  }

  final String label;
  final List<MaskTemplate> templates;
  final MaskedValue? initialValue;
  final MaskInterpretation interpretation;

  /// Retained for contract compatibility. The legacy component accepted but
  /// did not present these rows, so the migration preserves that behavior.
  final List<String> supplementaryHelp;

  List<MaskedValue> decode(String text, {MaskInterpretation? as}) =>
      decodeMaskedValues(text, templates, interpretation: as ?? interpretation);

  String slotDescriptions(MaskedValue value) => value.slots.indexed
      .map((e) => 'slot ${e.$1 + 1}: ${e.$2.isEmpty ? "empty" : e.$2}')
      .join(', ');

  MaskTemplate templateNamed(String name) =>
      templates.singleWhere((template) => template.name == name);

  String format(MaskTemplate template, List<String> slots) {
    var index = 0;
    return template.elements
        .map((e) => e is MaskLiteral ? e.text : slots[index++])
        .join();
  }

  String templateShape(MaskTemplate template) {
    final parts = <String>[];
    var index = 0;
    for (final element in template.elements) {
      if (element is MaskLiteral) {
        parts.add('literal "${element.text}"');
      } else if (element is MaskSlot) {
        index++;
        parts.add(
          'slot $index (${element.description}${element.required ? ', required' : ', optional'})',
        );
      }
    }
    return parts.join(', ');
  }

  /// Stage-aware component help, preserving the legacy wording exactly.
  String help({
    required bool linear,
    ProjectionMaskHelpStage stage = ProjectionMaskHelpStage.slot,
    MaskTemplate? template,
    int? slot,
  }) {
    final shapeLine = template == null
        ? null
        : 'Template ${template.name}: ${templateShape(template)}.';
    final names = templates.map((t) => t.name).join(', ');
    if (linear) {
      return HelpMenu(
        title: 'MaskedInput — Entering a masked value',
        restrictions: const [
          'Literal characters are fixed formatting, not slot data.',
          '/done accepts only when every required slot is filled.',
        ],
        commands: [
          HelpEntry('/template', 'Choose one of: $names'),
          const HelpEntry('/edit', 'Correct a single slot'),
          const HelpEntry('/value', 'Replace whole raw or formatted value'),
          const HelpEntry('/review', 'List the current draft'),
          const HelpEntry('/done', 'Accept when every required slot is filled'),
          ...standardLinearCommands,
        ],
        commandNote: shortCommandQuotingNote,
        format: [?shapeLine],
      ).render();
    }
    return switch (stage) {
      ProjectionMaskHelpStage.submit => HelpMenu(
        title: 'MaskedInput — Submitting',
        restrictions: const [
          'Accepts only when every required slot is filled.',
          'Accepted value keeps its template, raw slots, formatted spelling, and interpretation.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Submit masked value'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [?shapeLine],
      ).render(),
      ProjectionMaskHelpStage.interpretation => HelpMenu(
        title: 'MaskedInput — Entering a raw or formatted value',
        restrictions: const [
          'Raw input is slot data only; formatted input must also match literal characters.',
          'An ambiguous entry lists every template and interpretation instead of guessing.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Submit value'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [?shapeLine],
      ).render(),
      ProjectionMaskHelpStage.template => HelpMenu(
        title: 'MaskedInput — Choosing a template',
        restrictions: const [
          'Chosen template applies its literal formatting to the same slot data and reopens ambiguity if multiple match.',
        ],
        shortcuts: const [
          HelpEntry('Enter', 'Confirm template number'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: ['Enter the number of a listed template.', ?shapeLine],
      ).render(),
      ProjectionMaskHelpStage.review => HelpMenu(
        title: 'MaskedInput — Reviewing the draft',
        restrictions: const [
          'Draft, template, raw, and formatted spellings stay visible; correct a slot or the whole value before submitting.',
        ],
        shortcuts: const [
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [?shapeLine],
      ).render(),
      ProjectionMaskHelpStage.slot => HelpMenu(
        title:
            'MaskedInput — Editing ${slot == null ? 'a slot' : 'slot $slot'}',
        restrictions: const [
          'One grapheme per slot; literal characters are fixed formatting rather than slot data.',
          'Paste fills slots atomically.',
        ],
        shortcuts: const [
          HelpEntry('Left/Right', 'Move caret between slots'),
          HelpEntry('Backspace', 'Clear previous slot'),
          HelpEntry('Delete', 'Clear focused slot'),
          HelpEntry('Enter', 'Submit'),
          HelpEntry('F1', 'Open help'),
          HelpEntry('Escape', 'Dismiss help or cancel'),
          HelpEntry('Ctrl+C', 'Interrupt'),
        ],
        format: [?shapeLine],
      ).render(),
    };
  }

  Future<PromptResult<MaskedValue>> prompt(PromptSurface surface) {
    if (templates.length == 1) {
      return surface.interaction == PromptSurfaceInteraction.rich
          ? _richFixed(surface)
          : _linearFixed(surface);
    }
    return surface.interaction == PromptSurfaceInteraction.rich
        ? _richAdaptive(surface)
        : _linearAdaptive(surface);
  }

  void _emit(
    PromptSurface surface,
    MaskedInputProjectionKind kind,
    String? text, {
    MaskedInputNoticeKind noticeKind = MaskedInputNoticeKind.state,
    String? title,
    String? body,
    MaskedInputDraftView? draft,
  }) => surface.present(
    MaskedInputProjection(
      label: DisplayText.from(label),
      kind: kind,
      noticeKind: noticeKind,
      text: text == null ? null : DisplayText.from(text),
      title: title == null ? null : DisplayText.from(title),
      body: body == null ? null : DisplayText.from(body),
      draft: draft,
    ),
  );

  void _line(PromptSurface surface, String text) =>
      _emit(surface, MaskedInputProjectionKind.line, text);

  void _warning(
    PromptSurface surface,
    String text, [
    MaskedInputNoticeKind kind = MaskedInputNoticeKind.state,
  ]) =>
      _emit(surface, MaskedInputProjectionKind.warning, text, noticeKind: kind);

  void _hint(PromptSurface surface, String text) =>
      _emit(surface, MaskedInputProjectionKind.hint, text);

  void _opening(PromptSurface surface, String title, String body) => _emit(
    surface,
    MaskedInputProjectionKind.opening,
    null,
    title: title,
    body: body,
  );

  MaskedInputDraftView _draftView({
    required MaskTemplate template,
    required List<MaskSlot> rules,
    required List<String> slots,
    required int focus,
    bool containsPaste = false,
  }) {
    final caretAtEnd = focus >= slots.length;
    final cue = caretAtEnd
        ? 'slot ${slots.length} complete; caret after the last slot'
        : 'slot ${focus + 1} of ${slots.length} (${rules[focus].description}); caret inside that slot';
    final pieces = <MaskedInputDraftPiece>[];
    var slotIndex = 0;
    for (final element in template.elements) {
      if (element is MaskLiteral) {
        pieces.add(MaskedInputDraftPiece.literal(element.text));
      } else {
        final value = slots[slotIndex];
        final focused = slotIndex == focus;
        pieces.add(
          MaskedInputDraftPiece.slot(
            text: focused ? '[$value]' : value,
            slotIndex: slotIndex,
            slotValue: value,
            slotDescription: rules[slotIndex].description,
            focused: focused,
          ),
        );
        slotIndex++;
      }
    }
    return MaskedInputDraftView(
      templateName: template.name,
      pieces: pieces,
      slotCount: slots.length,
      focus: focus,
      focusCue: cue,
      containsPaste: containsPaste,
    );
  }

  void _showRichDraft(
    PromptSurface surface, {
    required MaskTemplate template,
    required List<MaskSlot> rules,
    required List<String> slots,
    required int focus,
    bool containsPaste = false,
  }) {
    final draft = _draftView(
      template: template,
      rules: rules,
      slots: slots,
      focus: focus,
      containsPaste: containsPaste,
    );
    _opening(
      surface,
      '$label.',
      'Template: ${template.name}. Focus: ${draft.focusCue}.',
    );
    _emit(surface, MaskedInputProjectionKind.draft, null, draft: draft);
    _hint(
      surface,
      draft.caretAtEnd
          ? 'Enter submits; F1 opens help; Escape cancels; Ctrl+C interrupts.'
          : 'Left/Right move the caret; Enter submits; F1 opens help; Escape cancels; Ctrl+C interrupts.',
    );
  }

  Future<ProjectionLineEditResult> _edit(
    PromptSurface surface, {
    String initial = '',
    Set<String> commands = const {},
    String? richHelp,
    String? linearHelp,
  }) => ProjectionLineEditor(
    '',
    initialValue: initial,
    extraCommands: commands,
    clearHelpCommand: false,
    allowCommandPrefixes: false,
    richHelp: richHelp == null ? null : () => richHelp,
    linearHelp: linearHelp == null ? null : () => linearHelp,
  ).edit(surface);

  bool _ended(ProjectionLineEditResult result) =>
      result.action != ProjectionLineEditAction.submit &&
      result.action != ProjectionLineEditAction.command;

  PromptResult<MaskedValue> _endFrom(ProjectionLineEditAction action) {
    if (action == ProjectionLineEditAction.cancel) return Cancelled();
    if (action == ProjectionLineEditAction.interrupt) return Interrupted();
    return InputEnded();
  }

  Future<PromptResult<MaskedValue>> _richAdaptive(PromptSurface surface) async {
    var draft = initialValue?.formatted ?? '';
    var draftContainsPaste = false;
    _emit(surface, MaskedInputProjectionKind.heading, '$label.');
    _hint(
      surface,
      'Enter raw or formatted value. F1 opens help; Escape cancels; Ctrl+C interrupts.',
    );
    while (true) {
      final edit = await _edit(
        surface,
        initial: draft,
        richHelp: help(
          linear: false,
          stage: ProjectionMaskHelpStage.interpretation,
        ),
      );
      if (edit.action != ProjectionLineEditAction.submit) {
        return _endFrom(edit.action);
      }
      draft = edit.value;
      draftContainsPaste = edit.containsPaste;
      late final List<MaskedValue> matches;
      try {
        matches = decode(draft);
      } on MaskDecodingWorkLimit {
        _warning(
          surface,
          'Mask decoding work limit exceeded; draft preserved: $draft',
          MaskedInputNoticeKind.workLimit,
        );
        continue;
      }
      if (matches.length == 1) {
        final result = matches.single;
        _line(
          surface,
          'Selected template: ${result.template}. Raw: ${result.raw}. Formatted: ${result.formatted}.',
        );
        return _richFixed(
          surface,
          selectedTemplate: templateNamed(result.template),
          initial: result,
          initialContainsPaste: draftContainsPaste,
        );
      }
      if (matches.length < 2) {
        _warning(
          surface,
          'Invalid mask; draft preserved: $draft',
          MaskedInputNoticeKind.invalidMask,
        );
        continue;
      }
      _warning(
        surface,
        'Ambiguous value. Draft preserved: $draft',
        MaskedInputNoticeKind.ambiguousValue,
      );
      for (var i = 0; i < matches.length; i++) {
        _line(
          surface,
          '${i + 1}. ${matches[i].template}: ${slotDescriptions(matches[i])}',
        );
      }
      _line(surface, 'Choose a template number:');
      final choice = await _edit(
        surface,
        richHelp: help(linear: false, stage: ProjectionMaskHelpStage.template),
      );
      if (choice.action != ProjectionLineEditAction.submit) {
        return _endFrom(choice.action);
      }
      final index = int.tryParse(choice.value);
      if (index == null || index < 1 || index > matches.length) {
        _warning(
          surface,
          'Invalid template number; draft preserved: $draft',
          MaskedInputNoticeKind.invalidChoice,
        );
        continue;
      }
      final selected = matches[index - 1];
      _line(
        surface,
        'Selected template: ${selected.template}. Raw: ${selected.raw}. Formatted: ${selected.formatted}.',
      );
      return _richFixed(
        surface,
        selectedTemplate: templateNamed(selected.template),
        initial: selected,
        initialContainsPaste: draftContainsPaste,
      );
    }
  }

  Future<PromptResult<MaskedValue>> _linearAdaptive(
    PromptSurface surface,
  ) async {
    var draft = initialValue?.formatted ?? '';
    var selected = initialValue;
    var matches = <MaskedValue>[];
    void showTemplates() {
      for (var i = 0; i < matches.length; i++) {
        _line(
          surface,
          '${i + 1}. ${matches[i].template}: ${slotDescriptions(matches[i])}',
        );
      }
    }

    MaskTemplate? activeTemplate() {
      final current = selected;
      return current == null ? null : templateNamed(current.template);
    }

    Future<ProjectionLineEditResult> edit([
      String initial = '',
      Set<String> commands = const {},
    ]) => _edit(
      surface,
      initial: initial,
      commands: commands,
      linearHelp: help(linear: true, template: activeTemplate()),
      richHelp: help(
        linear: false,
        stage: ProjectionMaskHelpStage.interpretation,
        template: activeTemplate(),
      ),
    );

    _emit(surface, MaskedInputProjectionKind.heading, '$label.');
    _hint(
      surface,
      r'/template chooses an ambiguous template; /done submits. /help and /cancel are exact commands. Quote commands with a backslash; double a leading backslash. Identified paste is literal.',
    );
    while (true) {
      final editResult = await edit('', {
        '/template',
        '/value',
        '/edit',
        '/done',
        '/review',
      });
      if (_ended(editResult)) return _endFrom(editResult.action);
      if (editResult.action == ProjectionLineEditAction.submit ||
          editResult.value == '/value') {
        if (editResult.value == '/value') {
          _line(surface, 'Edit raw or formatted value:');
          final entry = await edit(draft);
          if (entry.action != ProjectionLineEditAction.submit) {
            return _endFrom(entry.action);
          }
          draft = entry.value;
        } else {
          draft = editResult.value;
        }
        selected = null;
        try {
          matches = decode(draft);
        } on MaskDecodingWorkLimit {
          matches = [];
          _warning(
            surface,
            'Mask decoding work limit exceeded; draft preserved: $draft',
            MaskedInputNoticeKind.workLimit,
          );
          continue;
        }
        if (matches.length == 1) {
          selected = matches.single;
          _line(
            surface,
            'Template: ${selected.template}. Raw: ${selected.raw}. Formatted: ${selected.formatted}.',
          );
        } else if (matches.length > 1) {
          _warning(
            surface,
            'Ambiguous value; choose a template with /template:',
            MaskedInputNoticeKind.ambiguousValue,
          );
          showTemplates();
        } else {
          _warning(
            surface,
            'Invalid mask; draft preserved: $draft',
            MaskedInputNoticeKind.invalidMask,
          );
        }
        continue;
      }
      if (editResult.value == '/edit') {
        if (selected == null) {
          _warning(surface, 'Choose a template before correcting a slot.');
          continue;
        }
        final current = selected;
        final rules = templateNamed(current.template).elements
            .whereType<MaskSlot>()
            .toList();
        _line(surface, 'Slot number:');
        final number = await edit();
        if (number.action != ProjectionLineEditAction.submit) {
          return _endFrom(number.action);
        }
        final slot = int.tryParse(number.value);
        if (slot == null || slot < 1 || slot > rules.length) {
          _warning(surface, 'Invalid slot number.');
          continue;
        }
        _line(surface, 'Enter replacement grapheme, or empty to clear:');
        final replacement = await edit();
        if (replacement.action != ProjectionLineEditAction.submit) {
          return _endFrom(replacement.action);
        }
        if (replacement.value.isNotEmpty &&
            (replacement.value.characters.length != 1 ||
                !rules[slot - 1].accepts(replacement.value))) {
          _warning(surface, 'Invalid slot value.');
          continue;
        }
        final slots = List<String>.of(current.slots);
        slots[slot - 1] = replacement.value;
        final template = templateNamed(current.template);
        draft = format(template, slots);
        selected = null;
        try {
          matches = decode(slots.join());
        } on MaskDecodingWorkLimit {
          matches = [];
          _warning(
            surface,
            'Mask decoding work limit exceeded; draft preserved: $draft',
            MaskedInputNoticeKind.workLimit,
          );
          continue;
        }
        selected = MaskedValue(current.template, slots, draft);
        if (matches.length > 1) {
          selected = null;
          _warning(
            surface,
            'Ambiguity reopened; draft preserved: $draft',
            MaskedInputNoticeKind.ambiguityReopened,
          );
          showTemplates();
        }
        continue;
      }
      if (editResult.value == '/review') {
        _line(surface, 'Draft: $draft');
        if (selected != null) {
          _line(
            surface,
            'Template: ${selected.template}. Raw: ${selected.raw}. Formatted: ${selected.formatted}.',
          );
        }
        showTemplates();
        continue;
      }
      if (editResult.value == '/done') {
        if (selected == null) {
          _warning(
            surface,
            'Choose an unambiguous template before submitting.',
          );
          continue;
        }
        final rules = templateNamed(selected.template).elements
            .whereType<MaskSlot>()
            .toList();
        if (selected.slots.indexed.any(
          (e) => rules[e.$1].required && e.$2.isEmpty,
        )) {
          _warning(surface, 'Required slots are incomplete.');
          continue;
        }
        return Accepted(selected);
      }
      if (matches.isEmpty) {
        _warning(
          surface,
          'Submit a value with multiple valid templates first.',
        );
        continue;
      }
      _line(surface, 'Template number:');
      showTemplates();
      final choice = await edit();
      if (choice.action != ProjectionLineEditAction.submit) {
        return _endFrom(choice.action);
      }
      final index = int.tryParse(choice.value);
      if (index == null || index < 1 || index > matches.length) {
        _warning(surface, 'Invalid template number.');
        continue;
      }
      selected = matches[index - 1];
      draft = selected.formatted;
      _line(
        surface,
        'Selected template: ${selected.template}. Raw: ${selected.raw}. Formatted: ${selected.formatted}.',
      );
    }
  }

  void _showLinearFixed(
    PromptSurface surface,
    MaskTemplate template,
    List<MaskSlot> rules,
    List<String> slots, {
    bool first = false,
    String? compactHint,
  }) {
    final body =
        'Template: ${template.name}. Raw: ${slots.join()}. Formatted: ${format(template, slots)}.';
    if (first) {
      _emit(
        surface,
        MaskedInputProjectionKind.fixedOpening,
        compactHint,
        title: '$label.',
        body: body,
        draft: _draftView(
          template: template,
          rules: rules,
          slots: slots,
          focus: slots.length,
        ),
      );
      return;
    }
    _opening(surface, '$label.', body);
    for (var i = 0; i < slots.length; i++) {
      _line(
        surface,
        'Slot ${i + 1}: ${slots[i].isEmpty ? "empty" : slots[i]} (${rules[i].description}).',
      );
    }
  }

  Future<PromptResult<MaskedValue>> _linearFixed(PromptSurface surface) async {
    final template = templates.single;
    final rules = template.elements.whereType<MaskSlot>().toList();
    var slots = initialValue == null
        ? List<String>.filled(rules.length, '')
        : List<String>.of(initialValue!.slots);
    String? pendingDraft;
    String formatted() => format(template, slots);
    Future<ProjectionLineEditResult> edit([
      String initial = '',
      Set<String> commands = const {},
    ]) => _edit(
      surface,
      initial: initial,
      commands: commands,
      linearHelp: help(linear: true, template: template),
    );

    const compactHint =
        r'/edit corrects a slot; /value edits the formatted value; /done submits. /help and /cancel are exact commands. Quote commands with a backslash; double a leading backslash. Identified paste is literal.';
    _showLinearFixed(
      surface,
      template,
      rules,
      slots,
      first: true,
      compactHint: compactHint,
    );
    while (true) {
      final command = await edit('', {'/edit', '/value', '/done', '/review'});
      if (_ended(command)) return _endFrom(command.action);
      if (command.action == ProjectionLineEditAction.command &&
          command.value == '/review') {
        _showLinearFixed(surface, template, rules, slots);
        continue;
      }
      if (command.action == ProjectionLineEditAction.command &&
          command.value == '/done') {
        if (pendingDraft != null) {
          _warning(
            surface,
            'Resolve the preserved draft with /value before submitting.',
          );
          continue;
        }
        if (slots.indexed.any((e) => rules[e.$1].required && e.$2.isEmpty)) {
          _warning(surface, 'Required slots are incomplete.');
          continue;
        }
        return Accepted(
          MaskedValue(template.name, List.unmodifiable(slots), formatted()),
        );
      }
      if (command.action == ProjectionLineEditAction.command &&
          command.value == '/edit') {
        _line(surface, 'Slot number:');
        final number = await edit();
        if (number.action != ProjectionLineEditAction.submit) {
          return _endFrom(number.action);
        }
        final index = int.tryParse(number.value);
        if (index == null || index < 1 || index > slots.length) {
          _warning(surface, 'Invalid slot number.');
          continue;
        }
        _line(surface, 'Enter replacement grapheme, or empty to clear:');
        final replacement = await edit();
        if (replacement.action != ProjectionLineEditAction.submit) {
          return _endFrom(replacement.action);
        }
        if (replacement.value.isNotEmpty &&
            (replacement.value.characters.length != 1 ||
                !rules[index - 1].accepts(replacement.value))) {
          _warning(surface, 'Invalid slot value.');
          continue;
        }
        slots[index - 1] = replacement.value;
        _showLinearFixed(surface, template, rules, slots);
        continue;
      }
      var value = command.value;
      if (command.action == ProjectionLineEditAction.command &&
          command.value == '/value') {
        _line(surface, 'Edit formatted value:');
        final entry = await edit(pendingDraft ?? formatted());
        if (entry.action != ProjectionLineEditAction.submit) {
          return _endFrom(entry.action);
        }
        value = entry.value;
      }
      pendingDraft = value;
      late final List<MaskedValue> matches;
      try {
        matches = decode(value);
      } on MaskDecodingWorkLimit {
        _warning(
          surface,
          'Mask decoding work limit exceeded; draft preserved: $value',
          MaskedInputNoticeKind.workLimit,
        );
        continue;
      }
      if (matches.length == 1) {
        pendingDraft = null;
        slots = List.of(matches.single.slots);
        _showLinearFixed(surface, template, rules, slots);
      } else if (matches.length > 1) {
        _warning(
          surface,
          'Choose an interpretation; draft preserved: $value',
          MaskedInputNoticeKind.ambiguousValue,
        );
        for (var i = 0; i < matches.length; i++) {
          final description = matches[i].slots.indexed
              .map((e) => 'slot ${e.$1 + 1}: ${e.$2.isEmpty ? "empty" : e.$2}')
              .join(', ');
          _line(
            surface,
            '${i + 1}. ${matches[i].interpretation.name}: $description',
          );
        }
        final choice = await edit();
        if (choice.action != ProjectionLineEditAction.submit) {
          return _endFrom(choice.action);
        }
        final index = int.tryParse(choice.value);
        if (index == null || index < 1 || index > matches.length) {
          _warning(
            surface,
            'Invalid interpretation number; draft preserved: $value',
          );
        } else {
          pendingDraft = null;
          slots = List.of(matches[index - 1].slots);
          _showLinearFixed(surface, template, rules, slots);
        }
      } else {
        _warning(surface, 'Invalid value; draft: $value');
      }
    }
  }

  Future<PromptResult<MaskedValue>> _richFixed(
    PromptSurface surface, {
    MaskTemplate? selectedTemplate,
    MaskedValue? initial,
    bool initialContainsPaste = false,
  }) async {
    final template = selectedTemplate ?? templates.single;
    initial ??= initialValue;
    final rules = template.elements.whereType<MaskSlot>().toList();
    final slots = initial == null
        ? List<String>.filled(rules.length, '')
        : List<String>.of(initial.slots);
    var focus = initial == null ? 0 : slots.length;
    var provenance = initial?.interpretation ?? MaskInterpretation.automatic;
    int? lastTyped;
    var edited = false;
    var ambiguityAnnounced = false;
    var helpVisible = false;
    final slotPasteProvenance = List<bool>.filled(
      slots.length,
      initialContainsPaste,
    );
    bool slotsContainPaste() => slotPasteProvenance.contains(true);
    void show() => _showRichDraft(
      surface,
      template: template,
      rules: rules,
      slots: slots,
      focus: focus,
      containsPaste: slotsContainPaste(),
    );

    void typeGrapheme(String key) {
      provenance = MaskInterpretation.automatic;
      final prior = lastTyped;
      if (prior != null && (slots[prior] + key).characters.length == 1) {
        final combined = slots[prior] + key;
        if (rules[prior].accepts(combined)) {
          edited = true;
          slotPasteProvenance[prior] = false;
          slots[prior] = combined;
        } else {
          _warning(surface, 'Slot does not accept that grapheme.');
        }
      } else if (focus < slots.length && rules[focus].accepts(key)) {
        edited = true;
        slotPasteProvenance[focus] = false;
        slots[focus] = key;
        lastTyped = focus++;
      } else {
        lastTyped = null;
        _warning(surface, 'Slot does not accept that grapheme.');
      }
    }

    show();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (!helpVisible) return Cancelled();
        helpVisible = false;
        _line(surface, 'Help dismissed.');
        show();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (helpVisible) continue;
        helpVisible = true;
        _line(
          surface,
          focus >= slots.length
              ? help(
                  linear: false,
                  stage: ProjectionMaskHelpStage.submit,
                  template: template,
                )
              : help(linear: false, template: template, slot: focus + 1),
        );
        continue;
      }
      if (helpVisible) continue;
      if (event is PromptRejectedInputEvent) {
        _warning(surface, event.reason, MaskedInputNoticeKind.pasteRejected);
        continue;
      }
      if (event is PromptTextEvent && event.paste) {
        var paste = event.text;
        if (paste.runes.any((c) => c < 32 || c == 127)) {
          _warning(
            surface,
            'Paste rejected: single-line printable text only.',
            MaskedInputNoticeKind.pasteRejected,
          );
          continue;
        }
        late List<MaskedValue> matches;
        while (true) {
          try {
            matches = decode(paste);
            break;
          } on MaskDecodingWorkLimit {
            _warning(
              surface,
              'Mask decoding work limit exceeded; edit preserved paste: $paste',
              MaskedInputNoticeKind.workLimit,
            );
            final correction = await _edit(
              surface,
              initial: paste,
              richHelp: help(
                linear: false,
                template: template,
                slot: focus < slots.length ? focus + 1 : null,
              ),
            );
            if (correction.action != ProjectionLineEditAction.submit) {
              return _endFrom(correction.action);
            }
            paste = correction.value;
          }
        }
        if (matches.length > 1 ||
            (matches.length == 1 && matches.single.template != template.name)) {
          _warning(
            surface,
            'Paste requires template or interpretation resolution. Draft preserved: $paste',
            MaskedInputNoticeKind.pasteResolution,
          );
          for (var i = 0; i < matches.length; i++) {
            final positions = matches[i].slots.indexed
                .map(
                  (e) => 'slot ${e.$1 + 1}: ${e.$2.isEmpty ? "empty" : e.$2}',
                )
                .join(', ');
            _line(
              surface,
              '${i + 1}. ${matches[i].template}: ${matches[i].interpretation.name}, raw ${matches[i].raw}, formatted ${matches[i].formatted}; $positions',
            );
          }
          _line(
            surface,
            'Choose a number, or press Enter to keep the current value:',
          );
          final choice = await _edit(
            surface,
            richHelp: help(
              linear: false,
              stage: ProjectionMaskHelpStage.template,
              template: template,
            ),
          );
          if (choice.action != ProjectionLineEditAction.submit) {
            return _endFrom(choice.action);
          }
          final index = int.tryParse(choice.value);
          if (index != null && index >= 1 && index <= matches.length) {
            final selected = matches[index - 1];
            _line(surface, 'Selected template: ${selected.template}.');
            return _richFixed(
              surface,
              selectedTemplate: templateNamed(selected.template),
              initial: selected,
              initialContainsPaste: true,
            );
          }
          show();
          continue;
        }
        if (matches.length == 1 && matches.single.template == template.name) {
          slots.setAll(0, matches.single.slots);
          slotPasteProvenance.setAll(0, List<bool>.filled(slots.length, true));
          provenance = matches.single.interpretation;
          focus = slots.length;
          lastTyped = null;
        } else {
          final capacity = template.elements.fold<int>(
            0,
            (total, element) =>
                total +
                (element is MaskLiteral ? element.text.characters.length : 1),
          );
          if (paste.characters.length > capacity) {
            _warning(surface, 'Paste rejected: exceeds template capacity.');
          } else {
            _warning(
              surface,
              'Paste requires template or interpretation resolution.',
            );
          }
          _warning(surface, 'Draft preserved: $paste');
        }
        show();
        continue;
      }

      if (event is! PromptTextEvent) lastTyped = null;
      if (event is PromptKeyEvent) {
        if (event.key == PromptSurfaceKey.arrowLeft && focus > 0) focus--;
        if (event.key == PromptSurfaceKey.arrowRight && focus < slots.length) {
          focus++;
        }
        if ((event.key == PromptSurfaceKey.backspace ||
                event.key == PromptSurfaceKey.backspaceDelete) &&
            focus > 0) {
          slots[--focus] = '';
          slotPasteProvenance[focus] = false;
          edited = true;
          provenance = MaskInterpretation.automatic;
        }
        // The legacy byte loop erased for DEL and then still ran its printable
        // branch because DEL is codepoint 127. Preserve that observable quirk:
        // slot rules almost always reject the control grapheme and emit the
        // warning, but a rule that accepts it receives exactly the legacy byte.
        if (event.key == PromptSurfaceKey.backspaceDelete) {
          typeGrapheme('');
        }
        if (event.key == PromptSurfaceKey.delete && focus < slots.length) {
          slots[focus] = '';
          slotPasteProvenance[focus] = false;
          edited = true;
          provenance = MaskInterpretation.automatic;
        }
        if (event.key == PromptSurfaceKey.enter) {
          if (slots.indexed.any(
            (entry) => rules[entry.$1].required && entry.$2.isEmpty,
          )) {
            _warning(surface, 'Required slots are incomplete.');
          } else {
            if (edited && templates.length > 1) {
              late final List<MaskedValue> matches;
              try {
                matches = decode(slots.join(), as: MaskInterpretation.raw);
              } on MaskDecodingWorkLimit {
                _warning(
                  surface,
                  'Mask decoding work limit exceeded; slots preserved for correction.',
                  MaskedInputNoticeKind.workLimit,
                );
                show();
                continue;
              }
              if (matches.length > 1) {
                _warning(
                  surface,
                  'Ambiguity reopened; draft preserved: ${slots.join()}',
                  MaskedInputNoticeKind.ambiguityReopened,
                );
                for (var i = 0; i < matches.length; i++) {
                  _line(
                    surface,
                    '${i + 1}. ${matches[i].template}: ${matches[i].formatted}; ${slotDescriptions(matches[i])}',
                  );
                }
                _line(surface, 'Choose a template number:');
                final choice = await _edit(
                  surface,
                  richHelp: help(
                    linear: false,
                    stage: ProjectionMaskHelpStage.template,
                    template: template,
                  ),
                );
                if (choice.action != ProjectionLineEditAction.submit) {
                  return _endFrom(choice.action);
                }
                final index = int.tryParse(choice.value);
                if (index == null || index < 1 || index > matches.length) {
                  _warning(surface, 'Invalid template number.');
                  continue;
                }
                final selected = matches[index - 1];
                _line(surface, 'Selected template: ${selected.template}.');
                return _richFixed(
                  surface,
                  selectedTemplate: templateNamed(selected.template),
                  initial: selected,
                  initialContainsPaste: slotsContainPaste(),
                );
              }
            }
            return Accepted(
              MaskedValue(
                template.name,
                List.unmodifiable(slots),
                format(template, slots),
                interpretation: provenance,
              ),
            );
          }
        }
      } else if (event is PromptTextEvent && !event.paste) {
        typeGrapheme(event.text);
      }
      if (edited && templates.length > 1) {
        try {
          final ambiguous =
              decode(slots.join(), as: MaskInterpretation.raw).length > 1;
          if (ambiguous && !ambiguityAnnounced) {
            _warning(
              surface,
              'Ambiguity reopened; draft preserved: ${slots.join()}',
              MaskedInputNoticeKind.ambiguityReopened,
            );
          }
          ambiguityAnnounced = ambiguous;
        } on MaskDecodingWorkLimit {
          _warning(
            surface,
            'Mask decoding work limit exceeded; slots preserved for correction.',
            MaskedInputNoticeKind.workLimit,
          );
        }
      }
      show();
    }
  }
}
