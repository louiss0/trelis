/// Environment-agnostic keybind behavior for the projection architecture.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, or which terminal capabilities were detected.
library;

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'key_capture_behavior.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Keybind token-validation and catalog helpers shared by the cell workflow
/// and linear declaration entry. These are pure task semantics: no terminal
/// facts appear here.
final class KeybindGestureGrammar {
  KeybindGestureGrammar({
    required List<String> modifiers,
    List<String> symbols = KeybindGestureGrammar.defaultSymbols,
    required int? modifierKeyLimit,
    required int? keyLimit,
    required List<String> initialValue,
  }) : modifiers = List.unmodifiable(modifiers),
       symbols = List.unmodifiable(symbols),
       modifierKeyLimit = modifierKeyLimit ?? modifiers.length,
       keyLimit = keyLimit ?? symbols.length {
    const canonical = {'Ctrl', 'Alt', 'Shift', 'Meta'};
    if (modifiers.isEmpty) {
      throw ArgumentError.value(
        modifiers,
        'modifiers',
        'at least one modifier is required',
      );
    }
    final modifierCatalog = <String>{};
    for (final entry in modifiers) {
      if (!canonical.contains(entry)) {
        throw ArgumentError.value(
          entry,
          'modifiers',
          'must be Ctrl, Alt, Shift or Meta',
        );
      }
      if (!modifierCatalog.add(entry)) {
        throw ArgumentError.value(entry, 'modifiers', 'duplicate modifier');
      }
    }
    if (symbols.isEmpty) {
      throw ArgumentError.value(
        symbols,
        'symbols',
        'at least one key symbol is required',
      );
    }
    final symbolCatalog = <String>{};
    for (final entry in symbols) {
      final gesture = parseDeclaredKeyGesture(entry);
      if (gesture == null ||
          gesture.modifiers.isNotEmpty ||
          modifiers.contains(entry)) {
        throw ArgumentError.value(entry, 'symbols', 'invalid key symbol');
      }
      if (!symbolCatalog.add(entry)) {
        throw ArgumentError.value(entry, 'symbols', 'duplicate key symbol');
      }
    }
    if (this.modifierKeyLimit < 1 || this.modifierKeyLimit > modifiers.length) {
      throw ArgumentError.value(
        this.modifierKeyLimit,
        'modifierKeyLimit',
        'must be between 1 and the modifier catalog size',
      );
    }
    if (this.keyLimit < 1 || this.keyLimit > symbols.length) {
      throw ArgumentError.value(
        this.keyLimit,
        'keyLimit',
        'must be between 1 and the symbol catalog size',
      );
    }
    if (initialValue.isNotEmpty) {
      final seed = initialValue.length == 1
          ? [initialValue.single, null]
          : initialValue;
      final error = tokensError(seed);
      if (error != null) {
        throw ArgumentError.value(initialValue, 'initialValue', error);
      }
    }
  }

  /// The default modifier catalog: `Ctrl`, `Alt`, `Shift`, `Meta`.
  static const defaultModifiers = ['Ctrl', 'Alt', 'Shift', 'Meta'];

  /// The default key-symbol catalog: letters, digits, `F1`–`F12` and the
  /// named keys of the declaration grammar.
  static const defaultSymbols = [
    'A',
    'B',
    'C',
    'D',
    'E',
    'F',
    'G',
    'H',
    'I',
    'J',
    'K',
    'L',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'U',
    'V',
    'W',
    'X',
    'Y',
    'Z',
    'a',
    'b',
    'c',
    'd',
    'e',
    'f',
    'g',
    'h',
    'i',
    'j',
    'k',
    'l',
    'm',
    'n',
    'o',
    'p',
    'q',
    'r',
    's',
    't',
    'u',
    'v',
    'w',
    'x',
    'y',
    'z',
    '0',
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    'F1',
    'F2',
    'F3',
    'F4',
    'F5',
    'F6',
    'F7',
    'F8',
    'F9',
    'F10',
    'F11',
    'F12',
    'Enter',
    'Tab',
    'Escape',
    'Space',
    'Backspace',
    'Delete',
    'Insert',
    'Home',
    'End',
    'PageUp',
    'PageDown',
    'ArrowUp',
    'ArrowDown',
    'ArrowLeft',
    'ArrowRight',
  ];

  /// The minimum number of cells in a gesture.
  static const minimumCells = 2;

  final List<String> modifiers;
  final List<String> symbols;
  final int modifierKeyLimit;
  final int keyLimit;

