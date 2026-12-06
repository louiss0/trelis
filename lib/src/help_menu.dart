/// Internal structured help-menu builder shared by all interactive components.
///
/// Produces a tight, consistent multi-line layout with warnings and
/// restrictions at the top, aligned-column shortcut and command tables only
/// when needed, optional format/rules, and optional context/supplementary notes.
library;

/// One aligned key/command row inside a [HelpMenu] section.
final class HelpEntry {
  const HelpEntry(this.key, this.description);

  final String key;
  final String description;
}

/// Shared quoting/paste note for linear command-aware inputs.
const String standardCommandQuotingNote =
    'Quote commands with a backslash; double a leading backslash. Identified paste is literal; unframed paste cannot be distinguished from typing.';

/// Shorter quoting/paste note for components where unframed paste is not called out.
const String shortCommandQuotingNote =
    'Quote commands with a backslash; double a leading backslash. Identified paste is literal.';

/// Standard single-line editing shortcuts shared across text-like components.
const List<HelpEntry> standardLineEditShortcuts = [
  HelpEntry('Left/Right', 'Move caret'),
  HelpEntry('Home/End', 'Jump to line start / end'),
  HelpEntry('Backspace/Delete', 'Erase character'),
  HelpEntry('Enter', 'Submit'),
  HelpEntry('F1', 'Open help'),
  HelpEntry('Escape', 'Dismiss help or cancel'),
  HelpEntry('Ctrl+C', 'Interrupt'),
];

/// Standard linear `/help` and `/cancel` commands.
const List<HelpEntry> standardLinearCommands = [
  HelpEntry('/help', 'Show this help'),
  HelpEntry('/cancel', 'Cancel prompt'),
];

/// Structured help menu rendered as a tight, scannable multi-line block.
final class HelpMenu {
  const HelpMenu({
    required this.title,
    this.warnings = const [],
    this.restrictions = const [],
    this.shortcuts = const [],
    this.commands = const [],
    this.commandsHeading = 'Commands',
    this.commandNote,
    this.format = const [],
    this.notes = const [],
  });

  final String title;
  final List<String> warnings;
  final List<String> restrictions;
  final List<HelpEntry> shortcuts;
  final List<HelpEntry> commands;
  final String commandsHeading;
  final String? commandNote;
  final List<String> format;
  final List<String> notes;

  List<String> lines() {
    final out = <String>['Help: $title'];
    _appendBullets(out, 'Warnings', warnings);
    _appendBullets(out, 'Restrictions', restrictions);
    _appendTable(out, 'Shortcuts', shortcuts);
    _appendTable(out, commandsHeading, commands, note: commandNote);
    _appendBullets(out, 'Format', format);
    _appendBullets(out, 'Notes', notes);
    return out;
  }

  String render() => lines().join('\n');

  static void _appendBullets(
    List<String> out,
    String heading,
    List<String> items,
  ) {
    final expanded = <String>[
      for (final item in items)
        for (final line in item.split(RegExp(r'\r\n|\r|\n')))
          if (line.trim().isNotEmpty) line,
    ];
    if (expanded.isEmpty) return;
    out.add('$heading:');
    for (final line in expanded) {
      out.add('  - $line');
    }
  }

  static void _appendTable(
    List<String> out,
    String heading,
    List<HelpEntry> entries, {
    String? note,
  }) {
    if (entries.isEmpty && (note == null || note.trim().isEmpty)) return;
    out.add('$heading:');
    var width = 0;
    for (final entry in entries) {
      if (entry.key.length > width) width = entry.key.length;
    }
    final columnWidth = width + 2;
    for (final entry in entries) {
      out.add('  ${entry.key.padRight(columnWidth)}${entry.description}');
    }
    if (note != null && note.trim().isNotEmpty) {
      out.add('  Note: $note');
    }
  }
}
