# Cursor-driven picker commands

Type: task
Status: resolved

## Task

Replace the typed `open N`/`choose N`/`path` picker interaction with a
cursor-driven browser: arrow-key navigation and a slash command line in rich
mode, numbered activation and slash commands in linear mode, uniform
Enter-descends directory semantics, `/select` for directoryPicker, and the
new multi-select filesPicker returning `List<String>`.

## Answer

Implemented in `lib/src/projection_filesystem.dart` (behavior),
`lib/src/projection_filesystem_surface.dart` (rendering: windowed rich
frame repaint, focus accent, toggle markers, command-line row, linear
paging), `lib/src/prompt_surface.dart` (projection facts: focusReference,
selectedPaths, page, typeAheadPrefix, filesPicker kind; literalPath stage
removed), `lib/src/theme_filesystem_components.dart` and
`lib/src/public_theme_api.dart` (`filesPicker` wiring).

Behavior evidence: `test/projection_filesystem_behavior_test.dart` covers
rich cursor navigation, type-ahead jump, the slash command line,
right/left-arrow descent and parent traversal, filesPicker selection-order
accumulation, review-time blocking of vanished selections, linear numbered
toggling, stale-reference refresh, link approval and cycle handling.