  /// Splits a linear or pasted draft into candidate tokens, accepting both
  /// the `Ctrl+B` declaration spelling and comma separation.
  List<String> tokenize(String value) => value.split(RegExp(r'[+,]'));

  /// The leading run of [tokens] that names catalog modifiers.
  int leadingModifiers(List<String?> tokens) {
    var count = 0;
    while (count < tokens.length && modifiers.contains(tokens[count])) {
      count++;
    }
    return count;
  }

  /// Whole-gesture token validation: at least [minimumCells] tokens, a
  /// non-empty leading run of [modifiers] members within [modifierKeyLimit],
  /// the rest [symbols] members within [keyLimit], and no token repeating.
  String? tokensError(List<String?> tokens) {
    if (tokens.length < minimumCells) {
      return 'a keybind needs at least a modifier and a key.';
    }
    final keyStart = leadingModifiers(tokens);
    if (keyStart == 0 || keyStart == tokens.length) {
      return 'a keybind needs at least a modifier and a key.';
    }
    if (keyStart > modifierKeyLimit) {
      return 'a keybind keeps at most $modifierKeyLimit modifier cells.';
    }
    if (tokens.length - keyStart > keyLimit) {
      return 'a keybind keeps at most $keyLimit key cells.';
    }
    final seen = <String>{};
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == null) continue;
      final catalog = i < keyStart ? modifiers : symbols;
      if (!catalog.contains(token)) {
        return i < keyStart
            ? "'$token' is not a modifier symbol."
            : "'$token' is not a bindable key symbol.";
      }
      if (!seen.add(token)) {
        return "'$token' is already used in this gesture.";
      }
    }
    return null;
  }

  /// The same validation for a raw text draft.
  String? draftError(String value) => tokensError(tokenize(value));

  /// A catalog rendered for help: symbols grouped by category (letters,
  /// digits, function keys, named keys); anything else listed plainly.
  String catalogDescription(List<String> catalog) {
    final letters = <String>[];
    final digits = <String>[];
    final functionKeys = <String>[];
    final namedKeys = <String>[];
    for (final entry in catalog) {
      if (RegExp(r'^[A-Za-z]$').hasMatch(entry)) {
        letters.add(entry);
      } else if (RegExp(r'^[0-9]$').hasMatch(entry)) {
        digits.add(entry);
      } else if (RegExp(r'^F\d+$').hasMatch(entry)) {
        functionKeys.add(entry);
      } else {
        namedKeys.add(entry);
      }
    }
    final groups = <String>[
      if (letters.isNotEmpty) 'letters ${letters.join(', ')}',
      if (digits.isNotEmpty) 'digits ${digits.join(', ')}',
      if (functionKeys.isNotEmpty) 'function keys ${functionKeys.join(', ')}',
      if (namedKeys.isNotEmpty) 'named keys ${namedKeys.join(', ')}',
    ];
    return groups.length == 1 ? catalog.join(', ') : groups.join('; ');
  }
}

