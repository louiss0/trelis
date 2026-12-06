/// Environment-agnostic TreeSelect, SortableSelect, SearchSelect and
/// Autocomplete behavior.
///
/// These implementations consume decoded prompt input events and submit
/// immutable typed projections. They own disclosure, navigation, ordering,
/// asynchronous query/result state, candidate acceptance, source-stable
/// references, command-aware entry, validation and outcomes; they do not
/// know terminal bytes, geometry, glyphs, colour, measurement, acquisition
/// or output ownership. Asynchronous search and suggestion state is component
/// workflow semantics: the caller-supplied query functions are invoked here,
/// while every presentation consequence crosses the prompt surface as an
/// immutable projection.
library;

import 'dart:async';

import 'package:characters/characters.dart';

import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Grapheme-correct command/entry state shared by the tree, ordering and
/// query behaviors. Editing is defined over grapheme clusters; paste
/// provenance and synthetic command protection survive resegmentation.
final class _LineEntry {
  var chars = <String>[];
  var pos = 0;
  var provenance = <bool>[];
  var synthetic = -1;

  void reset([String initial = '']) {
    chars = List<String>.of(initial.characters);
    pos = chars.length;
    provenance = List<bool>.filled(chars.length, false, growable: true);
    synthetic = -1;
  }

  String get text => chars.join();
  bool get containsPaste => provenance.contains(true);

  TextInputEditableRegion get region => TextInputEditableRegion(
    beforeCaret: DisplayText.from(chars.take(pos).join()),
    afterCaret: DisplayText.from(chars.skip(pos).join()),
  );

  /// Inserts [data], applying the legacy paste and length rules. Returns the
  /// rejection notice when the insertion was refused.
  String? insert(
    String data,
    bool isPaste, {
    int? maxLength,
    Set<String> extraCommands = const {},
    bool allowCommandPrefixes = false,
  }) {
    if (isPaste && data.runes.any((rune) => rune < 32 || rune == 127)) {
      return 'Paste rejected: single-line printable text only.';
    }
    final candidate = chars.take(pos).join() + data + chars.skip(pos).join();
    final count = candidate.characters.length - (synthetic >= 0 ? 1 : 0);
    final commandPrefix =
        !isPaste &&
        (extraCommands.isNotEmpty || allowCommandPrefixes) &&
        {'/help', '/cancel', ...extraCommands}.any(
          (command) =>
              command.startsWith(candidate) ||
              ('\\$command').startsWith(candidate),
        );
    if (maxLength != null && count > maxLength && !commandPrefix) {
      return 'Insertion rejected: character limit is $maxLength graphemes.';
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
    chars = List<String>.of(chars.join().characters);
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
    return null;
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

  /// Starts a round with [initial], adding synthetic command protection
  /// exactly as the legacy linear editor did for a command-spelled initial
  /// value that carries no submission provenance.
  void protect(Set<String> extraCommands) {
    if (text == '/cancel' ||
        text == '/help' ||
        extraCommands.contains(text) ||
        text.startsWith(r'\')) {
      chars.insert(0, r'\');
      provenance.insert(0, false);
      pos++;
      synthetic = 0;
    }
  }

  /// Resolves command quoting and returns the answer text plus provenance.
  ({String text, bool literal, bool containsPaste}) submitted(
    Set<String> extraCommands,
  ) {
    var value = text;
    final literal =
        synthetic >= 0 ||
        provenance.contains(true) ||
        value.startsWith(r'\\') ||
        (value.startsWith(r'\') &&
            {
              '/cancel',
              '/help',
              ...extraCommands,
            }.contains(value.substring(1)));
    if (synthetic >= 0) {
      final answer = chars.toList();
      answer[synthetic] = answer[synthetic].substring(1);
      value = answer.join();
    } else if (!provenance.contains(true) &&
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
    );
  }
}

/// Handles one editing key for a line entry. Returns whether the key was an
/// editing key.
bool _editKey(_LineEntry entry, PromptKeyEvent event) {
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
      return false;
  }
  return true;
}

void _checkTreeSearchText(String label) {
  if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
    throw ArgumentError.value(label, 'label');
  }
}

/// One immutable node declaration visible to tree behavior.
final class ProjectionTreeNode<T> {
  ProjectionTreeNode(
    this.value,
    this.label, {
    List<ProjectionTreeNode<T>> children = const [],
    this.selectable,
    this.disabledReason,
    this.childrenUnavailableReason,
  }) : children = List.unmodifiable(children) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError(
        'Choice labels and reasons must be nonempty safe text.',
      );
    }
    for (final reason in [disabledReason, childrenUnavailableReason]) {
      if (reason != null &&
          (reason.trim().isEmpty ||
              reason.runes.any((c) => c < 32 || c == 127))) {
        throw ArgumentError(
          'Choice labels and reasons must be nonempty safe text.',
        );
      }
    }
    if (childrenUnavailableReason != null && children.isNotEmpty) {
      throw ArgumentError('Unavailable children cannot be supplied.');
    }
  }

  final T value;
  final String label;
  final List<ProjectionTreeNode<T>> children;
  final bool? selectable;
  final String? disabledReason;
  final String? childrenUnavailableReason;

  bool get canSelect =>
      selectable ?? (children.isEmpty && childrenUnavailableReason == null);
}

/// Immutable TreeSelect configuration; each invocation creates its own
/// runtime state.
final class ProjectionTreeSelect<T> {
  ProjectionTreeSelect(
    this.label,
    List<ProjectionTreeNode<T>> nodes, {
    this.isCurrent,
    this.defaultValue,
    List<String> supplementaryHelp = const [],
  }) : nodes = List.unmodifiable(nodes),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _checkTreeSearchText(label);
    final identities = <T>{};
    void validate(List<ProjectionTreeNode<T>> level) {
      for (final node in level) {
        if (!identities.add(node.value)) {
          throw ArgumentError('Node identities must be unique.');
        }
        validate(node.children);
      }
    }

    validate(this.nodes);
    if (defaultValue != null && !identities.contains(defaultValue)) {
      throw ArgumentError('Default identity is not a node.');
    }
  }

  final String label;
  final List<ProjectionTreeNode<T>> nodes;
  final T? defaultValue;
  final bool Function(T value)? isCurrent;
  final List<String> supplementaryHelp;

