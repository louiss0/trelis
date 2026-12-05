# Filesystem picker command redesign

## Problem

The file and directory pickers were type-a-command interfaces: nothing was
focusable, Enter on an empty line did nothing, and submission required typing
`choose N` at the listing plus a bare Enter at review. Users could not
discover how to submit. Literal path entry inside the picker (`path`) also
duplicated PathInput's contract.

## Design

All actions are commands or navigation gestures; there is no `choose`, no
`open` and no literal path entry inside the pickers. PathInput is untouched
and keeps its literal-path contract.

### Navigation

- Rich: Up/Down move focus; PageUp/PageDown jump a page; Home/End jump to
  the first or last entry; typing letters jumps focus to the next
  prefix-matching entry; Right arrow descends into the focused directory;
  Left arrow moves to the parent. Windowed scrolling keeps the focus visible
  in long listings.
- Linear and screen reader: a typed entry number + Enter activates that
  entry; `/next` and `/previous` page the listing.
- `/` opens a command line in rich mode (multiSelect-filter style); Enter
  runs the command; Escape closes the line first, then cancels.
- Commands in both modes: `/parent`, `/refresh`, `/hidden`, `/links`,
  `/select` (DirectoryPicker only), `/next`, `/previous`.
- Focus resets to the top entry whenever the listing changes.

### Selection: uniform descend

Enter on a directory descends in every picker and every mode. There is no
target-awareness, which keeps linear directoryPicker browsing possible and
keeps one mental model across pickers.

- filePicker: Enter on a file reviews it.
- directoryPicker: `/select` reviews the current directory (navigate into
  the wanted directory first, OS-style).
- filesPicker (new multi-select): Space toggles the focused file in rich
  mode; a number + Enter toggles in linear mode. Toggled files accumulate
  across directories in selection order, keyed by path, surviving `/refresh`
  and directory changes. Directories are never selectable. Enter submits the
  whole selection to one review listing every selected path; an empty
  selection is allowed.

### Review

- Single pickers: the candidate is re-inspected, bare Enter accepts, and
  Escape returns to the same listing without accepting. There is no `edit`
  command; cancellation is one more Escape away in the browsing stage.
- filesPicker: acceptance re-inspects every path and blocks submission with
  a warning naming the failures when any path vanished or changed type.
- Review Escape semantics apply to every picker: Escape in review returns to
  browsing, Escape in browsing cancels.

### API

- `theme.filesPicker(label, {base, ...})` returns `ThemePrompt<List<String>>`.
- `filePicker`/`directoryPicker` signatures are unchanged and still return
  `ThemePrompt<String>`.

## Links are never followed implicitly

`/links` approves exactly one open of the focused (rich) or numbered
(linear) linked directory. A linked cycle or an unresolvable link keeps the
current directory. Link traversal approval has no effect on non-links.