/// Immutable keybind configuration; each invocation creates its own state.
final class ProjectionKeybind {
  ProjectionKeybind(
    this.label, {
    List<String> modifiers = KeybindGestureGrammar.defaultModifiers,
    List<String> symbols = KeybindGestureGrammar.defaultSymbols,
    int? modifierKeyLimit,
    int? keyLimit,
    List<String> initialValue = const [],
    this.joined = false,
    List<String> supplementaryHelp = const [],
  }) : grammar = KeybindGestureGrammar(
         modifiers: modifiers,
         symbols: symbols,
         modifierKeyLimit: modifierKeyLimit,
         keyLimit: keyLimit,
         initialValue: initialValue,
       ),
       initialValue = List.unmodifiable(initialValue),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
  }

  final String label;
  final KeybindGestureGrammar grammar;
  final List<String> initialValue;
  final bool joined;
  final List<String> supplementaryHelp;

  String get declaredNote =>
      'Selected symbols compose a declaration; declarations are '
      'unverified and do not prove delivery or freedom from conflicts. '
      'Ctrl+C and Escape are reserved for interruption and cancellation.';

  String withSupplementary(String help) => supplementaryHelp.isEmpty
      ? help
      : '$help\n${supplementaryHelp.join('\n')}';

  /// Stage help leading with the focused cell and the catalog rules.
  String cellHelp(int focus, int cellCount, int modifierCells) {
    final role = focus < modifierCells ? 'modifier' : 'key';
    final catalog = grammar.catalogDescription(
      focus < modifierCells ? grammar.modifiers : grammar.symbols,
    );
    return HelpMenu(
      title: 'Keybind — cell ${focus + 1} of $cellCount ($role cell)',
      warnings: [declaredNote],
      restrictions: [
        'Modifier cells lead (${grammar.modifiers.join(', ')}, up to ${grammar.modifierKeyLimit}); key cells follow (up to ${grammar.keyLimit}).',
        'No symbol may be used twice; keep at least one modifier cell and one key cell.',
        'Enter submits once every cell is set and no symbol repeats.',
      ],
      shortcuts: const [
        HelpEntry('Up/Down', 'Cycle unused catalog entries (wraparound)'),
        HelpEntry(
          'Tab / Shift+Tab / Ctrl+B / Left / Right',
          'Move focus across cells',
        ),
        HelpEntry('+', 'Insert unset cell of focused role'),
        HelpEntry('-', 'Remove focused cell'),
        HelpEntry('Enter', 'Submit gesture'),
        HelpEntry('F1', 'Open help'),
        HelpEntry('Escape', 'Dismiss help or cancel'),
        HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      format: ['This cell\'s catalog: $catalog.'],
      notes: supplementaryHelp,
    ).render();
  }

  /// Help for the linear declaration entry.
  String get linearHelp => HelpMenu(
    title: 'Keybind',
    warnings: [declaredNote],
    restrictions: [
      'One or more modifier symbols first (${grammar.modifiers.join(', ')}, up to ${grammar.modifierKeyLimit}), then one or more key symbols (up to ${grammar.keyLimit}), none repeating.',
    ],
    commands: standardLinearCommands,
    commandNote: shortCommandQuotingNote,
    format: [
      'Enter one gesture declaration such as Ctrl+B or Ctrl+Shift+B.',
      'Key symbols: ${grammar.catalogDescription(grammar.symbols)}.',
    ],
    notes: supplementaryHelp,
  ).render();

  /// The accepted payload: the ordered tokens or their `+`-joined form.
  Object assemble(List<String> tokens) => joined ? tokens.join('+') : tokens;

  /// Runs the keybind workflow over decoded surface events.
  Future<PromptResult<Object>> prompt(PromptSurface surface) async {
    if (surface.interaction == PromptSurfaceInteraction.rich) {
      return KeybindCellWorkflow(surface, this).run();
    }
    return KeybindLinearWorkflow(surface, this).run();
  }
}

/// The rich symbol-cell keybind state machine. One instance per invocation.
final class KeybindCellWorkflow {
  KeybindCellWorkflow(this.surface, this.config)
    : cells = [
        for (final token in config.initialValue) token,
        for (
          var i = config.initialValue.length;
          i < KeybindGestureGrammar.minimumCells;
          i++
        )
          null,
      ] {
    final seededModifiers = config.grammar.leadingModifiers(cells);
    modifierCells = seededModifiers == 0 ? 1 : seededModifiers;
  }

  final PromptSurface surface;
  final ProjectionKeybind config;
  final List<String?> cells;
  late int modifierCells;
  var focus = 0;
  var helpActive = false;

  KeybindGestureGrammar get grammar => config.grammar;

  void emit({KeybindNotice? notice}) {
    surface.present(
      KeybindProjection(
        label: DisplayText.from(config.label),
        cells: List.unmodifiable(cells),
        focus: focus,
        modifierCells: modifierCells,
        help: helpActive
            ? [
                for (final line
                    in config
                        .cellHelp(focus, cells.length, modifierCells)
                        .split('\n'))
                  DisplayText.from(line),
              ]
            : null,
        helpActive: helpActive,
        notice: notice,
      ),
    );
  }

  List<String> catalogFor(int index) =>
      index < modifierCells ? grammar.modifiers : grammar.symbols;

  Set<String> usedElsewhere(int index) => {
    for (var i = 0; i < cells.length; i++)
      if (i != index && cells[i] != null) cells[i]!,
  };

  /// Ordered whole-draft validation: the first unset cell fails with a
  /// message naming its position, then the first repeated symbol.
  ({int index, String message})? failure() {
    for (var i = 0; i < cells.length; i++) {
      if (cells[i] == null) {
        return (
          index: i,
          message: 'cell ${i + 1} is unset; choose a symbol with Up or Down.',
        );
      }
    }
    final seen = <String>{};
    for (var i = 0; i < cells.length; i++) {
      final token = cells[i]!;
      if (!seen.add(token)) {
        return (
          index: i,
          message:
              "cell ${i + 1} repeats '$token'; each symbol is used "
              'at most once.',
        );
      }
    }
    return null;
  }