  Future<PromptResult<T>> prompt(PromptSurface surface) async {
    const extraCommands = {'/open', '/up', '/choose'};
    final linear = surface.interaction != PromptSurfaceInteraction.rich;

    // Preorder flattening assigns each node its source-stable reference once;
    // expansion never renumbers a node.
    final all = <(ProjectionTreeNode<T>, List<ProjectionTreeNode<T>>)>[];
    void collect(
      List<ProjectionTreeNode<T>> level,
      List<ProjectionTreeNode<T>> path,
    ) {
      for (final node in level) {
        final current = [...path, node];
        all.add((node, current));
        collect(node.children, current);
      }
    }

    collect(nodes, []);
    bool currentPath(List<ProjectionTreeNode<T>> path) =>
        isCurrent == null || path.every((node) => isCurrent!(node.value));
    String pathText(List<ProjectionTreeNode<T>> path) =>
        path.map((node) => node.label).join(' / ');

    final expanded = <T>{};
    final enabledRoot = nodes.indexWhere((node) => node.disabledReason == null);
    var focus = nodes.isEmpty ? null : nodes[enabledRoot < 0 ? 0 : enabledRoot];
    if (defaultValue != null) {
      final row = all.firstWhere((row) => row.$1.value == defaultValue);
      focus = row.$1;
      expanded.addAll(row.$2.take(row.$2.length - 1).map((node) => node.value));
    }
    var current = <ProjectionTreeNode<T>>[];
    var stage = TreeProjectionStage.navigating;
    String? pendingCommand;
    var helpVisible = false;
    final entry = _LineEntry();

    List<(ProjectionTreeNode<T>, List<ProjectionTreeNode<T>>)> visible() => all
        .where(
          (row) => row.$2
              .take(row.$2.length - 1)
              .every((node) => expanded.contains(node.value)),
        )
        .toList();

    List<(ProjectionTreeNode<T>, List<ProjectionTreeNode<T>>)> linearRows() =>
        all
            .where(
              (row) =>
                  (current.isNotEmpty && identical(row.$1, current.last)) ||
                  (row.$2.length == current.length + 1 &&
                      (current.isEmpty ||
                          identical(row.$2[current.length - 1], current.last))),
            )
            .toList();

    int referenceOf((ProjectionTreeNode<T>, List<ProjectionTreeNode<T>>) row) =>
        all.indexOf(row) + 1;

    TreeProjectionRow projectRow(
      (ProjectionTreeNode<T>, List<ProjectionTreeNode<T>>) row,
    ) {
      final node = row.$1;
      return TreeProjectionRow(
        reference: referenceOf(row),
        pathLabels: [for (final part in row.$2) DisplayText.from(part.label)],
        disclosure: node.childrenUnavailableReason != null
            ? TreeRowDisclosure.childrenUnavailable
            : node.children.isEmpty
            ? TreeRowDisclosure.leaf
            : expanded.contains(node.value)
            ? TreeRowDisclosure.expanded
            : TreeRowDisclosure.collapsed,
        childrenUnavailableReason: node.childrenUnavailableReason == null
            ? null
            : DisplayText.from(node.childrenUnavailableReason!),
        selectable: node.canSelect,
        disabledReason: node.disabledReason == null
            ? null
            : DisplayText.from(node.disabledReason!),
        current: currentPath(row.$2),
        isDefault: defaultValue != null && node.value == defaultValue,
        focused: !linear && identical(node, focus),
      );
    }

    String helpText({
      required bool linearHelp,
      required TreeProjectionStage forStage,
      int? focusReference,
    }) {
      final titles = switch (forStage) {
        TreeProjectionStage.navigating =>
          linearHelp ? 'Choosing a node' : 'Navigating the tree',
        TreeProjectionStage.referenceEntry => 'Entering a node reference',
      };
      final defaultText = defaultValue == null
          ? 'No node is marked as the default.'
          : () {
              final row = all.firstWhere((row) => row.$1.value == defaultValue);
              return 'Default: ${pathText(row.$2)} (reference ${all.indexOf(row) + 1}).';
            }();
      final blocked = <String>[];
      for (final row in all) {
        final node = row.$1;
        final rowLabel = '${all.indexOf(row) + 1}. ${pathText(row.$2)}';
        if (node.disabledReason != null) {
          blocked.add(
            '$rowLabel is unavailable (${node.disabledReason}) and cannot be accepted.',
          );
        } else if (node.childrenUnavailableReason != null) {
          blocked.add(
            '$rowLabel has unavailable children (${node.childrenUnavailableReason}) and cannot be opened.',
          );
        } else if (!node.canSelect) {
          blocked.add('$rowLabel is not selectable and cannot be accepted.');
        }
        if (!currentPath(row.$2)) {
          blocked.add('$rowLabel is no longer available.');
        }
      }
      final restrictions = <String>[
        'Expandability and selectability are independent.',
        if (blocked.isEmpty)
          'Every node is currently selectable and available.'
        else
          ...blocked,
      ];
      return HelpMenu(
        title: 'TreeSelect — $titles',
        restrictions: restrictions,
        shortcuts: !linearHelp && forStage == TreeProjectionStage.navigating
            ? const [
                HelpEntry('Up/Down', 'Move focus between visible nodes'),
                HelpEntry('Right', 'Expand branch or enter first child'),
                HelpEntry('Left', 'Collapse branch or move to parent'),
                HelpEntry('Enter', 'Accept focused selectable available node'),
                HelpEntry('F1', 'Open or dismiss help'),
                HelpEntry('Escape', 'Dismiss help or cancel'),
                HelpEntry('Ctrl+C', 'Interrupt'),
              ]
            : const [],
        commands: linearHelp || forStage == TreeProjectionStage.referenceEntry
            ? [
                if (forStage == TreeProjectionStage.navigating) ...const [
                  HelpEntry(
                    '/open',
                    'Enter children of a direct-child reference',
                  ),
                  HelpEntry('/up', 'Return to parent'),
                  HelpEntry(
                    '/choose',
                    'Accept a selectable available reference',
                  ),
                ],
                ...standardLinearCommands,
              ]
            : const [],
        commandNote:
            linearHelp || forStage == TreeProjectionStage.referenceEntry
            ? shortCommandQuotingNote
            : null,
        format: forStage == TreeProjectionStage.referenceEntry
            ? const [
                'Enter the stable preorder node number displayed for the node.',
                '/open accepts only a direct child of the current path; /choose accepts a selectable available node.',
              ]
            : const [],
        notes: [
          if (focusReference != null)
            'Focus: ${projectRow(all[focusReference - 1]).reference}. '
                '${pathText(all[focusReference - 1].$2)}.',
          if (linearHelp)
            'Current path: ${current.isEmpty ? 'root' : pathText(current)}.',
          defaultText,
        ],
      ).render();
    }

    var occurrences = <ProjectionLineOccurrence>[];
    String? transcriptHelp;
    TreeSubmission<T>? submission;

    void emit({bool redrawFrame = false, bool entryVisible = true}) {
      final rows = linear ? linearRows() : visible();
      final focusRow = focus == null
          ? 0
          : all.indexWhere((row) => identical(row.$1, focus)) + 1;
      final defaultRow = defaultValue == null
          ? null
          : all.firstWhere((row) => row.$1.value == defaultValue);
      surface.present(
        TreeProjection<T>(
          label: DisplayText.from(label),
          rows: [for (final row in rows) projectRow(row)],
          nodeCount: all.length,
          focusReference: focusRow,
          currentPathLabels: [
            for (final node in current) DisplayText.from(node.label),
          ],
          stage: stage,
          defaultReference: defaultRow == null ? 0 : referenceOf(defaultRow),
          defaultPathLabels: defaultRow == null
              ? const []
              : [
                  for (final node in defaultRow.$2)
                    DisplayText.from(node.label),
                ],
          defaultSelectable: defaultRow?.$1.canSelect ?? true,
          defaultAvailable: defaultRow?.$1.disabledReason == null,
          defaultCurrent: defaultRow == null || currentPath(defaultRow.$2),
          entry: linear ? entry.region : null,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          entryVisible: entryVisible,
          redrawFrame: redrawFrame,
          occurrences: occurrences,
          help: helpVisible
              ? [
                  for (final line in helpText(
                    linearHelp: linear,
                    forStage: linear ? stage : TreeProjectionStage.navigating,
                    focusReference: focusRow == 0 ? null : focusRow,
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
      occurrences = [];
      transcriptHelp = null;
      submission = null;
    }

    void line(
      String text, {
      ProjectionLineTone tone = ProjectionLineTone.body,
      ProjectionLineEvent event = ProjectionLineEvent.body,
    }) {
      occurrences.add(ProjectionLineOccurrence(text, tone: tone, event: event));
    }

    void warning(String text) => line(
      text,
      tone: ProjectionLineTone.warning,
      event: ProjectionLineEvent.warning,
    );

    // The opening frame is behavior state: the first projection carries it in
    // both interactions, and linear interaction opens its first editing round
    // in the same projection.
    emit(redrawFrame: true);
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
        if (event is! PromptKeyEvent) continue;
        final rows = visible();
        final index = rows.indexWhere((row) => identical(row.$1, focus));
        switch (event.key) {
          case PromptSurfaceKey.arrowUp:
            if (index > 0) focus = rows[index - 1].$1;
          case PromptSurfaceKey.arrowDown:
            if (index >= 0 && index + 1 < rows.length) {
              focus = rows[index + 1].$1;
            }
          case PromptSurfaceKey.arrowRight:
            if (index >= 0 && !currentPath(rows[index].$2)) {
              warning('Node is no longer available.');
              emit();
              continue;
            }
            if (focus?.childrenUnavailableReason != null) {
              warning(
                'Children unavailable: ${focus!.childrenUnavailableReason}.',
              );
            }
            if (focus != null && focus.children.isNotEmpty) {
              if (!expanded.add(focus.value)) focus = focus.children.first;
            }
          case PromptSurfaceKey.arrowLeft:
            if (focus != null) {
              if (!expanded.remove(focus.value) &&
                  index >= 0 &&
                  rows[index].$2.length > 1) {
                focus = rows[index].$2[rows[index].$2.length - 2];
              }
            }
          case PromptSurfaceKey.enter:
            if (focus == null) {
              warning('No node available.');
              emit();
              continue;
            }
            if (index < 0 || !currentPath(rows[index].$2)) {
              warning('Node is no longer available.');
              submission = TreeSubmission<T>(
                reference: referenceOf(
                  all.firstWhere((row) => identical(row.$1, focus)),
                ),
                value: focus.value,
                accepted: false,
              );
              emit();
              continue;
            }
            if (!focus.canSelect) {
              warning('Node is not selectable.');
              submission = TreeSubmission<T>(
                reference: referenceOf(
                  all.firstWhere((row) => identical(row.$1, focus)),
                ),
                value: focus.value,
                accepted: false,
              );
              emit();
              continue;
            }
            if (focus.disabledReason != null) {
              warning('Unavailable: ${focus.disabledReason}.');
              submission = TreeSubmission<T>(
                reference: referenceOf(
                  all.firstWhere((row) => identical(row.$1, focus)),
                ),
                value: focus.value,
                accepted: false,
              );
              emit();
              continue;
            }
            final row = all.firstWhere((row) => identical(row.$1, focus));
            line(
              'Accepted: ${pathText(row.$2)}.',
              tone: ProjectionLineTone.success,
              event: ProjectionLineEvent.result,
            );
            submission = TreeSubmission<T>(
              reference: referenceOf(row),
              value: focus.value,
              accepted: true,
            );
            emit(entryVisible: false);
            return Accepted<T>(focus.value);
          default:
            break;
        }
        emit(redrawFrame: true);
        continue;
      }

      // Linear and screen-reader interaction: command-aware entry editing.
      if (event is PromptRejectedInputEvent) {
        occurrences.add(
          ProjectionLineOccurrence(
            event.reason,
            tone: ProjectionLineTone.muted,
            event: ProjectionLineEvent.warning,
            closes: true,
            compact: true,
          ),
        );
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        final notice = entry.insert(event.text, event.paste);
        if (notice != null) {
          occurrences.add(
            ProjectionLineOccurrence(
              notice,
              tone: ProjectionLineTone.muted,
              event: ProjectionLineEvent.warning,
              closes: true,
              compact: true,
            ),
          );
        }
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final submitted = entry.submitted(extraCommands);
        final text = submitted.text;
        if (!entry.containsPaste && entry.synthetic < 0) {
          if (entry.text == '/help') {
            transcriptHelp = helpText(linearHelp: true, forStage: stage);
            entry.reset();
            emit();
            continue;
          }
          if (entry.text == '/cancel') return Cancelled<T>();
        }
        if (stage == TreeProjectionStage.navigating) {
          if (!entry.containsPaste &&
              entry.synthetic < 0 &&
              extraCommands.contains(entry.text)) {
            final command = entry.text;
            entry.reset();
            if (command == '/up') {
              if (current.isNotEmpty) {
                current = current.sublist(0, current.length - 1);
              } else {
                warning('Already at root.');
              }
              emit(redrawFrame: true);
              continue;
            }
            // /open and /choose both enter the reference stage.
            stage = TreeProjectionStage.referenceEntry;
            occurrences.add(
              ProjectionLineOccurrence(
                'Enter node reference:',
                tone: ProjectionLineTone.body,
              ),
            );
            // The command itself is retained nowhere; the reference round
            // opens with an empty entry.
            pendingCommand = command;
            emit();
            continue;
          }
          warning('Use /open, /up or /choose.');
          entry.reset();
          emit();
          continue;
        }

        // Reference-entry stage.
        if (!entry.containsPaste &&
            entry.synthetic < 0 &&
            extraCommands.contains(entry.text)) {
          warning('Enter a node reference.');
          entry.reset();
          stage = TreeProjectionStage.navigating;
          pendingCommand = null;
          emit();
          continue;
        }
        final command = pendingCommand;
        pendingCommand = null;
        stage = TreeProjectionStage.navigating;
        final reference = int.tryParse(text);
        entry.reset();
        if (reference == null || reference < 1 || reference > all.length) {
          warning('Enter a valid node reference.');
          emit();
          continue;
        }
        final row = all[reference - 1];
        final node = row.$1;
        if (!currentPath(row.$2)) {
          warning('Node is no longer available.');
          submission = TreeSubmission<T>(
            reference: reference,
            value: node.value,
            accepted: false,
          );
          emit();
          continue;
        }
        if (command == '/open') {
          if (row.$2.length != current.length + 1 ||
              (current.isNotEmpty &&
                  !identical(row.$2[current.length - 1], current.last))) {
            warning('Open a node in the current path.');
            emit();
            continue;
          }
          if (node.childrenUnavailableReason != null) {
            warning('Children unavailable: ${node.childrenUnavailableReason}.');
            emit();
            continue;
          }
          if (node.children.isEmpty) {
            warning('Node has no children.');
            emit();
            continue;
          }
          expanded.add(node.value);
          current = row.$2;
          emit(redrawFrame: true);
          continue;
        }
        if (!node.canSelect) {
          warning('Node is not selectable.');
          submission = TreeSubmission<T>(
            reference: reference,
            value: node.value,
            accepted: false,
          );
          emit();
          continue;
        }
        if (node.disabledReason != null) {
          warning('Unavailable: ${node.disabledReason}.');
          submission = TreeSubmission<T>(
            reference: reference,
            value: node.value,
            accepted: false,
          );
          emit();
          continue;
        }
        line(
          'Accepted: ${pathText(row.$2)}.',
          tone: ProjectionLineTone.success,
          event: ProjectionLineEvent.result,
        );
        submission = TreeSubmission<T>(
          reference: reference,
          value: node.value,
          accepted: true,
        );
        emit(entryVisible: false);
        return Accepted<T>(node.value);
      }
      if (event is PromptKeyEvent) {
        _editKey(entry, event);
      } else if (event is PromptGestureEvent &&
          event.modifiers.contains(PromptKeyModifier.control)) {
        if (event.key == 'A') entry.pos = 0;
        if (event.key == 'E') entry.pos = entry.chars.length;
      }
      emit();
    }
  }
}

/// Immutable SortableSelect configuration; each invocation creates its own
/// runtime state.
final class ProjectionSortableSelect<T> {
  ProjectionSortableSelect(
    this.label,
    Iterable<({T value, String label, String? disabledReason})> choices, {
    List<String> supplementaryHelp = const [],
  }) : choices = List.unmodifiable([
         for (final choice in choices)
           (
             value: choice.value,
             label: choice.label,
             disabledReason: choice.disabledReason,
           ),
       ]),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _checkTreeSearchText(label);
    if (this.choices.map((choice) => choice.value).toSet().length !=
        this.choices.length) {
      throw ArgumentError('Choice identities must be unique.');
    }
    for (final choice in this.choices) {
      if (choice.label.trim().isEmpty ||
          choice.label.runes.any((c) => c < 32 || c == 127) ||
          (choice.disabledReason != null &&
              (choice.disabledReason!.trim().isEmpty ||
                  choice.disabledReason!.runes.any(
                    (c) => c < 32 || c == 127,
                  )))) {
        throw ArgumentError(
          'Choice labels and reasons must be nonempty safe text.',
        );
      }
    }
  }

  final String label;
  final List<({T value, String label, String? disabledReason})> choices;
  final List<String> supplementaryHelp;

  Future<PromptResult<List<T>>> prompt(PromptSurface surface) async {
    const extraCommands = {'/move', '/done'};
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final order = List.generate(choices.length, (index) => index);
    var focus = 0;
    var moving = false;
    List<int>? moveStart;
    var stage = OrderProjectionStage.ordering;
    int? reference;
    var helpVisible = false;
    final entry = _LineEntry();
    // The linear rounds retain a rejected submission as the next round's
    // initial text; the first round opens empty.
    var initialEntry = '';

    List<T> answer() => [for (final index in order) choices[index].value];

    var occurrences = <ProjectionLineOccurrence>[];
    String? transcriptHelp;
    OrderSubmission<T>? submission;

    bool move(int from, int to) {
      if (choices[order[from]].disabledReason != null) {
        occurrences.add(
          ProjectionLineOccurrence(
            'Locked: ${choices[order[from]].disabledReason}.',
            tone: ProjectionLineTone.warning,
            event: ProjectionLineEvent.warning,
          ),
        );
        return false;
      }
      final low = from < to ? from : to;
      final high = from > to ? from : to;
      if (order
          .sublist(low, high + 1)
          .any((index) => choices[index].disabledReason != null)) {
        occurrences.add(
          const ProjectionLineOccurrence(
            'Cannot cross a locked anchor.',
            tone: ProjectionLineTone.warning,
            event: ProjectionLineEvent.warning,
          ),
        );
        return false;
      }
      final item = order.removeAt(from);
      order.insert(to, item);
      occurrences.add(
        ProjectionLineOccurrence(
          '${choices[item].label} moved to position ${to + 1} of ${order.length}.',
          tone: ProjectionLineTone.success,
          event: ProjectionLineEvent.result,
        ),
      );
      return true;
    }

    String helpText({required bool linearHelp}) {
      final focusedLabel = order.isEmpty ? '' : choices[order[focus]].label;
      final titles = switch (stage) {
        OrderProjectionStage.ordering =>
          moving ? 'Moving $focusedLabel' : 'Ordering the list',
        OrderProjectionStage.referenceEntry => 'Entering a reference',
        OrderProjectionStage.destinationEntry =>
          'Entering a destination position',
      };
      final locked = [
        for (var index = 0; index < choices.length; index++)
          if (choices[index].disabledReason != null)
            '${index + 1}. ${choices[index].label} is a locked anchor (${choices[index].disabledReason}) and keeps its position.',
      ];
      final restrictions = <String>[
        if (stage == OrderProjectionStage.destinationEntry) 'A move may not cross a locked anchor; a refused move keeps the current order.',
        if (locked.isEmpty) 'No identity is locked.' else ...locked,
      ];
      return HelpMenu(
        title: 'SortableSelect — $titles',
        restrictions: restrictions,
        shortcuts: !linearHelp && stage == OrderProjectionStage.ordering
            ? (moving
                  ? const [
                      HelpEntry(
                        'Up/Down',
                        'Move picked-up identity one position',
                      ),
                      HelpEntry(
                        'Space/Enter',
                        'Drop identity at current position',
                      ),
                      HelpEntry('Escape', 'Revert move to starting position'),
                      HelpEntry('F1', 'Open or dismiss help'),
                      HelpEntry('Ctrl+C', 'Interrupt'),
                    ]
                  : const [
                      HelpEntry('Up/Down', 'Move focus'),
                      HelpEntry('Space', 'Pick up or drop focused identity'),
                      HelpEntry(
                        'Enter',
                        'Submit shown order (or drop when moving)',
                      ),
                      HelpEntry(
                        'Escape',
                        'Revert move, dismiss help, or cancel',
                      ),
                      HelpEntry('F1', 'Open or dismiss help'),
                      HelpEntry('Ctrl+C', 'Interrupt'),
                    ])
            : const [],
        commands: linearHelp || stage != OrderProjectionStage.ordering
            ? [
                if (stage == OrderProjectionStage.ordering) ...const [
                  HelpEntry(
                    '/move',
                    'Move a choice by stable reference and destination',
                  ),
                  HelpEntry('/done', 'Submit shown order'),
                ],
                ...standardLinearCommands,
              ]
            : const [],
        commandNote: linearHelp || stage != OrderProjectionStage.ordering
            ? shortCommandQuotingNote
            : null,
        format: switch (stage) {
          OrderProjectionStage.referenceEntry => const [
            'Enter the stable number of the identity to move (references never change when positions do).',
          ],
          OrderProjectionStage.destinationEntry => [
            'Enter a destination position from 1 to ${order.length}.',
          ],
          OrderProjectionStage.ordering => const [],
        },
        notes: ['Ordering ${order.length} identities.'],
      ).render();
    }

    void warning(String text) {
      occurrences.add(
        ProjectionLineOccurrence(
          text,
          tone: ProjectionLineTone.warning,
          event: ProjectionLineEvent.warning,
        ),
      );
    }

    void emit({bool redrawFrame = false, bool entryVisible = true}) {
      surface.present(
        OrderProjection<T>(
          label: DisplayText.from(label),
          rows: [
            for (var position = 0; position < order.length; position++)
              OrderProjectionRow(
                reference: order[position] + 1,
                label: DisplayText.from(choices[order[position]].label),
                position: position + 1,
                lockedReason: choices[order[position]].disabledReason == null
                    ? null
                    : DisplayText.from(
                        choices[order[position]].disabledReason!,
                      ),
                moving: moving && position == focus,
                focused: !linear && position == focus,
              ),
          ],
          positionCount: order.length,
          focusPosition: order.isEmpty ? 0 : focus + 1,
          moving: moving,
          stage: stage,
          entry: linear ? entry.region : null,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          entryVisible: entryVisible,
          redrawFrame: redrawFrame,
          occurrences: occurrences,
          help: helpVisible
              ? [
                  for (final line in helpText(linearHelp: linear).split('\n'))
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
      occurrences = [];
      transcriptHelp = null;
      submission = null;
    }

    entry.reset(initialEntry);
    if (linear) entry.protect(extraCommands);
    emit(redrawFrame: true);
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
          emit(redrawFrame: !linear);
          continue;
        }
        if (!linear && moving) {
          final item = order[focus];
          order.setAll(0, moveStart!);
          focus = order.indexOf(item);
          moving = false;
          occurrences.add(
            const ProjectionLineOccurrence(
              'Move reverted.',
              tone: ProjectionLineTone.muted,
            ),
          );
          emit(redrawFrame: true);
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

      if (!linear) {
        if (event is PromptKeyEvent) {
          switch (event.key) {
            case PromptSurfaceKey.arrowUp:
            case PromptSurfaceKey.arrowDown:
              final next =
                  focus + (event.key == PromptSurfaceKey.arrowUp ? -1 : 1);
              if (next >= 0 && next < order.length) {
                if (!moving || move(focus, next)) focus = next;
                emit(redrawFrame: true);
              }
            case PromptSurfaceKey.enter:
              if (moving) {
                moving = false;
                occurrences.add(
                  const ProjectionLineOccurrence(
                    'Dropped.',
                    tone: ProjectionLineTone.muted,
                  ),
                );
                emit(redrawFrame: true);
              } else {
                occurrences.add(
                  const ProjectionLineOccurrence(
                    'Accepted order.',
                    tone: ProjectionLineTone.success,
                    event: ProjectionLineEvent.result,
                  ),
                );
                submission = OrderSubmission<T>(
                  values: answer(),
                  accepted: true,
                );
                emit(entryVisible: false);
                return Accepted<List<T>>(answer());
              }
            default:
              break;
          }
          continue;
        }
        if (event is PromptTextEvent &&
            !event.paste &&
            event.text == ' ' &&
            order.isNotEmpty) {
          if (moving) {
            moving = false;
            occurrences.add(
              const ProjectionLineOccurrence(
                'Dropped.',
                tone: ProjectionLineTone.muted,
              ),
            );
          } else if (choices[order[focus]].disabledReason != null) {
            warning('Locked: ${choices[order[focus]].disabledReason}.');
          } else {
            moving = true;
            moveStart = List.of(order);
            occurrences.add(
              ProjectionLineOccurrence(
                'Picked up ${choices[order[focus]].label}.',
                tone: ProjectionLineTone.muted,
              ),
            );
          }
          emit(redrawFrame: true);
        }
        continue;
      }

      // Linear and screen-reader interaction: command-aware entry editing.
      if (event is PromptRejectedInputEvent) {
        occurrences.add(
          ProjectionLineOccurrence(
            event.reason,
            tone: ProjectionLineTone.muted,
            event: ProjectionLineEvent.warning,
            closes: true,
            compact: true,
          ),
        );
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        final notice = entry.insert(event.text, event.paste);
        if (notice != null) {
          occurrences.add(
            ProjectionLineOccurrence(
              notice,
              tone: ProjectionLineTone.muted,
              event: ProjectionLineEvent.warning,
              closes: true,
              compact: true,
            ),
          );
        }
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final submitted = entry.submitted(extraCommands);
        final text = submitted.text;
        if (!entry.containsPaste && entry.synthetic < 0) {
          if (entry.text == '/help') {
            transcriptHelp = helpText(linearHelp: true);
            entry.reset();
            initialEntry = '';
            emit();
            continue;
          }
          if (entry.text == '/cancel') return Cancelled<List<T>>();
          if (extraCommands.contains(entry.text)) {
            final command = entry.text;
            entry.reset();
            initialEntry = '';
            if (command == '/done') {
              occurrences.add(
                const ProjectionLineOccurrence(
                  'Accepted order.',
                  tone: ProjectionLineTone.success,
                  event: ProjectionLineEvent.result,
                ),
              );
              submission = OrderSubmission<T>(values: answer(), accepted: true);
              emit(entryVisible: false);
              return Accepted<List<T>>(answer());
            }
            // /move enters the reference stage.
            stage = OrderProjectionStage.referenceEntry;
            occurrences.add(
              const ProjectionLineOccurrence('Enter stable choice reference:'),
            );
            emit();
            continue;
          }
        }
        // A free-text submission resolves against the current stage.
        initialEntry = text;
        final number = int.tryParse(text);
        if (stage == OrderProjectionStage.referenceEntry) {
          if (number == null || number < 1 || number > choices.length) {
            warning('Enter a valid choice reference.');
            entry.reset(text);
            entry.protect(extraCommands);
            emit();
            continue;
          }
          reference = number - 1;
          if (choices[reference].disabledReason != null) {
            warning('Locked: ${choices[reference].disabledReason}.');
            entry.reset(text);
            entry.protect(extraCommands);
            emit();
            continue;
          }
          stage = OrderProjectionStage.destinationEntry;
          entry.reset();
          initialEntry = '';
          occurrences.add(
            ProjectionLineOccurrence(
              'Enter destination position (1 to ${order.length}):',
            ),
          );
          emit();
          continue;
        }
        if (stage == OrderProjectionStage.destinationEntry) {
          if (number == null || number < 1 || number > order.length) {
            warning('Enter a valid destination position.');
            entry.reset(text);
            entry.protect(extraCommands);
            emit();
            continue;
          }
          move(order.indexOf(reference!), number - 1);
          stage = OrderProjectionStage.ordering;
          entry.reset();
          initialEntry = '';
          emit(redrawFrame: true);
          continue;
        }
        warning('Use /move or /done.');
        entry.reset(text);
        entry.protect(extraCommands);
        emit();
        continue;
      }
      if (event is PromptKeyEvent) {
        _editKey(entry, event);
      } else if (event is PromptGestureEvent &&
          event.modifiers.contains(PromptKeyModifier.control)) {
        if (event.key == 'A') entry.pos = 0;
        if (event.key == 'E') entry.pos = entry.chars.length;
      }
      emit();
    }
  }
}

/// One immutable choice declaration visible to search behavior.
final class ProjectionSearchChoice<T> {
  const ProjectionSearchChoice({
    required this.value,
    required this.label,
    this.disabledReason,
  });

  final T value;
  final String label;
  final String? disabledReason;
}

/// Shared emission state for query-family behaviors.
final class _QueryEmit<T> {
  var occurrences = <ProjectionLineOccurrence>[];
  String? transcriptHelp;
  QuerySubmission<T>? submission;
  QueryCandidateAcceptance? candidateAcceptance;
  int? rejectionReference;
  String? rejectionText;
  var rejectionRecorded = false;
  var resultsRecordable = false;
  var resultsFocusedEvent = false;

  void line(
    String text, {
    ProjectionLineTone tone = ProjectionLineTone.body,
    ProjectionLineEvent event = ProjectionLineEvent.body,
  }) {
    occurrences.add(ProjectionLineOccurrence(text, tone: tone, event: event));
  }

  void notice(String text) {
    occurrences.add(
      ProjectionLineOccurrence(
        text,
        tone: ProjectionLineTone.muted,
        event: ProjectionLineEvent.warning,
        closes: true,
        compact: true,
      ),
    );
  }

  void reset() {
    occurrences = [];
    transcriptHelp = null;
    submission = null;
    candidateAcceptance = null;
    rejectionReference = null;
    rejectionText = null;
    rejectionRecorded = false;
    resultsRecordable = false;
    resultsFocusedEvent = false;
  }
}

/// Immutable SearchSelect configuration; each invocation creates its own
/// runtime state. References always identify source choices, across queries.
final class ProjectionSearchSelect<T> {
  ProjectionSearchSelect(
    this.label,
    List<ProjectionSearchChoice<T>> choices, {
    this.defaultValue,
    this.search,
    this.matches,
    this.component = 'SearchSelect',
    List<String> supplementaryHelp = const [],
  }) : choices = List.unmodifiable(choices),
       supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _checkTreeSearchText(label);
    if (this.choices.map((choice) => choice.value).toSet().length !=
        this.choices.length) {
      throw ArgumentError('Choice identities must be unique.');
    }
    if (defaultValue != null &&
        !this.choices.any((choice) => choice.value == defaultValue)) {
      throw ArgumentError('Default identity is not a choice.');
    }
  }

  final String label;
  final List<ProjectionSearchChoice<T>> choices;
  final T? defaultValue;

  /// Optional asynchronous search policy. Results must use identities from
  /// [choices]; their labels and availability may change. Pending and
  /// obsolete responses cannot be accepted.
  final FutureOr<List<ProjectionSearchChoice<T>>> Function(String query)?
  search;

  /// Optional local matching policy, used when [search] is absent.
  final bool Function(ProjectionSearchChoice<T> choice, String query)? matches;

  /// The component identity presentation announces.
  final String component;
  final List<String> supplementaryHelp;

  String get _domainHelp => switch (component) {
    'TimezoneSelect' => 'Matching covers IANA identifiers, city names and aliases; the canonical identity is returned and no offset or current time is consulted.',
    _ => '',
  };

  Future<PromptResult<T>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    const size = 10;
    const resultCommands = {'/search', '/next', '/previous', '/list'};
    final additionalHelp = supplementaryHelp.join(' ');

    var query = '';
    var focus = defaultValue == null
        ? -1
        : choices.indexWhere((choice) => choice.value == defaultValue);
    var preferred = focus;
    var page = 0;
    var current = <int, ProjectionSearchChoice<T>>{};
    var loading = false;
    var failed = false;
    var invalidIdentities = false;
    var closed = false;
    var generation = 0;
    String? requestedQuery;
    var invalidFocus = false;
    var hadResultsFocus = false;
    var helpVisible = false;
    var stage = QueryProjectionStage.query;
    final entry = _LineEntry();
    final out = _QueryEmit<T>();
    var commitPending = false;

    List<int> visible() => search == null
        ? [
            for (var index = 0; index < choices.length; index++)
              if (matches?.call(choices[index], query) ??
                  choices[index].label.toLowerCase().contains(
                    query.toLowerCase(),
                  ))
                index,
          ]
        : [
            for (var index = 0; index < choices.length; index++)
              if (current.containsKey(index)) index,
          ];

    ProjectionSearchChoice<T> item(int index) =>
        search == null ? choices[index] : current[index]!;

    List<int> displayed() =>
        linear ? visible().skip(page * size).take(size).toList() : visible();

    QueryProjectionPhase phase() => loading
        ? QueryProjectionPhase.loading
        : failed
        ? QueryProjectionPhase.failure
        : visible().isEmpty
        ? QueryProjectionPhase.empty
        : QueryProjectionPhase.ready;

    String stageHelp() => switch (phase()) {
      QueryProjectionPhase.loading => 'Searching; no result can be accepted until the current request completes.',
      QueryProjectionPhase.failure =>
        'Search unavailable; editing the query retries it.',
      QueryProjectionPhase.empty => 'No result matches the current query.',
      _ =>
        '${visible().length} current results${linear && visible().isNotEmpty ? ', page ${page + 1} of ${(visible().length + size - 1) ~/ size}' : ''}.',
    };

    String focusHelp() {
      final rows = [for (final index in displayed()) (index, item(index))];
      final focused = rows.where((row) => row.$1 == focus).toList();
      final defaults = rows
          .where((row) => defaultValue != null && row.$2.value == defaultValue)
          .toList();
      final unavailable = rows
          .where((row) => row.$2.disabledReason != null)
          .length;
      return [
        if (focused.isNotEmpty)
          'Focused: ${focused.first.$2.label}${focused.first.$2.disabledReason == null ? '' : ' (unavailable: ${focused.first.$2.disabledReason})'}.',
        if (defaults.isNotEmpty && focused.isEmpty)
          'Default: ${defaults.first.$2.label}${defaults.first.$2.disabledReason == null ? '' : ' (unavailable: ${defaults.first.$2.disabledReason})'}.',
        if (unavailable > 0)
          '$unavailable displayed results are unavailable; accepting one explains its reason.',
      ].join(' ');
    }

    const pendingSearchWarning =
        'A previous search is still pending; no result can be accepted yet.';

    String richHelp() => stage == QueryProjectionStage.query
        ? HelpMenu(
            title: '$component — Query',
            warnings: [if (loading) pendingSearchWarning],
            shortcuts: const [
              HelpEntry('Type', 'Edit search query'),
              HelpEntry('Enter', 'Open results without accepting'),
              HelpEntry('Tab / Up / Down', 'Move into results'),
              HelpEntry('F1', 'Open help'),
              HelpEntry('Escape', 'Dismiss help, then cancel'),
              HelpEntry('Ctrl+C', 'Interrupt'),
            ],
            notes: [_domainHelp, additionalHelp],
          ).render()
        : HelpMenu(
            title: '$component — Results',
            warnings: [if (loading) pendingSearchWarning],
            shortcuts: const [
              HelpEntry('Tab', 'Cycle query, results, and Cancel'),
              HelpEntry('Up/Down', 'Navigate results'),
              HelpEntry('Enter', 'Accept focused enabled result or Cancel'),
              HelpEntry('Type', 'Edit search query'),
              HelpEntry('F1', 'Open help'),
              HelpEntry('Escape', 'Dismiss help, then cancel'),
              HelpEntry('Ctrl+C', 'Interrupt'),
            ],
            notes: [stageHelp(), focusHelp(), _domainHelp, additionalHelp],
          ).render();

    String linearHelp(bool editing) => HelpMenu(
      title: '$component — ${editing ? 'Query' : 'Results'}',
      warnings: [if (editing && loading) pendingSearchWarning],
      commands: editing
          ? standardLinearCommands
          : const [
              HelpEntry('/search', 'Edit search query'),
              HelpEntry('/list', 'Review current results'),
              HelpEntry('/next', 'Show next page'),
              HelpEntry('/previous', 'Show previous page'),
              HelpEntry('/help', 'Show this help'),
              HelpEntry('/cancel', 'Cancel prompt'),
            ],
      commandNote: shortCommandQuotingNote,
      format: editing
          ? const [
              'Type a query and press Enter to open matching results without accepting.',
            ]
          : const [
              'Enter a source-stable reference to accept an enabled current result.',
            ],
      notes: [
        if (!editing) stageHelp(),
        if (!editing) focusHelp(),
        _domainHelp,
        additionalHelp,
      ],
    ).render();

    void emit({
      bool redrawFrame = false,
      bool includeEntry = false,
      bool entryVisible = true,
      bool commitsInput = false,
    }) {
      final rows = <QueryProjectionRow>[];
      final shown = displayed();
      for (var position = 0; position < shown.length; position++) {
        final index = shown[position];
        final choice = item(index);
        rows.add(
          QueryProjectionRow(
            label: DisplayText.from(choice.label),
            position: position + 1,
            reference: index + 1,
            focused: index == focus,
            isDefault: defaultValue != null && choice.value == defaultValue,
            unavailableReason: choice.disabledReason == null
                ? null
                : DisplayText.from(choice.disabledReason!),
          ),
        );
      }
      final commitNow = commitsInput || commitPending;
      commitPending = false;
      surface.present(
        QueryProjection<T>(
          label: DisplayText.from(label),
          component: component,
          query: DisplayText.from(query),
          stage: stage,
          phase: phase(),
          rows: rows,
          totalResults: visible().length,
          focusReference: focus < 0 ? 0 : focus + 1,
          page: page,
          pageCount: linear ? (visible().length + size - 1) ~/ size : null,
          invalidIdentities: invalidIdentities,
          invalidFocus: invalidFocus,
          resultsFocused: out.resultsFocusedEvent,
          entry: includeEntry ? entry.region : null,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          entryVisible: entryVisible,
          redrawFrame: redrawFrame,
          occurrences: out.occurrences,
          help: helpVisible
              ? [
                  for (final lineText
                      in (linear
                              ? linearHelp(stage == QueryProjectionStage.query)
                              : richHelp())
                          .split('\n'))
                    DisplayText.from(lineText),
                ]
              : null,
          helpActive: helpVisible,
          transcriptHelp: out.transcriptHelp == null
              ? null
              : [
                  for (final line in out.transcriptHelp!.split('\n'))
                    DisplayText.from(line),
                ],
          submission: out.submission,
          candidateAcceptance: out.candidateAcceptance,
          rejectionReference: out.rejectionReference,
          rejectionText: out.rejectionText,
          rejectionRecorded: out.rejectionRecorded,
          resultsRecordable: out.resultsRecordable,
          commitsInput: commitNow,
        ),
      );
      out.reset();
    }

    void recordResults() {
      out.resultsRecordable = true;
    }

    void show() {
      emit(redrawFrame: true);
    }

    // Asynchronous request machinery: query issue, response application and
    // failure are component workflow semantics. The caller's search function
    // is invoked here; only projections cross the prompt surface.
    void request(String text) {
      if (matches != null && hadResultsFocus && focus >= 0) {
        if (!visible().contains(focus) ||
            choices[focus].disabledReason != null) {
          if (!invalidFocus) {
            out.line(
              'Previously focused choice is removed or unavailable; navigate to choose another.',
            );
            emit();
          }
          invalidFocus = true;
        } else {
          invalidFocus = false;
        }
      }
      if (search == null || requestedQuery == text) return;
      requestedQuery = text;
      final requestId = ++generation;
      current = {};
      loading = true;
      failed = false;
      invalidIdentities = false;
      recordResults();
      emit();

      void apply(List<ProjectionSearchChoice<T>> results) {
        if (closed || requestId != generation) return;
        final next = <int, ProjectionSearchChoice<T>>{};
        for (final candidate in results) {
          final index = choices.indexWhere(
            (choice) => choice.value == candidate.value,
          );
          if (index < 0 || next.containsKey(index)) {
            loading = false;
            failed = true;
            invalidIdentities = true;
            recordResults();
            if (!helpVisible) show();
            return;
          }
          next[index] = candidate;
        }
        current = next;
        loading = false;
        page = 0;
        if (hadResultsFocus &&
            focus >= 0 &&
            (!current.containsKey(focus) ||
                current[focus]!.disabledReason != null)) {
          invalidFocus = true;
        } else if (current.containsKey(focus)) {
          invalidFocus = false;
        }
        if (hadResultsFocus && focus < 0 && current.isNotEmpty) {
          final items = visible();
          final enabled = items.indexWhere(
            (index) => item(index).disabledReason == null,
          );
          focus = enabled < 0 ? items.first : items[enabled];
        }
        recordResults();
        if (!helpVisible) show();
      }

      void fail(Object error) {
        if (closed || requestId != generation) return;
        loading = false;
        failed = true;
        recordResults();
        if (!helpVisible) show();
      }

      try {
        final response = search!(text);
        if (response is List<ProjectionSearchChoice<T>>) {
          apply(response);
        } else {
          Future<List<ProjectionSearchChoice<T>>>.value(response)
              .then(apply, onError: (Object error) => fail(error));
          out.line('Searching.');
          emit();
        }
      } catch (error) {
        fail(error);
      }
    }

    void enterResults() {
      final items = visible();
      if (!loading && !invalidFocus && items.contains(preferred)) {
        focus = preferred;
      } else if (!loading &&
          !invalidFocus &&
          items.isNotEmpty &&
          !items.contains(focus)) {
        focus = items.indexWhere((index) => item(index).disabledReason == null);
        focus = focus < 0 ? (items.isEmpty ? -1 : items.first) : items[focus];
        if (preferred < 0) preferred = focus;
      }
      hadResultsFocus = true;
      out.line('Results focused.');
      out.resultsFocusedEvent = true;
      recordResults();
      show();
    }

    /// Attempts acceptance of the zero-based source choice [index]. Returns
    /// the value when the attempt completes the prompt; null when refused.
    T? accept(
      int index, {
      bool explicitReference = false,
      String entryText = '',
      bool literal = false,
      bool paste = false,
    }) {
      if (loading ||
          (!explicitReference && invalidFocus) ||
          !visible().contains(index)) {
        out.line('Choose a current result reference.');
        out.rejectionReference = index + 1;
        out.rejectionRecorded = true;
        out.submission = QuerySubmission<T>(
          entry: entryText,
          reference: index + 1,
          isLiteral: literal,
          containsPaste: paste,
          accepted: false,
        );
        emit();
        return null;
      }
      final choice = item(index);
      if (choice.disabledReason != null) {
        out.line('Unavailable: ${choice.disabledReason}.');
        out.rejectionReference = index + 1;
        out.rejectionText = choice.disabledReason;
        out.rejectionRecorded = true;
        out.submission = QuerySubmission<T>(
          entry: entryText,
          reference: index + 1,
          value: choice.value,
          isLiteral: literal,
          containsPaste: paste,
          accepted: false,
        );
        emit();
        return null;
      }
      out.line(
        'Accepted: ${choice.label}.',
        tone: ProjectionLineTone.success,
        event: ProjectionLineEvent.result,
      );
      out.candidateAcceptance = QueryCandidateAcceptance(
        text: choice.label,
        reference: index + 1,
      );
      out.submission = QuerySubmission<T>(
        entry: entryText,
        reference: index + 1,
        value: choice.value,
        isLiteral: literal,
        containsPaste: paste,
        accepted: true,
      );
      emit();
      return choice.value;
    }

    try {
      if (linear) {
        // Linear interaction: query rounds alternate with results command
        // rounds, each round a command-aware single-line entry. The opening
        // round reports its initial text through the change machinery before
        // painting, so an initial request and its pending evidence precede
        // the first editable view exactly as the reference editor ordered
        // them.
        var editing = true;
        entry.reset(query);
        request(query);
        emit(includeEntry: true);
        while (true) {
          final event = await surface.nextEvent();
          if (event is PromptInputFailureEvent) {
            Error.throwWithStackTrace(event.error, event.stackTrace);
          }
          if (event is PromptInputEndedEvent) return InputEnded<T>();
          if (event is PromptKeyEvent &&
              event.key == PromptSurfaceKey.interrupt) {
            return Interrupted<T>();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
            if (helpVisible) {
              helpVisible = false;
              emit(includeEntry: true);
              continue;
            }
            return Cancelled<T>();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
            if (!helpVisible) {
              helpVisible = true;
              emit(includeEntry: true);
            }
            continue;
          }
          if (helpVisible) continue;

          if (event is PromptRejectedInputEvent) {
            out.notice(event.reason);
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptTextEvent) {
            final notice = entry.insert(
              event.text,
              event.paste,
              extraCommands: editing ? const {} : resultCommands,
              allowCommandPrefixes: true,
            );
            if (notice != null) out.notice(notice);
            if (editing) {
              query = entry.text;
              request(query);
            }
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
            final roundCommands = editing ? const <String>{} : resultCommands;
            final submitted = entry.submitted(roundCommands);
            final text = submitted.text;
            if (!entry.containsPaste && entry.synthetic < 0) {
              if (entry.text == '/help') {
                out.transcriptHelp = linearHelp(editing);
                entry.reset();
                emit(includeEntry: true);
                continue;
              }
              if (entry.text == '/cancel') return Cancelled<T>();
              if (!editing && resultCommands.contains(entry.text)) {
                final command = entry.text;
                entry.reset();
                switch (command) {
                  case '/search':
                    editing = true;
                    stage = QueryProjectionStage.query;
                    entry.reset(query);
                    entry.protect(const {});
                    emit(includeEntry: true);
                    continue;
                  case '/next':
                    if ((page + 1) * size < visible().length) page++;
                    recordResults();
                    show();
                    emit(includeEntry: true);
                    continue;
                  case '/previous':
                    if (page > 0) page--;
                    recordResults();
                    show();
                    emit(includeEntry: true);
                    continue;
                  case '/list':
                    show();
                    emit(includeEntry: true);
                    continue;
                }
              }
            }
            if (editing) {
              query = text;
              request(query);
              page = 0;
              editing = false;
              stage = QueryProjectionStage.results;
              entry.reset();
              enterResults();
              emit(includeEntry: true);
              continue;
            }
            // Results stage: a source-stable reference accepts a result.
            final reference = submitted.literal ? null : int.tryParse(text);
            if (reference == null ||
                reference < 1 ||
                reference > choices.length) {
              out.line('Enter a current result reference.');
              out.rejectionRecorded = true;
              out.submission = QuerySubmission<T>(
                entry: text,
                isLiteral: submitted.literal,
                containsPaste: submitted.containsPaste,
                accepted: false,
              );
              entry.reset();
              emit(includeEntry: true);
              continue;
            }
            final value = accept(
              reference - 1,
              explicitReference: true,
              entryText: text,
              literal: submitted.literal,
              paste: submitted.containsPaste,
            );
            if (value != null) return Accepted<T>(value);
            entry.reset();
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptKeyEvent) {
            if (_editKey(entry, event) && editing) {
              query = entry.text;
              request(query);
            }
          } else if (event is PromptGestureEvent &&
              event.modifiers.contains(PromptKeyModifier.control)) {
            if (event.key == 'A') entry.pos = 0;
            if (event.key == 'E') entry.pos = entry.chars.length;
          }
          emit(includeEntry: true);
        }
      }

      // Rich interaction: the query edits live; Tab, arrows or Enter enter
      // the results stage without accepting, and typing returns to editing.
      var editing = true;
      var actionFocus = false;
      var help = false;
      entry.reset(query);
      // The opening editing round reports its initial text through the change
      // machinery before painting, so an initial request and frame precede
      // the first editable view.
      request(query);
      show();
      emit(includeEntry: true);
      while (true) {
        final event = await surface.nextEvent();
        if (event is PromptInputFailureEvent) {
          Error.throwWithStackTrace(event.error, event.stackTrace);
        }
        if (event is PromptInputEndedEvent) return InputEnded<T>();
        if (event is PromptKeyEvent &&
            event.key == PromptSurfaceKey.interrupt) {
          return Interrupted<T>();
        }

        if (editing) {
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
            if (help) {
              help = false;
              helpVisible = false;
              emit(includeEntry: true);
              continue;
            }
            return Cancelled<T>();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
            if (!help) {
              help = true;
              helpVisible = true;
              emit(includeEntry: true);
            }
            continue;
          }
          if (help) continue;
          // Tab and vertical navigation leave the editor for the results.
          if (event is PromptKeyEvent &&
              (event.key == PromptSurfaceKey.tab ||
                  event.key == PromptSurfaceKey.arrowUp ||
                  event.key == PromptSurfaceKey.arrowDown ||
                  event.key == PromptSurfaceKey.enter)) {
            query = entry.text;
            editing = false;
            stage = QueryProjectionStage.results;
            // Enter ends the reference editor row with a newline before the
            // results stage commits its lines; Tab and arrows leave it live.
            if (event.key == PromptSurfaceKey.enter) commitPending = true;
            enterResults();
            continue;
          }
          if (event is PromptRejectedInputEvent) {
            out.notice(event.reason);
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptTextEvent) {
            final notice = entry.insert(
              event.text,
              event.paste,
              allowCommandPrefixes: true,
            );
            if (notice != null) out.notice(notice);
            query = entry.text;
            commitPending = true;
            request(query);
            show();
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptKeyEvent) {
            _editKey(entry, event);
            query = entry.text;
            commitPending = true;
            request(query);
            show();
            emit(includeEntry: true);
            continue;
          }
          if (event is PromptGestureEvent &&
              event.modifiers.contains(PromptKeyModifier.control)) {
            if (event.key == 'A') entry.pos = 0;
            if (event.key == 'E') entry.pos = entry.chars.length;
            query = entry.text;
            commitPending = true;
            request(query);
            show();
            emit(includeEntry: true);
          }
          continue;
        }

        // Results inspection stage.
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          if (!help) return Cancelled<T>();
          help = false;
          helpVisible = false;
          emit();
          continue;
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
          if (!help) {
            help = true;
            helpVisible = true;
            emit();
          }
          continue;
        }
        if (help) continue;
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.tab) {
          if (actionFocus) {
            actionFocus = false;
            editing = true;
            stage = QueryProjectionStage.query;
            out.line('Query focused.');
            emit();
            entry.reset(query);
            request(query);
            show();
            emit(includeEntry: true);
          } else {
            actionFocus = true;
            out.line('Cancel action focused; Enter cancels.');
            emit();
          }
          continue;
        }
        if (actionFocus &&
            event is PromptKeyEvent &&
            event.key == PromptSurfaceKey.enter) {
          return Cancelled<T>();
        }
        if (actionFocus &&
            event is PromptKeyEvent &&
            (event.key == PromptSurfaceKey.arrowUp ||
                event.key == PromptSurfaceKey.arrowDown)) {
          continue;
        }
        if (event is PromptKeyEvent &&
            (event.key == PromptSurfaceKey.arrowUp ||
                event.key == PromptSurfaceKey.arrowDown)) {
          final items = visible();
          if (items.isNotEmpty) {
            final index = items.indexOf(focus);
            invalidFocus = false;
            focus =
                items[(index + (event.key == PromptSurfaceKey.arrowUp ? -1 : 1))
                    .clamp(0, items.length - 1)];
            preferred = focus;
          }
          recordResults();
          show();
          continue;
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          final value = accept(focus);
          if (value != null) return Accepted<T>(value);
          continue;
        }
        if (event is PromptTextEvent) {
          if (event.paste &&
              event.text.runes.any((rune) => rune < 32 || rune == 127)) {
            out.line('Paste rejected: single-line printable text only.');
            out.rejectionRecorded = true;
            emit();
            continue;
          }
          query += event.text;
          actionFocus = false;
          editing = true;
          stage = QueryProjectionStage.query;
          entry.reset(query);
          request(query);
          show();
          emit(includeEntry: true);
          continue;
        }
      }
    } finally {
      closed = true;
      generation++;
    }
  }
}

/// Immutable Autocomplete configuration; each invocation creates its own
/// runtime state.
///
/// Candidates are response-local suggestions: a numbered candidate identifies
/// a position in the current response only, never a source-stable reference,
/// and a replaced or superseded response cannot be accepted. Literal entry
/// stays free text: identified paste and quoted commands are answer data.
final class ProjectionAutocomplete {
  ProjectionAutocomplete(
    this.label, {
    required this.suggestions,
    this.initialValue = '',
    this.required = false,
    this.validate,
    this.maxLength,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _checkTreeSearchText(label);
  }

  final String label;
  final FutureOr<List<String>> Function(String query) suggestions;
  final String initialValue;
  final bool required;
  final String? Function(String)? validate;
  final int? maxLength;
  final List<String> supplementaryHelp;

  String? _error(String value) {
    if (required && value.isEmpty) {
      return 'Required: enter a non-empty value and submit again.';
    }
    return validate?.call(value);
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final additionalHelp = supplementaryHelp.join(' ');
    final out = _QueryEmit<String>();
    var commitPending = false;
    var closed = false;
    var generation = 0;
    var candidates = <String>[];
    var loading = false;
    var failed = false;
    var helpVisible = false;
    var focus = -1;
    var open = true;
    var stage = QueryProjectionStage.query;
    final entry = _LineEntry();

    QueryProjectionPhase phase({bool idle = false}) => idle
        ? QueryProjectionPhase.idle
        : loading
        ? QueryProjectionPhase.loading
        : failed
        ? QueryProjectionPhase.failure
        : candidates.isEmpty
        ? QueryProjectionPhase.empty
        : QueryProjectionPhase.ready;

    String stageHelpText({required bool rich}) {
      if (loading) {
        return 'Suggestions are still pending; none can be accepted.';
      }
      if (failed) {
        return 'Suggestions are unavailable; editing the query retries them.';
      }
      if (candidates.isEmpty) {
        return rich
            ? 'No candidate matches the current text.'
            : 'No candidate matches the pending answer.';
      }
      if (rich) {
        return '${candidates.length} candidates; ${focus < 0 ? 'none active' : 'active: ${candidates[focus]}'}.';
      }
      return '${candidates.length} candidates for the pending answer.';
    }

    String candidateHelp() => candidates.isEmpty
        ? 'Candidates are response-local suggestions; a number only copies the current response into the pending answer.'
        : 'Candidates are response-local suggestions; a number copies one from the current response into the pending answer: ${[for (var i = 0; i < candidates.length; i++) '${i + 1} ${candidates[i]}'].join(', ')}.';

    const responseLocalWarning =
        'Candidates are response-local: a replaced response cannot be accepted.';
    final lengthRestrictions = <String>[
      if (maxLength != null) 'The answer is limited to $maxLength graphemes.',
    ];

    String linearHelpText(bool editing, String pending) => HelpMenu(
      title: 'Autocomplete — ${editing ? 'Query' : 'Results'}',
      warnings: const [responseLocalWarning],
      restrictions: lengthRestrictions,
      commands: editing
          ? standardLinearCommands
          : const [
              HelpEntry('/submit', 'Validate and accept pending answer'),
              HelpEntry('/edit', 'Edit search query'),
              HelpEntry('/help', 'Show this help'),
              HelpEntry('/cancel', 'Cancel prompt'),
            ],
      commandNote: shortCommandQuotingNote,
      format: editing
          ? const [
              'Enter requests suggestions; your text remains the pending answer.',
            ]
          : const [
              'Enter a candidate number to copy it into the pending answer.',
            ],
      notes: [
        stageHelpText(rich: false),
        if (!editing) candidateHelp(),
        additionalHelp,
      ],
    ).render();

    void emit({
      bool redrawFrame = false,
      bool includeEntry = false,
      bool entryVisible = true,
      bool paintRows = false,
      bool commitsInput = false,
      bool idle = false,
      String queryText = '',
      String? pendingAnswer,
    }) {
      final commitNow = commitsInput || commitPending;
      commitPending = false;
      surface.present(
        QueryProjection<String>(
          label: DisplayText.from(label),
          component: 'Autocomplete',
          query: DisplayText.from(queryText),
          stage: stage,
          phase: phase(idle: idle),
          rows: [
            for (var index = 0; index < candidates.length; index++)
              QueryProjectionRow(
                label: DisplayText.from(candidates[index]),
                position: index + 1,
                focused: index == focus,
              ),
          ],
          totalResults: candidates.length,
          focusPosition: focus < 0 ? 0 : focus + 1,
          suggestionsOpen: open,
          entry: includeEntry ? entry.region : null,
          caret: entry.pos,
          entryLength: entry.chars.length,
          containsPaste: entry.containsPaste,
          entryVisible: entryVisible,
          redrawFrame: redrawFrame,
          paintRows: paintRows,
          pendingAnswer: pendingAnswer == null
              ? null
              : DisplayText.from(pendingAnswer),
          occurrences: out.occurrences,
          help: helpVisible
              ? [
                  for (final lineText
                      in (linear
                              ? linearHelpText(
                                  stage == QueryProjectionStage.query,
                                  pendingAnswer ?? '',
                                )
                              : HelpMenu(
                                  title: 'Autocomplete',
                                  warnings: const [responseLocalWarning],
                                  restrictions: lengthRestrictions,
                                  shortcuts: const [
                                    HelpEntry(
                                      'Tab',
                                      'Copy active candidate into editable text',
                                    ),
                                    HelpEntry('Up/Down', 'Inspect candidates'),
                                    HelpEntry(
                                      'Enter',
                                      'Accept active candidate, or submit free text',
                                    ),
                                    HelpEntry('F1', 'Open help'),
                                    HelpEntry(
                                      'Escape',
                                      'Dismiss help/suggestions, or cancel',
                                    ),
                                    HelpEntry('Ctrl+C', 'Interrupt'),
                                  ],
                                  notes: [
                                    stageHelpText(rich: true),
                                    additionalHelp,
                                  ],
                                ).render())
                          .split('\n'))
                    DisplayText.from(lineText),
                ]
              : null,
          helpActive: helpVisible,
          transcriptHelp: out.transcriptHelp == null
              ? null
              : [
                  for (final line in out.transcriptHelp!.split('\n'))
                    DisplayText.from(line),
                ],
          submission: out.submission,
          candidateAcceptance: out.candidateAcceptance,
          rejectionReference: out.rejectionReference,
          rejectionText: out.rejectionText,
          rejectionRecorded: out.rejectionRecorded,
          resultsRecordable: out.resultsRecordable,
          commitsInput: commitNow,
        ),
      );
      out.reset();
    }

    void recordResults() {
      out.resultsRecordable = true;
    }

    try {
      if (linear) {
        const resultCommands = {'/submit', '/edit'};
        var pending = initialValue;
        var editing = true;
        entry.reset(pending);
        entry.protect(resultCommands);
        stage = QueryProjectionStage.query;
        emit(includeEntry: true, queryText: pending);
        while (true) {
          final event = await surface.nextEvent();
          if (event is PromptInputFailureEvent) {
            Error.throwWithStackTrace(event.error, event.stackTrace);
          }
          if (event is PromptInputEndedEvent) return InputEnded<String>();
          if (event is PromptKeyEvent &&
              event.key == PromptSurfaceKey.interrupt) {
            return Interrupted<String>();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
            if (helpVisible) {
              helpVisible = false;
              emit(includeEntry: true, queryText: pending);
              continue;
            }
            return Cancelled<String>();
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
            if (!helpVisible) {
              helpVisible = true;
              emit(includeEntry: true, queryText: pending);
            }
            continue;
          }
          if (helpVisible) continue;

          if (event is PromptRejectedInputEvent) {
            out.notice(event.reason);
            emit(includeEntry: true, queryText: pending);
            continue;
          }
          if (event is PromptTextEvent) {
            final notice = entry.insert(
              event.text,
              event.paste,
              maxLength: editing ? maxLength : null,
              extraCommands: editing ? const {} : resultCommands,
              allowCommandPrefixes: true,
            );
            if (notice != null) out.notice(notice);
            emit(includeEntry: true, queryText: pending);
            continue;
          }
          if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
            final roundCommands = editing ? const <String>{} : resultCommands;
            final submitted = entry.submitted(roundCommands);
            final text = submitted.text;
            if (!entry.containsPaste && entry.synthetic < 0) {
              if (entry.text == '/help') {
                out.transcriptHelp = linearHelpText(editing, pending);
                entry.reset();
                emit(includeEntry: true, queryText: pending);
                continue;
              }
              if (entry.text == '/cancel') return Cancelled<String>();
            }
            if (!editing &&
                !entry.containsPaste &&
                entry.synthetic < 0 &&
                resultCommands.contains(entry.text)) {
              final command = entry.text;
              if (command == '/submit') {
                final error = _error(pending);
                if (error != null) {
                  out.line(error);
                  out.submission = QuerySubmission<String>(
                    entry: text,
                    value: pending,
                    isLiteral: submitted.literal,
                    containsPaste: submitted.containsPaste,
                    accepted: false,
                  );
                  entry.reset();
                  emit(includeEntry: true, queryText: pending);
                  continue;
                }
                out.submission = QuerySubmission<String>(
                  entry: text,
                  value: pending,
                  isLiteral: submitted.literal,
                  containsPaste: submitted.containsPaste,
                  accepted: true,
                );
                emit(
                  includeEntry: true,
                  entryVisible: false,
                  queryText: pending,
                );
                return Accepted<String>(pending);
              }
              // /edit returns to the query stage.
              generation++;
              candidates = [];
              loading = false;
              failed = false;
              editing = true;
              stage = QueryProjectionStage.query;
              entry.reset(pending);
              entry.protect(resultCommands);
              emit(includeEntry: true, queryText: pending);
              continue;
            }
            if (editing) {
              if (maxLength != null && text.characters.length > maxLength!) {
                out.line('Text exceeds maximum length; edit and submit again.');
                pending = text;
                out.submission = QuerySubmission<String>(
                  entry: text,
                  value: text,
                  isLiteral: submitted.literal,
                  containsPaste: submitted.containsPaste,
                  accepted: false,
                );
                entry.reset(pending);
                entry.protect(const {});
                emit(includeEntry: true, queryText: pending);
                continue;
              }
              pending = text;
              candidates = [];
              failed = false;
              loading = true;
              final requestId = ++generation;
              out.submission = QuerySubmission<String>(
                entry: text,
                value: text,
                isLiteral: submitted.literal,
                containsPaste: submitted.containsPaste,
                accepted: false,
              );

              void apply(List<String> items) {
                if (closed || requestId != generation) return;
                loading = false;
                failed = false;
                candidates = items
                    .where((item) => !item.runes.any((r) => r < 32 || r == 127))
                    .toList();
                out.line('${candidates.length} suggestions.');
                emit(paintRows: true, queryText: pending);
              }

              void fail(Object error) {
                if (closed || requestId != generation) return;
                loading = false;
                failed = true;
                out.line('Suggestions unavailable.');
                recordResults();
                emit(queryText: pending);
              }

              // The editor's submission is evidence, not output: flush it
              // before the response machinery commits its own lines.
              emit(queryText: pending);
              try {
                final response = suggestions(pending);
                if (response is List<String>) {
                  apply(response);
                } else {
                  out.line('Loading suggestions.');
                  emit(queryText: pending);
                  Future<List<String>>.value(response)
                      .then(apply, onError: (Object error) => fail(error));
                }
              } catch (error) {
                fail(error);
              }
              recordResults();
              out.line(
                'Pending answer: $pending. Choose a number or /submit, /edit, /help, /cancel.',
              );
              out.resultsFocusedEvent = true;
              editing = false;
              stage = QueryProjectionStage.results;
              entry.reset();
              emit(
                includeEntry: true,
                queryText: pending,
                pendingAnswer: pending,
              );
              continue;
            }
            // Results stage: a number copies a response-local candidate.
            final index = submitted.literal ? null : int.tryParse(text);
            if (index != null && index > 0 && index <= candidates.length) {
              final candidate = candidates[index - 1];
              if (maxLength != null &&
                  candidate.characters.length > maxLength!) {
                out.line('Candidate exceeds maximum length.');
                out.rejectionRecorded = true;
                out.submission = QuerySubmission<String>(
                  entry: text,
                  isLiteral: submitted.literal,
                  containsPaste: submitted.containsPaste,
                  accepted: false,
                );
                entry.reset();
                emit(includeEntry: true, queryText: pending);
                continue;
              }
              pending = candidate;
              out.line(
                'Accepted into pending answer: $pending. Use /submit to finish or /edit to change.',
              );
              out.candidateAcceptance = QueryCandidateAcceptance(
                text: candidate,
              );
              out.submission = QuerySubmission<String>(
                entry: text,
                isLiteral: submitted.literal,
                containsPaste: submitted.containsPaste,
                accepted: false,
              );
              entry.reset();
              emit(
                includeEntry: true,
                queryText: pending,
                pendingAnswer: pending,
              );
              continue;
            }
            out.line(
              'Choose a listed number or /submit, /edit, /help, /cancel.',
            );
            out.rejectionRecorded = true;
            out.submission = QuerySubmission<String>(
              entry: text,
              isLiteral: submitted.literal,
              containsPaste: submitted.containsPaste,
              accepted: false,
            );
            entry.reset();
            emit(includeEntry: true, queryText: pending);
            continue;
          }
          if (event is PromptKeyEvent) {
            _editKey(entry, event);
          } else if (event is PromptGestureEvent &&
              event.modifiers.contains(PromptKeyModifier.control)) {
            if (event.key == 'A') entry.pos = 0;
            if (event.key == 'E') entry.pos = entry.chars.length;
          }
          emit(includeEntry: true, queryText: pending);
        }
      }

      // Rich interaction: one continuous editor; suggestions update live and
      // Tab/Enter accept an active candidate into the editable text.
      var value = initialValue;
      var query = '';
      var queryStarted = false;
      String? deferredNotice;
      entry.reset(value);

      void notice(String text) {
        if (helpVisible) {
          deferredNotice = text;
        } else {
          out.line(text);
        }
      }

      void changed(String text) {
        if (queryStarted && text == query) return;
        queryStarted = true;
        query = text;
        focus = -1;
        open = true;
        candidates = [];
        loading = true;
        failed = false;
        recordResults();
        emit(queryText: query);
        final requestId = ++generation;

        void apply(List<String> items) {
          if (closed || requestId != generation) return;
          loading = false;
          failed = false;
          candidates = items
              .where((item) => !item.runes.any((r) => r < 32 || r == 127))
              .toList();
          recordResults();
          notice('${candidates.length} suggestions; none active.');
          emit(paintRows: true, queryText: query);
        }

        void fail(Object error) {
          if (closed || requestId != generation) return;
          loading = false;
          failed = true;
          recordResults();
          notice('Suggestions unavailable.');
          emit(queryText: query);
        }

        try {
          final response = suggestions(text);
          if (response is List<String>) {
            apply(response);
          } else {
            out.line('Loading suggestions.');
            emit(queryText: query);
            Future<List<String>>.value(response)
                .then(apply, onError: (Object error) => fail(error));
          }
        } catch (error) {
          fail(error);
        }
      }

      // The opening round reports its initial text through the change
      // machinery before painting the editable view.
      changed(value);
      emit(includeEntry: true, queryText: queryStarted ? query : value);
      while (true) {
        final event = await surface.nextEvent();
        if (event is PromptInputFailureEvent) {
          Error.throwWithStackTrace(event.error, event.stackTrace);
        }
        if (event is PromptInputEndedEvent) return InputEnded<String>();
        if (event is PromptKeyEvent &&
            event.key == PromptSurfaceKey.interrupt) {
          return Interrupted<String>();
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          if (helpVisible) {
            helpVisible = false;
            if (deferredNotice case final text?) out.line(text);
            deferredNotice = null;
            emit(includeEntry: true, queryText: query);
            continue;
          }
          if (open && (loading || candidates.isNotEmpty)) {
            open = false;
            loading = false;
            focus = -1;
            generation++;
            candidates = [];
            recordResults();
            out.line('Suggestions dismissed.');
            emit(includeEntry: true, queryText: query, idle: true);
            continue;
          }
          return Cancelled<String>();
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
          if (!helpVisible) {
            helpVisible = true;
            emit(includeEntry: true, queryText: query);
          }
          continue;
        }
        if (helpVisible) continue;

        // Candidate inspection and acceptance gestures.
        if (event is PromptKeyEvent &&
            (event.key == PromptSurfaceKey.arrowDown ||
                event.key == PromptSurfaceKey.arrowUp) &&
            open &&
            candidates.isNotEmpty) {
          if (event.key == PromptSurfaceKey.arrowDown) {
            focus = (focus + 1).clamp(0, candidates.length - 1);
          } else {
            focus = focus < 0
                ? candidates.length - 1
                : (focus - 1).clamp(0, candidates.length - 1);
          }
          recordResults();
          out.line('Active candidate, not accepted: ${candidates[focus]}.');
          emit(includeEntry: true, paintRows: true, queryText: query);
          continue;
        }
        if (open &&
            candidates.isNotEmpty &&
            event is PromptKeyEvent &&
            (event.key == PromptSurfaceKey.tab ||
                (event.key == PromptSurfaceKey.enter && focus >= 0))) {
          final candidate = candidates[focus < 0 ? 0 : focus];
          if (maxLength != null && candidate.characters.length > maxLength!) {
            out.line('Candidate exceeds maximum length.');
            out.rejectionRecorded = true;
            emit(includeEntry: true, queryText: query);
            continue;
          }
          value = candidate;
          query = value;
          focus = -1;
          open = false;
          generation++;
          candidates = [];
          entry.reset(value);
          out.line('Accepted into editable text: $value. Enter submits.');
          out.candidateAcceptance = QueryCandidateAcceptance(text: candidate);
          emit(includeEntry: true, queryText: query);
          continue;
        }
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          final text = entry.text;
          final error = _error(text);
          out.submission = QuerySubmission<String>(
            entry: text,
            value: text,
            isLiteral: false,
            containsPaste: entry.containsPaste,
            accepted: error == null,
          );
          if (error == null) {
            emit(includeEntry: true, entryVisible: false, queryText: query);
            return Accepted<String>(text);
          }
          out.line(error);
          value = text;
          emit(includeEntry: true, queryText: query);
          continue;
        }
        if (event is PromptRejectedInputEvent) {
          out.notice(event.reason);
          emit(includeEntry: true, queryText: query);
          continue;
        }
        if (event is PromptTextEvent) {
          final noticeText = entry.insert(
            event.text,
            event.paste,
            maxLength: maxLength,
            allowCommandPrefixes: true,
          );
          if (noticeText != null) out.notice(noticeText);
          value = entry.text;
          commitPending = true;
          changed(value);
          emit(includeEntry: true, queryText: query);
          continue;
        }
        if (event is PromptKeyEvent) {
          _editKey(entry, event);
          value = entry.text;
          commitPending = true;
          changed(value);
          emit(includeEntry: true, queryText: query);
          continue;
        }
        if (event is PromptGestureEvent &&
            event.modifiers.contains(PromptKeyModifier.control)) {
          if (event.key == 'A') entry.pos = 0;
          if (event.key == 'E') entry.pos = entry.chars.length;
          value = entry.text;
          commitPending = true;
          changed(value);
          emit(includeEntry: true, queryText: query);
        }
      }
    } finally {
      closed = true;
      generation++;
    }
  }
}