  /// Distributes an identified paste across the symbol cells, exactly as
  /// direct symbol entry does.
  ({String? notice, bool applied}) applyPaste(String payload) {
    if (payload.isEmpty ||
        payload.runes.any((r) => r < 32 || r == 127) ||
        payload.trim() != payload) {
      return (
        notice: 'Paste rejected: declaration symbols only.',
        applied: false,
      );
    }
    final tokens = grammar.tokenize(payload);
    if (tokens.length == 1) {
      final token = tokens.single;
      if (!catalogFor(focus).contains(token)) {
        return (
          notice:
              "'$token' is not a ${focus < modifierCells ? 'modifier' : 'key'} "
              'symbol.',
          applied: false,
        );
      }
      if (usedElsewhere(focus).contains(token)) {
        return (
          notice: "'$token' is already used in this gesture.",
          applied: false,
        );
      }
      cells[focus] = token;
      return (notice: null, applied: true);
    }
    final error = grammar.tokensError(tokens);
    if (error != null) {
      return (notice: 'Paste rejected: $error', applied: false);
    }
    cells
      ..clear()
      ..addAll(tokens);
    modifierCells = grammar.leadingModifiers(tokens);
    focus = cells.length - 1;
    return (notice: null, applied: true);
  }

  /// Runs the cell workflow to its outcome.
  Future<PromptResult<Object>> run() async {
    emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted();
      }
      if (helpActive) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          helpActive = false;
          emit();
        }
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        helpActive = true;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        return Cancelled();
      }
      if (event is PromptRejectedInputEvent) {
        emit(notice: KeybindNotice(event.reason));
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final error = failure();
        if (error != null) {
          focus = error.index;
          emit(notice: KeybindNotice(error.message));
          continue;
        }
        return Accepted(config.assemble([for (final cell in cells) cell!]));
      }
      if (event is PromptKeyEvent &&
          (event.key == PromptSurfaceKey.tab ||
              event.key == PromptSurfaceKey.arrowRight)) {
        focus = (focus + 1) % cells.length;
        emit();
        continue;
      }
      if (event is PromptKeyEvent &&
          (event.key == PromptSurfaceKey.backtab ||
              event.key == PromptSurfaceKey.arrowLeft)) {
        focus = (focus + cells.length - 1) % cells.length;
        emit();
        continue;
      }
      if (event is PromptGestureEvent &&
          event.key == 'B' &&
          event.modifiers.length == 1 &&
          event.modifiers.contains(PromptKeyModifier.control)) {
        focus = (focus + cells.length - 1) % cells.length;
        emit();
        continue;
      }
      if (event is PromptKeyEvent &&
          (event.key == PromptSurfaceKey.arrowUp ||
              event.key == PromptSurfaceKey.arrowDown)) {
        final catalog = [
          for (final entry in catalogFor(focus))
            if (!usedElsewhere(focus).contains(entry)) entry,
        ];
        if (catalog.isEmpty) {
          emit(
            notice: KeybindNotice(
              'No unused ${focus < modifierCells ? 'modifier' : 'key'} symbols '
              'remain for cell ${focus + 1}.',
            ),
          );
          continue;
        }
        final current = cells[focus];
        final index = current == null ? -1 : catalog.indexOf(current);
        cells[focus] = index < 0
            ? catalog[0]
            : catalog[(index +
                      (event.key == PromptSurfaceKey.arrowDown
                          ? 1
                          : catalog.length - 1)) %
                  catalog.length];
        emit();
        continue;
      }
      if (event is PromptTextEvent && !event.paste) {
        final text = event.text;
        if (text == '+' || text == '=') {
          KeybindNotice? notice;
          if (focus < modifierCells) {
            if (modifierCells >= grammar.modifierKeyLimit) {
              notice = KeybindNotice(
                'A keybind keeps at most ${grammar.modifierKeyLimit} modifier cells.',
              );
            } else {
              cells.insert(focus + 1, null);
              modifierCells++;
              focus++;
            }
          } else {
            if (cells.length - modifierCells >= grammar.keyLimit) {
              notice = KeybindNotice(
                'A keybind keeps at most ${grammar.keyLimit} key cells.',
              );
            } else {
              cells.insert(focus + 1, null);
              focus++;
            }
          }
          emit(notice: notice);
          continue;
        }
        if (text == '-' || text == '_') {
          KeybindNotice? notice;
          final isModifier = focus < modifierCells;
          if ((isModifier && modifierCells <= 1) ||
              (!isModifier && cells.length - modifierCells <= 1)) {
            notice = const KeybindNotice(
              'A keybind needs at least one modifier cell and at least '
              'one key cell.',
            );
          } else {
            cells.removeAt(focus);
            if (isModifier) modifierCells--;
            if (focus >= cells.length) focus = cells.length - 1;
          }
          emit(notice: notice);
          continue;
        }
        emit();
        continue;
      }
      if (event is PromptTextEvent && event.paste) {
        final paste = applyPaste(event.text);
        emit(
          notice: paste.notice == null ? null : KeybindNotice(paste.notice!),
        );
        continue;
      }
      // Every other input is a no-op inside a select-based gesture cell.
      emit();
    }
  }
}

/// Linear keybind entry: one gesture declaration typed through the shared
/// command-aware text contract, validated as a whole draft.
final class KeybindLinearWorkflow {
  KeybindLinearWorkflow(this.surface, this.config);

  final PromptSurface surface;
  final ProjectionKeybind config;

  Future<PromptResult<Object>> run() async {
    var chars = config.initialValue.join('+').characters.toList();
    var caret = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var helpVisible = false;
    var helpTranscriptPending = false;
    String? validation;

    void display({TextInputSubmission? submission}) {
      surface.present(
        TextInputProjection(
          label: DisplayText.from(config.label),
          editable: TextInputEditableRegion(
            beforeCaret: DisplayText.from(chars.take(caret).join()),
            afterCaret: DisplayText.from(chars.skip(caret).join()),
          ),
          caret: caret,
          length: chars.length,
          validation: validation == null ? null : DisplayText.from(validation!),
          help: helpVisible || helpTranscriptPending
              ? [
                  for (final line in config.linearHelp.split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          containsPaste: provenance.contains(true),
          submission: submission,
        ),
      );
      if (!helpVisible) helpTranscriptPending = false;
    }

    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(caret, added);
      provenance.insertAll(caret, List<bool>.filled(added.length, paste));
      caret += added.length;
      final caretOffset = chars.take(caret).join().length;
      final flags = <bool>[];
      for (var index = 0; index < chars.length; index++) {
        flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      caret = 0;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) caret = index + 1;
        offset = end;
      }
      validation = null;
    }

    display();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        display();
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          insert(event.text, event.paste);
          display();
        }
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        display();
        continue;
      }
      if (event is! PromptKeyEvent) continue;

      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          display();
          continue;
        }
        return Cancelled();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          validation = null;
          display();
        }
        continue;
      }
      if (helpVisible) continue;

      if (key == PromptSurfaceKey.enter) {
        validation = null;
        var text = chars.join();
        var literal = provenance.contains(true);
        if (!provenance.contains(true)) {
          if (text == '/cancel') return Cancelled();
          if (text == '/help') {
            validation = null;
            helpTranscriptPending = true;
            display();
            // Keybind entry clears the exact help command from the draft
            // once help prints, so the next round starts empty.
            chars = [];
            provenance = [];
            caret = 0;
            display();
            continue;
          }
          if (text.startsWith(r'\')) {
            final unquoted = text.substring(1);
            if (unquoted == '/help' ||
                unquoted == '/cancel' ||
                unquoted.startsWith(r'\')) {
              text = unquoted;
              literal = true;
            }
          }
        }
        final submission = TextInputSubmission(
          value: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
        );
        final error = config.grammar.draftError(text);
        final message = text.isEmpty
            ? 'Required: enter a non-empty value and submit again.'
            : error == null
            ? null
            : 'Invalid gesture declaration.';
        if (message != null) {
          validation = message;
          helpVisible = false;
          display(submission: submission);
          continue;
        }
        display(submission: submission);
        return Accepted(config.assemble(config.grammar.tokenize(text)));
      }

      if (key == PromptSurfaceKey.arrowLeft) {
        if (caret > 0) caret--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (caret < chars.length) caret++;
      } else if (key == PromptSurfaceKey.home) {
        caret = 0;
      } else if (key == PromptSurfaceKey.end) {
        caret = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (caret > 0) {
          caret--;
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (caret < chars.length) {
          chars.removeAt(caret);
          provenance.removeAt(caret);
        }
      } else {
        display();
        continue;
      }
      validation = null;
      display();
    }
  }
}
