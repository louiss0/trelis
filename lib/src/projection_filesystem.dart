/// Environment-agnostic PathInput, FilePicker and DirectoryPicker behavior.
///
/// These implementations consume decoded prompt input events and submit
/// immutable typed filesystem projections. They own path interpretation,
/// completion semantics, browsing state, target validation, review workflow
/// and outcomes; they do not know terminal bytes, geometry, glyphs, colour,
/// measurement, acquisition or output ownership.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:characters/characters.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as path;

import 'help_menu.dart';
import 'posix_errno.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Grapheme-correct single-line editing state shared by filesystem stages.
final class _FilesystemEntry {
  _FilesystemEntry(String initial, {required bool linear}) {
    reset(initial, linear: linear);
  }

  var chars = <String>[];
  var caret = 0;
  var provenance = <bool>[];
  var synthetic = -1;

  void reset(String initial, {required bool linear}) {
    chars = initial.characters.toList();
    provenance = List<bool>.filled(chars.length, false, growable: true);
    caret = chars.length;
    synthetic = -1;
    // A retained command-shaped or backslash-led initial value enters the
    // linear editor with the same synthetic quoting protection as the legacy
    // line editor. Rich entry has no command vocabulary.
    if (linear &&
        (initial == '/cancel' ||
            initial == '/help' ||
            initial.startsWith(r'\'))) {
      chars.insert(0, r'\');
      provenance.insert(0, false);
      caret++;
      synthetic = 0;
    }
  }

  String get text => chars.join();
  bool get containsPaste => provenance.contains(true);

  TextInputEditableRegion get region => TextInputEditableRegion(
    beforeCaret: DisplayText.from(chars.take(caret).join()),
    afterCaret: DisplayText.from(chars.skip(caret).join()),
  );

  /// Inserts text and returns a paste/insert rejection reason, if any.
  String? insert(String data, bool paste) {
    if (paste && data.runes.any((rune) => rune < 32 || rune == 127)) {
      return 'Paste rejected: single-line printable text only.';
    }
    final added = data.characters.toList();
    chars.insertAll(caret, added);
    if (synthetic >= caret) synthetic += added.length;
    provenance.insertAll(caret, List<bool>.filled(added.length, paste));
    caret += added.length;

    // Input may arrive as code-point fragments. Editing is defined over
    // grapheme clusters, so re-split the complete entry and carry caret,
    // paste provenance and synthetic command protection across the join.
    final caretOffset = chars.take(caret).join().length;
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
    caret = 0;
    synthetic = -1;
    for (var index = 0; index < chars.length; index++) {
      final end = offset + chars[index].length;
      provenance.add(flags.sublist(offset, end).contains(true));
      if (offset < caretOffset) caret = index + 1;
      if (syntheticOffset >= offset && syntheticOffset < end) {
        synthetic = index;
      }
      offset = end;
    }
    return null;
  }

  void erase(bool backward) {
    if (backward) {
      if (caret <= 0) return;
      caret--;
    } else if (caret >= chars.length) {
      return;
    }
    chars.removeAt(caret);
    provenance.removeAt(caret);
    if (caret == synthetic) {
      synthetic = -1;
    } else if (caret < synthetic) {
      synthetic--;
    }
  }

  /// Resolves command quoting and returns the submitted text plus evidence.
  ({String text, bool literal, bool containsPaste}) submitted({
    required bool linear,
  }) {
    final original = text;
    var value = original;
    final literal =
        synthetic >= 0 ||
        provenance.contains(true) ||
        (linear &&
            (value.startsWith(r'\\') ||
                (value.startsWith(r'\') &&
                    {'/cancel', '/help'}.contains(value.substring(1)))));
    if (synthetic >= 0) {
      final answer = chars.toList();
      answer[synthetic] = answer[synthetic].substring(1);
      value = answer.join();
    } else if (linear &&
        !provenance.contains(true) &&
        (value.startsWith(r'\\') ||
            (value.startsWith(r'\') &&
                {'/cancel', '/help'}.contains(value.substring(1))))) {
      value = value.substring(1);
    }
    return (
      text: value,
      literal: literal,
      containsPaste: provenance.contains(true),
    );
  }
}

/// Applies one decoded editing event to [entry].
///
/// The returned string is `submit`, `edited`, `ignored` or `unhandled` for
/// workflow keys owned by the caller (escape/help/lifecycle). Paste rejection
/// is reported as `edited` with [rejection] set because the legacy editor
/// repaints immediately after the notice.
({String kind, String? rejection}) _applyEditingEvent(
  PromptInputEvent event,
  _FilesystemEntry entry,
) {
  if (event is PromptRejectedInputEvent) {
    return (kind: 'edited', rejection: event.reason);
  }
  if (event is PromptTextEvent) {
    return (kind: 'edited', rejection: entry.insert(event.text, event.paste));
  }
  if (event is PromptIgnoredInputEvent) {
    return (kind: 'ignored', rejection: null);
  }
  if (event is! PromptKeyEvent) return (kind: 'unhandled', rejection: null);
  switch (event.key) {
    case PromptSurfaceKey.enter:
      return (kind: 'submit', rejection: null);
    case PromptSurfaceKey.arrowLeft:
      if (entry.caret > 0) entry.caret--;
    case PromptSurfaceKey.arrowRight:
      if (entry.caret < entry.chars.length) entry.caret++;
    case PromptSurfaceKey.home:
      entry.caret = 0;
    case PromptSurfaceKey.end:
      entry.caret = entry.chars.length;
    case PromptSurfaceKey.backspace:
      entry.erase(true);
    case PromptSurfaceKey.delete:
      entry.erase(false);
    default:
      return (kind: 'ignored', rejection: null);
  }
  return (kind: 'edited', rejection: null);
}

String _pathCandidate(String value, String base) {
  if (value.isEmpty ||
      value.contains('\x00') ||
      value.contains('\r') ||
      value.contains('\n')) {
    return '';
  }
  if (Platform.isWindows && RegExp(r'^[a-zA-Z]:(?![\\/])').hasMatch(value)) {
    return '';
  }
  if (Platform.isWindows &&
      (value.startsWith(r'\') || value.startsWith('/')) &&
      !value.startsWith(r'\\') &&
      !value.startsWith('//')) {
    return '${path.rootPrefix(base)}${value.substring(1)}';
  }
  if (path.isAbsolute(value)) return value;
  return '$base${path.separator}$value';
}

bool _pathInputValid(String value) {
  return value.isNotEmpty &&
      !value.contains('\x00') &&
      !value.contains('\r') &&
      !value.contains('\n') &&
      !(Platform.isWindows && RegExp(r'^[a-zA-Z]:(?![\\/])').hasMatch(value));
}

Future<String?> _pathError(
  String? candidate, {
  required bool allowNonexistent,
  required String target,
}) async {
  if (candidate == null) {
    return 'Enter a non-empty valid native path; drive-relative paths are not supported.';
  }
  if (allowNonexistent && target == 'any') return null;
  try {
    final type = await FileSystemEntity.type(candidate);
    if (type == FileSystemEntityType.notFound) {
      final failure = _inspectionFailure(candidate);
      if (failure != null) return failure;
      return allowNonexistent ? null : 'Target must exist.';
    }
    if (target == 'file' && type != FileSystemEntityType.file) {
      return 'Target must be a file.';
    }
    if (target == 'directory' && type != FileSystemEntityType.directory) {
      return 'Target must be a directory.';
    }
    return null;
  } on FileSystemException catch (error) {
    return 'Cannot inspect target: ${error.message}';
  }
}

// Dart's type() maps filesystem errors to notFound. Probe again with native
// error codes and fail closed when absence cannot be established.
String? _inspectionFailure(String candidate) {
  try {
    if (Platform.isWindows) {
      final kernel = DynamicLibrary.open('kernel32.dll');
      final attributes = kernel
          .lookupFunction<
            Uint32 Function(Pointer<Utf16>),
            int Function(Pointer<Utf16>)
          >('GetFileAttributesW');
      final lastError = kernel
          .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
      final name = candidate.toNativeUtf16();
      try {
        final result = attributes(name);
        if (result != 0xffffffff) return 'Cannot inspect target type.';
        final code = lastError();
        if (code == 2) return null;
        if (code == 3) {
          var prefix = candidate;
          final rootLength = path.rootPrefix(candidate).length;
          while (prefix.length > rootLength) {
            final slash = prefix.lastIndexOf(RegExp(r'[\\/]'));
            if (slash < rootLength) {
              prefix = candidate.substring(0, rootLength);
            } else {
              prefix = prefix.substring(0, slash);
              if (prefix.length < rootLength) {
                prefix = candidate.substring(0, rootLength);
              }
            }
            final parentName = prefix.toNativeUtf16();
            try {
              final parent = attributes(parentName);
              if (parent != 0xffffffff) {
                return (parent & 0x10) != 0
                    ? null
                    : 'A path parent is not a directory.';
              }
              final parentError = lastError();
              if (parentError != 2 && parentError != 3) {
                return 'Cannot inspect target parent (Windows error $parentError).';
              }
            } finally {
              calloc.free(parentName);
            }
            if (prefix.length <= rootLength) break;
          }
          return 'Cannot inspect target parent.';
        }
        return 'Cannot inspect target (Windows error $code).';
      } finally {
        calloc.free(name);
      }
    }
    final libc = DynamicLibrary.process();
    final access = libc
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, int)
        >('access');
    final errno = posixErrnoAccessor(libc);
    if (errno == null) {
      return 'Cannot determine whether target exists on this platform.';
    }
    final name = candidate.toNativeUtf8();
    try {
      if (access(name, 0) == 0) return 'Cannot inspect target type.';
      final code = errno().value;
      if (code == 2) return null;
      return 'Cannot inspect target (filesystem error $code).';
    } finally {
      calloc.free(name);
    }
  } catch (_) {
    return 'Cannot determine whether target exists.';
  }
}

int? _windowsAttributes(String candidate) {
  if (!Platform.isWindows) return null;
  try {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final attributes = kernel
        .lookupFunction<
          Uint32 Function(Pointer<Utf16>),
          int Function(Pointer<Utf16>)
        >('GetFileAttributesW');
    final name = candidate.toNativeUtf16();
    try {
      final result = attributes(name);
      return result == 0xffffffff ? null : result;
    } finally {
      calloc.free(name);
    }
  } catch (_) {
    return null;
  }
}

String _pathEntryHelp({
  required bool linear,
  required bool allowNonexistent,
  required String target,
  required String base,
}) {
  final existence = allowNonexistent
      ? 'Prospective paths are permitted, so a target that does not exist can be returned.'
      : 'The target must already exist.';
  final type = switch (target) {
    'file' => 'The target must be a file.',
    'directory' => 'The target must be a directory.',
    _ => 'Any target type is accepted.',
  };
  return HelpMenu(
    title: 'PathInput — Entry',
    warnings: const [
      'Nothing is created, opened, or changed; the result is a snapshot so later filesystem operations can still fail.',
      'Not evaluated by a shell: no variable, tilde, or glob expansion, no quote stripping, no link canonicalization, and no working-directory change.',
    ],
    restrictions: [
      existence,
      type,
      'Unusable names, uninspectable targets, non-directory parents, and drive-relative Windows paths (e.g. C:name) are rejected; .. segments are retained.',
    ],
    shortcuts: linear
        ? const []
        : const [
            HelpEntry('Enter', 'Submit path for review'),
            HelpEntry('F1', 'Open help'),
            HelpEntry('Escape', 'Dismiss help or cancel'),
            HelpEntry('Ctrl+C', 'Interrupt'),
          ],
    commands: linear ? standardLinearCommands : const [],
    commandNote: linear
        ? r'/help is cleared instead of typed; enter \/help or \/cancel for literal paths, double a leading backslash, and enter three for a UNC pair. Identified paste is literal; unframed paste cannot be distinguished from typing.'
        : null,
    format: [
      'Literal native path relative to $base.',
      if (linear)
        'Enter submits for review; an empty line submits the current draft.',
    ],
    notes: const [
      'Review shows the resolved candidate before it is returned.',
      'FilePicker and DirectoryPicker browse the filesystem instead (links require explicit per-open approval).',
    ],
  ).render();
}

String _pathReviewHelp({
  required bool linear,
  required String candidate,
  required bool allowNonexistent,
  required String target,
}) {
  final existence = allowNonexistent
      ? 'Nonexistent targets are permitted by this invocation.'
      : 'The target was required to exist at inspection time.';
  final type = switch (target) {
    'file' => 'A file target was required.',
    'directory' => 'A directory target was required.',
    _ => 'No target type is required.',
  };
  return HelpMenu(
    title: 'PathInput — Review',
    warnings: const [
      'Nothing was created, opened, or changed; existence and type are a snapshot rather than permission, so later filesystem operations can still fail.',
    ],
    restrictions: [existence, type],
    shortcuts: const [
      HelpEntry('Enter', 'Accept reviewed candidate'),
      HelpEntry('Escape', 'Dismiss help or return to path entry'),
      HelpEntry('F1', 'Open help'),
      HelpEntry('Ctrl+C', 'Interrupt'),
    ],
    commands: linear ? standardLinearCommands : const [],
    commandNote: linear
        ? r'/help is cleared instead of accepted; enter \/help for that literal path.'
        : null,
    notes: [
      'Candidate: ${DisplayText.from(candidate).value} (resolved from the captured base).',
    ],
  ).render();
}

/// Computes semantic completion candidates without changing editing behavior.
///
/// Hidden filesystem entries participate only when the final path fragment is
/// explicitly dot-led, matching conservative hidden-entry completion rules.
/// The migrated interaction preserves the legacy editing contract: candidates
/// are exposed in typed projections but are not inserted into the draft.
Future<List<FilesystemCompletionCandidate>> _pathCompletions(
  String draft,
  String base,
) async {
  if (draft.contains('\x00') || draft.contains('\r') || draft.contains('\n')) {
    return const [];
  }
  final slash = draft.lastIndexOf(RegExp(r'[\\/]'));
  final prefix = slash < 0 ? draft : draft.substring(slash + 1);
  final directoryText = slash < 0 ? '' : draft.substring(0, slash + 1);
  final directory = slash < 0
      ? base
      : path.isAbsolute(directoryText)
      ? directoryText
      : '$base${path.separator}$directoryText';
  try {
    final listed = await Directory(directory).list(followLinks: false).toList();
    final result = <FilesystemCompletionCandidate>[];
    for (final entity in listed) {
      final name = path.basename(entity.path);
      if (!name.startsWith(prefix)) continue;
      final hidden =
          name.startsWith('.') ||
          ((_windowsAttributes(entity.path) ?? 0) & 0x2) != 0;
      if (hidden && !prefix.startsWith('.')) continue;
      final type = await FileSystemEntity.type(entity.path, followLinks: false);
      final kind = type == FileSystemEntityType.directory
          ? 'directory'
          : type == FileSystemEntityType.file
          ? 'file'
          : type == FileSystemEntityType.link
          ? 'link'
          : 'path';
      result.add(
        FilesystemCompletionCandidate(
          text: name,
          completion: '$directoryText$name',
          kind: kind,
        ),
      );
    }
    result.sort((a, b) => a.text.compareTo(b.text));
    return List.unmodifiable(result);
  } on FileSystemException {
    return const [];
  }
}

List<FilesystemCompletionCandidate> _actionCompletions(
  String draft,
  Iterable<String> actions,
) => List.unmodifiable([
  for (final action in actions.where((action) => action.startsWith(draft)))
    FilesystemCompletionCandidate(
      text: action,
      completion: action,
      kind: 'action',
    ),
]);

FilesystemEditorProjection _editorProjection(
  _FilesystemEntry entry, {
  bool visible = true,
}) => FilesystemEditorProjection(
  editable: entry.region,
  caret: entry.caret,
  length: entry.chars.length,
  containsPaste: entry.containsPaste,
  visible: visible,
);

List<DisplayText> _helpLines(String text) => [
  for (final line in text.split('\n')) DisplayText.from(line),
];

/// Immutable PathInput configuration; each invocation creates its own state.
final class ProjectionPathInput {
  ProjectionPathInput(
    this.label, {
    this.base,
    this.initialValue = '',
    this.allowNonexistent = false,
    this.target = 'any',
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (!const {'any', 'file', 'directory'}.contains(target)) {
      throw ArgumentError.value(target, 'target');
    }
    if (base != null &&
        (!path.isAbsolute(base!) ||
            (Platform.isWindows &&
                !RegExp(r'^(?:[a-zA-Z]:[\\/]|[\\/]{2}[^\\/]+[\\/][^\\/]+)')
                    .hasMatch(base!)))) {
      throw ArgumentError.value(base, 'base', 'Must be absolute');
    }
  }

  final String label;
  final String? base;
  final String initialValue;
  final bool allowNonexistent;
  final String target;
  final List<String> supplementaryHelp;

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final capturedBase = base ?? Directory.current.path;
    var draft = initialValue;
    var stage = FilesystemProjectionStage.entry;
    var reviewCandidate = '';
    var entry = _FilesystemEntry(draft, linear: linear);
    var helpVisible = false;

    String helpText() => stage == FilesystemProjectionStage.entry
        ? _pathEntryHelp(
            linear: linear,
            allowNonexistent: allowNonexistent,
            target: target,
            base: capturedBase,
          )
        : _pathReviewHelp(
            linear: linear,
            candidate: reviewCandidate,
            allowNonexistent: allowNonexistent,
            target: target,
          );

    Future<void> emit({
      List<FilesystemPresentationNotice> notices = const [],
      String? validation,
      bool validationIsNotice = false,
      String? transcriptHelp,
      FilesystemSubmission? submission,
      bool editorVisible = true,
    }) async {
      final completions = stage == FilesystemProjectionStage.entry
          ? await _pathCompletions(entry.text, capturedBase)
          : const <FilesystemCompletionCandidate>[];
      surface.present(
        FilesystemProjection(
          label: DisplayText.from(label),
          kind: FilesystemProjectionKind.pathInput,
          stage: stage,
          target: target,
          base: capturedBase,
          allowNonexistent: allowNonexistent,
          editor: _editorProjection(entry, visible: editorVisible),
          completionCandidates: completions,
          notices: notices,
          validation: validation == null ? null : DisplayText.from(validation),
          validationIsNotice: validationIsNotice,
          help: helpVisible ? _helpLines(helpText()) : null,
          helpActive: helpVisible,
          transcriptHelp: transcriptHelp == null
              ? null
              : _helpLines(transcriptHelp),
          submission: submission,
        ),
      );
    }

    await emit();
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<String>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<String>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          await emit();
          continue;
        }
        if (stage == FilesystemProjectionStage.review) {
          // Escape is the way back: review returns to path entry with the
          // draft restored; cancellation remains one more Escape away in
          // the entry stage.
          stage = FilesystemProjectionStage.entry;
          helpVisible = false;
          entry = _FilesystemEntry(draft, linear: linear);
          await emit();
          continue;
        }
        return Cancelled<String>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          await emit();
        }
        continue;
      }
      if (helpVisible) continue;

      final edit = _applyEditingEvent(event, entry);
      if (edit.kind == 'edited' || edit.kind == 'ignored') {
        await emit(
          validation: edit.rejection,
          validationIsNotice: edit.rejection != null,
        );
        continue;
      }
      if (edit.kind != 'submit') continue;

      final submitted = entry.submitted(linear: linear);
      if (linear && !entry.containsPaste && entry.synthetic < 0) {
        if (entry.text == '/help') {
          final text = helpText();
          entry.reset('', linear: linear);
          await emit(transcriptHelp: text);
          await emit();
          continue;
        }
        if (entry.text == '/cancel') return Cancelled<String>();
      }

      if (stage == FilesystemProjectionStage.entry) {
        draft = submitted.text;
        final valid = _pathInputValid(draft);
        final candidate = valid ? _pathCandidate(draft, capturedBase) : null;
        final error = await _pathError(
          candidate,
          allowNonexistent: allowNonexistent,
          target: target,
        );
        final submission = FilesystemSubmission(
          stage: stage,
          entry: submitted.text,
          candidate: candidate,
          isLiteral: submitted.literal,
          containsPaste: submitted.containsPaste,
          accepted: false,
        );
        if (error != null) {
          entry.reset(draft, linear: linear);
          await emit(
            validation:
                'Base: $capturedBase. Candidate: ${candidate ?? draft}. $error',
            submission: submission,
          );
          continue;
        }
        reviewCandidate = candidate!;
        stage = FilesystemProjectionStage.review;
        helpVisible = false;
        entry = _FilesystemEntry('', linear: linear);
        await emit(
          notices: [
            FilesystemPresentationNotice(
              'Base: $capturedBase. Resolved candidate: $reviewCandidate. Enter to accept; Escape returns to correct the path.',
              kind: FilesystemNoticeKind.accent,
              closes: true,
            ),
          ],
          submission: submission,
        );
        continue;
      }

      final submission = FilesystemSubmission(
        stage: stage,
        entry: submitted.text,
        candidate: reviewCandidate,
        isLiteral: submitted.literal,
        containsPaste: submitted.containsPaste,
        accepted: submitted.text.isEmpty,
      );
      if (submitted.text.isEmpty) {
        await emit(submission: submission, editorVisible: false);
        return Accepted<String>(reviewCandidate);
      }
      entry.reset('', linear: linear);
      await emit(
        validation:
            'Enter accepts the review; Escape returns to correct the path.',
        submission: submission,
      );
    }
  }
}

final class _BrowserEntry {
  _BrowserEntry(this.path, this.type, this.stat);

  final String path;
  final FileSystemEntityType type;
  final FileStat stat;

  bool get isCurrent {
    try {
      final current = Link(path).statSync();
      final attributes = _windowsAttributes(path);
      final linked =
          FileSystemEntity.typeSync(path, followLinks: false) ==
              FileSystemEntityType.link ||
          (attributes != null && attributes & 0x400 != 0);
      final currentType = linked ? FileSystemEntityType.link : current.type;
      return currentType == type &&
          current.type == stat.type &&
          current.mode == stat.mode &&
          current.size == stat.size &&
          current.changed == stat.changed &&
          current.modified == stat.modified;
    } on FileSystemException {
      return false;
    }
  }
}

final class _BrowserListing {
  _BrowserListing(this.entries, this.error);

  final List<_BrowserEntry> entries;
  final String? error;
}

void _validatePickerConfig(String label, String? base, String target) {
  if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
    throw ArgumentError.value(label, 'label');
  }
  if (!const {'file', 'directory'}.contains(target)) {
    throw ArgumentError.value(target, 'target');
  }
  if (base != null &&
      (!path.isAbsolute(base) ||
          (Platform.isWindows &&
              !RegExp(r'^(?:[a-zA-Z]:[\\/]|[\\/]{2}[^\\/]+[\\/][^\\/]+)')
                  .hasMatch(base)))) {
    throw ArgumentError.value(base, 'base', 'Must be absolute');
  }
}

/// Immutable FilePicker/DirectoryPicker configuration.
///
/// The picker is a cursor-driven browser: rich interaction navigates the
/// listing with arrow keys and activates the focused entry, while linear
/// interaction types entry references and slash commands into the entry line.
/// Literal path entry no longer exists inside the browser; PathInput owns
/// literal native paths.
final class ProjectionFilesystemPicker {
  ProjectionFilesystemPicker(
    this.label, {
    this.base,
    required this.target,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _validatePickerConfig(label, base, target);
  }

  final String label;
  final String? base;
  final String target;
  final List<String> supplementaryHelp;

  String get component =>
      target == 'directory' ? 'DirectoryPicker' : 'FilePicker';

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    final result = await _FilesystemBrowser(
      label: label,
      base: base,
      target: target,
      multi: false,
      supplementaryHelp: supplementaryHelp,
    ).run(surface);
    if (result is Accepted<List<String>>) {
      return Accepted(result.value.single);
    }
    if (result is Cancelled<List<String>>) return Cancelled();
    if (result is Interrupted<List<String>>) return Interrupted();
    if (result is InputEnded<List<String>>) return InputEnded();
    return Unavailable((result as Unavailable<List<String>>).reason);
  }
}

/// Immutable filesPicker configuration: multi-select file browsing.
///
/// Space toggles the focused file, toggled paths accumulate across
/// directories in selection order, and Enter submits the whole selection to
/// one review before the paths are returned.
final class ProjectionFilesPicker {
  ProjectionFilesPicker(
    this.label, {
    this.base,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    _validatePickerConfig(label, base, 'file');
  }

  final String label;
  final String? base;
  final List<String> supplementaryHelp;

  Future<PromptResult<List<String>>> prompt(PromptSurface surface) =>
      _FilesystemBrowser(
        label: label,
        base: base,
        target: 'file',
        multi: true,
        supplementaryHelp: supplementaryHelp,
      ).run(surface);
}

/// The shared cursor-driven filesystem browser behind FilePicker,
/// DirectoryPicker and FilesPicker.
final class _FilesystemBrowser {
  _FilesystemBrowser({
    required this.label,
    required this.base,
    required this.target,
    required this.multi,
    required this.supplementaryHelp,
  });

  final String label;
  final String? base;
  final String target;
  final bool multi;
  final List<String> supplementaryHelp;

  static const _pageSize = 10;

  String get component => multi
      ? 'FilesPicker'
      : target == 'directory'
      ? 'DirectoryPicker'
      : 'FilePicker';

  FilesystemProjectionKind get kind => multi
      ? FilesystemProjectionKind.filesPicker
      : target == 'directory'
      ? FilesystemProjectionKind.directoryPicker
      : FilesystemProjectionKind.filePicker;

  Future<_BrowserListing> _list(String current, bool showHidden) async {
    final entries = <_BrowserEntry>[];
    try {
      final listed = await Directory(current).list(followLinks: false).toList();
      listed.sort((a, b) => a.path.compareTo(b.path));
      for (final entity in listed) {
        final attributes = _windowsAttributes(entity.path);
        final hidden =
            path.basename(entity.path).startsWith('.') ||
            (attributes != null && attributes & 0x2 != 0);
        if (!showHidden && hidden) continue;
        final stat = await Link(entity.path).stat();
        final linked =
            await FileSystemEntity.type(entity.path, followLinks: false) ==
                FileSystemEntityType.link ||
            (attributes != null && attributes & 0x400 != 0);
        entries.add(
          _BrowserEntry(
            entity.path,
            linked ? FileSystemEntityType.link : stat.type,
            stat,
          ),
        );
      }
      return _BrowserListing(entries, null);
    } on FileSystemException catch (error) {
      return _BrowserListing(
        entries,
        'Cannot list $current: ${error.message}. Context retained; use /parent or /refresh.',
      );
    }
  }

  String _browseHelp({
    required bool linear,
    required String current,
    required bool showHidden,
    required int entries,
  }) {
    final wanted = multi
        ? 'any number of existing files'
        : target == 'file'
        ? 'one existing file'
        : 'one existing directory';
    final activation = multi
        ? 'Enter reviews the current selection (empty reviews empty); Space toggles the focused file; directories cannot be selected.'
        : target == 'file'
        ? 'Enter reviews the focused file.'
        : 'Enter never chooses a directory row; descend into the wanted directory and run /select to review it.';
    return HelpMenu(
      title: '$component — Browsing $current',
      warnings: const [
        'Nothing is created, opened for reading, or changed; selection is re-inspected at acceptance, so later operations can still fail.',
        'Base is not a sandbox; parent traversal can leave it.',
        'Links are never followed implicitly: /links approves one open of a linked directory (cycles or unresolvable links keep the current directory).',
        'Entry references are listing-local: a replaced entry is reported as stale and the listing is refreshed.',
      ],
      restrictions: [activation],
      shortcuts: linear
          ? const [
              HelpEntry('Escape', 'Cancel prompt'),
              HelpEntry('Ctrl+C', 'Interrupt'),
            ]
          : [
              const HelpEntry('Up/Down', 'Move focus'),
              const HelpEntry('Right', 'Open focused directory'),
              const HelpEntry('Left', 'Move to parent directory'),
              if (multi) const HelpEntry('Space', 'Toggle focused file'),
              HelpEntry(
                'Enter',
                multi
                    ? 'Review current selection'
                    : target == 'file'
                    ? 'Review focused file'
                    : 'Open focused directory',
              ),
              const HelpEntry('Home/End', 'Jump to first / last entry'),
              const HelpEntry('PageUp/PageDown', 'Move one page'),
              const HelpEntry('Type name', 'Jump to next matching entry'),
              const HelpEntry('/', 'Open command line'),
              const HelpEntry('F1', 'Open help'),
              const HelpEntry(
                'Escape',
                'Dismiss help, close command line, or cancel',
              ),
              const HelpEntry('Ctrl+C', 'Interrupt'),
            ],
      commandsHeading: linear ? 'Commands' : 'Commands (via /)',
      commands: [
        const HelpEntry('/parent', 'Move to parent directory'),
        const HelpEntry('/refresh', 'Relist current directory'),
        const HelpEntry('/hidden', 'Toggle hidden entries'),
        HelpEntry(
          linear ? '/links N' : '/links',
          'Approve one open of a linked directory',
        ),
        if (!linear || (target == 'directory' && !multi))
          const HelpEntry('/select', 'Review current directory'),
        const HelpEntry('/next, /previous', 'Page forward / backward'),
        if (linear) ...standardLinearCommands,
      ],
      commandNote: linear
          ? 'Quote a literal leading backslash with another backslash, and double both leading backslashes of a UNC pair. Identified paste is literal; unframed paste cannot be distinguished from typing.'
          : null,
      format: [
        'Returns $wanted.',
        if (linear)
          'Type an entry number and press Enter to ${multi ? 'toggle a file or open a directory' : 'review a file or open a directory'}.',
      ],
      notes: [
        'Listing shows $entries entries; hidden entries are ${showHidden ? 'shown' : 'hidden'}.',
      ],
    ).render();
  }

  String _reviewHelp({required bool linear, required List<String> candidates}) {
    final what = multi
        ? '${candidates.length} selected file${candidates.length == 1 ? '' : 's'}'
        : candidates.isEmpty
        ? 'the candidate'
        : 'the candidate ${DisplayText.from(candidates.first).value}';
    return HelpMenu(
      title: '$component — Review',
      warnings: const [
        'Nothing was created, opened for reading, or changed; the result is a snapshot rather than permission, so later operations can still fail.',
      ],
      restrictions: [
        '$what ${multi ? 'are' : 'is'} returned only when every path is still an existing ${!multi && target == 'directory' ? 'directory' : 'file'} at acceptance.',
      ],
      shortcuts: const [
        HelpEntry('Enter', 'Accept reviewed selection'),
        HelpEntry('Escape', 'Dismiss help or return to listing'),
        HelpEntry('F1', 'Open help'),
        HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      commands: linear ? standardLinearCommands : const [],
      commandNote: linear ? '/help is cleared instead of accepted.' : null,
    ).render();
  }

  Future<PromptResult<List<String>>> run(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    var current = base ?? Directory.current.path;
    var showHidden = false;
    var stage = FilesystemProjectionStage.browse;
    var listing = await _list(current, showHidden);
    var focus = listing.entries.isEmpty ? -1 : 0;
    var page = 0;
    final selected = <String>[];
    var reviewCandidates = <String>[];
    var helpVisible = false;
    var typeAhead = '';
    var browseEntry = _FilesystemEntry('', linear: linear);
    var reviewEntry = _FilesystemEntry('', linear: linear);
    _FilesystemEntry? commandLine;

    String helpText() => switch (stage) {
      FilesystemProjectionStage.browse => _browseHelp(
        linear: linear,
        current: current,
        showHidden: showHidden,
        entries: listing.entries.length,
      ),
      _ => _reviewHelp(linear: linear, candidates: reviewCandidates),
    };

    List<FilesystemBrowsingEntry> projectionEntries() => [
      for (var index = 0; index < listing.entries.length; index++)
        FilesystemBrowsingEntry(
          reference: index + 1,
          path: listing.entries[index].path,
          name: path.basename(listing.entries[index].path),
          type: listing.entries[index].type == FileSystemEntityType.file
              ? 'file'
              : listing.entries[index].type == FileSystemEntityType.directory
              ? 'directory'
              : 'link',
          hidden:
              path.basename(listing.entries[index].path).startsWith('.') ||
              ((_windowsAttributes(listing.entries[index].path) ?? 0) & 0x2) !=
                  0,
        ),
    ];

    List<String> commands() => [
      '/parent',
      '/refresh',
      '/hidden',
      '/links',
      if (target == 'directory' && !multi) '/select',
      '/next',
      '/previous',
    ];

    Future<void> emit({
      bool redrawBrowsing = false,
      List<FilesystemPresentationNotice> notices = const [],
      String? validation,
      bool validationIsNotice = false,
      String? transcriptHelp,
      FilesystemSubmission? submission,
      bool editorVisible = true,
      bool includeEditor = true,
    }) async {
      final inReview = stage == FilesystemProjectionStage.review;
      final entry = inReview
          ? reviewEntry
          : linear
          ? browseEntry
          : commandLine;
      final completions = linear && !inReview
          ? _actionCompletions(browseEntry.text, commands())
          : const <FilesystemCompletionCandidate>[];
      surface.present(
        FilesystemProjection(
          label: DisplayText.from(label),
          kind: kind,
          stage: stage,
          target: target,
          base: base ?? Directory.current.path,
          currentDirectory: current,
          showHidden: showHidden,
          entries: projectionEntries(),
          listingError: listing.error,
          redrawBrowsing: redrawBrowsing,
          focusReference: focus < 0 ? 0 : focus + 1,
          selectedPaths: List.unmodifiable(selected),
          page: page,
          pageSize: _pageSize,
          typeAheadPrefix: typeAhead,
          editor: includeEditor && entry != null
              ? _editorProjection(entry, visible: editorVisible)
              : null,
          completionCandidates: completions,
          notices: notices,
          validation: validation == null ? null : DisplayText.from(validation),
          validationIsNotice: validationIsNotice,
          help: helpVisible ? _helpLines(helpText()) : null,
          helpActive: helpVisible,
          transcriptHelp: transcriptHelp == null
              ? null
              : _helpLines(transcriptHelp),
          submission: submission,
        ),
      );
    }

    Future<void> relist() async {
      listing = await _list(current, showHidden);
      focus = listing.entries.isEmpty ? -1 : 0;
      page = 0;
    }

    Future<void> notice(
      String text, {
      FilesystemNoticeKind kind = FilesystemNoticeKind.warning,
      bool closes = true,
    }) => emit(
      notices: [FilesystemPresentationNotice(text, kind: kind, closes: closes)],
      includeEditor: false,
    );

    /// Descends into [entry], applying the link-approval and cycle rules.
    ///
    /// Returns whether the current directory changed.
    Future<bool> descend(_BrowserEntry entry, {required bool approved}) async {
      final linked = entry.type == FileSystemEntityType.link;
      if (linked && !approved) {
        await notice(
          'Cannot open linked directory ${entry.path} without explicit approval; focus it and run /links.',
        );
        return false;
      }
      if (!linked && approved) {
        await notice('Link approval only applies to links.');
        return false;
      }
      if (await FileSystemEntity.type(entry.path) !=
          FileSystemEntityType.directory) {
        await notice('Cannot open ${entry.path}: not an accessible directory.');
        return false;
      }
      try {
        final resolved = await Directory(entry.path).resolveSymbolicLinks();
        var ancestor = await Directory(current).resolveSymbolicLinks();
        var cycle = false;
        while (true) {
          if (ancestor == resolved) {
            cycle = true;
            break;
          }
          final parent = path.dirname(ancestor);
          if (parent == ancestor) break;
          ancestor = parent;
        }
        if (cycle) {
          await notice(
            'Cannot open ${entry.path}: linked-directory cycle to $resolved; current directory retained.',
          );
          return false;
        }
        if (linked) {
          await emit(
            notices: [
              FilesystemPresentationNotice(
                'Linked traversal approved for this open: ${entry.path}.',
                kind: FilesystemNoticeKind.accent,
              ),
            ],
            includeEditor: false,
          );
        }
        current = entry.path;
        await relist();
        typeAhead = '';
        return true;
      } on FileSystemException catch (error) {
        await notice(
          'Cannot resolve linked directory ${entry.path}: ${error.message}; current directory retained.',
        );
        return false;
      }
    }

    Future<void> goParent() async {
      current = path.dirname(current);
      typeAhead = '';
      await relist();
    }

    void toggle(String candidate) {
      if (selected.contains(candidate)) {
        selected.remove(candidate);
      } else {
        selected.add(candidate);
      }
    }

    Future<void> startReview(List<String> candidates) async {
      reviewCandidates = List.of(candidates);
      stage = FilesystemProjectionStage.review;
      helpVisible = false;
      typeAhead = '';
      reviewEntry = _FilesystemEntry('', linear: linear);
      final listing = multi && candidates.isNotEmpty
          ? '\n${[for (var index = 0; index < candidates.length; index++) '  ${index + 1}. ${candidates[index]}'].join('\n')}'
          : '';
      await emit(
        notices: [
          FilesystemPresentationNotice(
            multi
                ? 'Review ${candidates.length} selected file${candidates.length == 1 ? '' : 's'}.$listing Enter to accept; Escape returns to the listing.'
                : 'Choose ${candidates.first}. Enter to accept; Escape returns to the listing.',
            kind: FilesystemNoticeKind.accent,
            closes: true,
          ),
        ],
      );
    }

    /// Activates one listing reference: directories descend, links demand
    /// approval, files are reviewed (single) or toggled (multi).
    Future<void> activate(int reference) async {
      if (reference < 1 || reference > listing.entries.length) {
        await notice('Invalid entry reference; listing retained.');
        return;
      }
      final entry = listing.entries[reference - 1];
      if (!entry.isCurrent) {
        await notice(
          'Entry reference $reference is stale; refreshing instead of targeting a replacement.',
        );
        await relist();
        return;
      }
      if (entry.type == FileSystemEntityType.link) {
        await notice(
          'Linked entries are never followed implicitly; run /links${linear ? ' $reference' : ''} to approve this one open.',
        );
        return;
      }
      if (entry.type == FileSystemEntityType.directory) {
        await descend(entry, approved: false);
        return;
      }
      if (multi) {
        toggle(entry.path);
        return;
      }
      if (target == 'directory') {
        await notice(
          'Cannot choose ${entry.path}: target must be a directory.',
        );
        return;
      }
      await startReview([entry.path]);
    }

    /// Runs one slash command shared by the rich command line and the linear
    /// entry. [raw] is the full command spelling including the leading slash.
    Future<void> runCommand(String raw) async {
      final body = raw.startsWith('/') ? raw.substring(1) : raw;
      final parts = body.trim().split(RegExp(r'\s+'));
      final name = parts.first.toLowerCase();
      switch (name) {
        case 'parent':
          await goParent();
        case 'refresh':
          await relist();
        case 'hidden':
          showHidden = !showHidden;
          await relist();
        case 'next':
          if ((page + 1) * _pageSize < listing.entries.length) page++;
        case 'previous':
          if (page > 0) page--;
        case 'links':
          var reference = parts.length > 1 ? int.tryParse(parts[1]) : null;
          if (reference == null && !linear && focus >= 0) {
            reference = focus + 1;
          }
          if (reference == null) {
            await notice(
              linear
                  ? 'An entry reference is required: /links N.'
                  : 'No entry is focused; use /links N or focus a link first.',
            );
            return;
          }
          if (reference < 1 || reference > listing.entries.length) {
            await notice('Invalid entry reference; listing retained.');
            return;
          }
          final entry = listing.entries[reference - 1];
          if (!entry.isCurrent) {
            await notice(
              'Entry reference $reference is stale; refreshing instead of targeting a replacement.',
            );
            await relist();
            return;
          }
          await descend(entry, approved: true);
        case 'select':
          if (multi || target != 'directory') {
            await notice('Unknown command: $raw.');
            return;
          }
          await startReview([current]);
        default:
          await notice('Unknown command: $raw.');
      }
    }

    void jumpTypeAhead() {
      if (typeAhead.isEmpty || listing.entries.isEmpty) return;
      final lower = typeAhead.toLowerCase();
      final count = listing.entries.length;
      for (var offset = 1; offset <= count; offset++) {
        final index = (focus + offset) % count;
        if (path
            .basename(listing.entries[index].path)
            .toLowerCase()
            .startsWith(lower)) {
          focus = index;
          return;
        }
      }
    }

    /// Handles one review-stage editing event. Returns a result when the
    /// workflow finishes.
    Future<PromptResult<List<String>>?> handleReview(
      PromptInputEvent event,
    ) async {
      final edit = _applyEditingEvent(event, reviewEntry);
      if (edit.kind == 'edited' || edit.kind == 'ignored') {
        await emit(
          validation: edit.rejection,
          validationIsNotice: edit.rejection != null,
        );
        return null;
      }
      if (edit.kind != 'submit') return null;
      final submitted = reviewEntry.submitted(linear: linear);
      if (linear && !reviewEntry.containsPaste && reviewEntry.synthetic < 0) {
        if (reviewEntry.text == '/help') {
          final text = helpText();
          reviewEntry.reset('', linear: linear);
          await emit(transcriptHelp: text);
          await emit();
          return null;
        }
        if (reviewEntry.text == '/cancel') return Cancelled();
      }
      final submission = FilesystemSubmission(
        stage: stage,
        entry: submitted.text,
        candidate: multi || reviewCandidates.isEmpty
            ? null
            : reviewCandidates.first,
        candidates: List.unmodifiable(reviewCandidates),
        isLiteral: submitted.literal,
        containsPaste: submitted.containsPaste,
        accepted: submitted.text.isEmpty,
      );
      if (submitted.text.isEmpty) {
        final failures = <String>[];
        for (final candidate in reviewCandidates) {
          final error = await _pathError(
            candidate,
            allowNonexistent: false,
            target: target,
          );
          if (error != null) failures.add('$candidate: $error');
        }
        if (failures.isEmpty) {
          await emit(submission: submission, editorVisible: false);
          return Accepted<List<String>>(List.unmodifiable(reviewCandidates));
        }
        await emit(
          notices: [
            FilesystemPresentationNotice(
              multi
                  ? 'Cannot accept the selection: ${failures.join('; ')}. Returning to the listing.'
                  : 'Cannot choose ${reviewCandidates.first}: ${failures.first.substring(failures.first.indexOf(': ') + 2)}',
              kind: FilesystemNoticeKind.warning,
              closes: true,
            ),
          ],
          submission: submission,
          includeEditor: false,
        );
        stage = FilesystemProjectionStage.browse;
        reviewEntry = _FilesystemEntry('', linear: linear);
        await relist();
        await emit(redrawBrowsing: true);
        return null;
      }
      reviewEntry.reset('', linear: linear);
      await emit(
        validation: 'Enter accepts the review; Escape returns to the listing.',
        submission: submission,
      );
      return null;
    }

    /// Handles one rich browse-stage event: navigation keys, activation,
    /// the slash command line, toggles and type-ahead.
    Future<PromptResult<List<String>>?> handleRichBrowse(
      PromptInputEvent event,
    ) async {
      if (commandLine != null) {
        final edit = _applyEditingEvent(event, commandLine!);
        if (edit.kind == 'edited' || edit.kind == 'ignored') {
          await emit(redrawBrowsing: true);
          return null;
        }
        if (edit.kind != 'submit') return null;
        final command = commandLine!.text;
        commandLine = null;
        final submission = FilesystemSubmission(
          stage: stage,
          entry: command,
          isLiteral: false,
          containsPaste: commandLine?.containsPaste ?? false,
          accepted: false,
        );
        await emit(submission: submission, includeEditor: false);
        await runCommand(command);
        typeAhead = '';
        await emit(redrawBrowsing: true);
        return null;
      }

      if (event is PromptKeyEvent) {
        typeAhead = '';
        switch (event.key) {
          case PromptSurfaceKey.arrowUp:
            if (focus > 0) focus--;
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.arrowDown:
            if (focus >= 0 && focus < listing.entries.length - 1) focus++;
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.pageUp:
            if (focus > 0) {
              focus = focus - _pageSize < 0 ? 0 : focus - _pageSize;
            }
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.pageDown:
            if (focus >= 0 && focus < listing.entries.length - 1) {
              focus = focus + _pageSize >= listing.entries.length
                  ? listing.entries.length - 1
                  : focus + _pageSize;
            }
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.home:
            if (listing.entries.isNotEmpty) focus = 0;
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.end:
            if (listing.entries.isNotEmpty) focus = listing.entries.length - 1;
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.arrowLeft:
            await goParent();
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.arrowRight:
            if (focus >= 0) {
              final entry = listing.entries[focus];
              if (!entry.isCurrent) {
                await notice(
                  'Entry reference ${focus + 1} is stale; refreshing instead of targeting a replacement.',
                );
                await relist();
              } else if (entry.type == FileSystemEntityType.directory ||
                  entry.type == FileSystemEntityType.link) {
                await descend(entry, approved: false);
              }
            }
            await emit(redrawBrowsing: true);
          case PromptSurfaceKey.enter:
            if (multi) {
              final submission = FilesystemSubmission(
                stage: stage,
                entry: '',
                candidates: List.unmodifiable(selected),
                isLiteral: false,
                containsPaste: false,
                accepted: false,
              );
              await emit(submission: submission, includeEditor: false);
              await startReview(List.of(selected));
            } else if (focus >= 0) {
              final submission = FilesystemSubmission(
                stage: stage,
                entry: '',
                isLiteral: false,
                containsPaste: false,
                accepted: false,
              );
              await emit(submission: submission, includeEditor: false);
              await activate(focus + 1);
              if (stage == FilesystemProjectionStage.browse) {
                await emit(redrawBrowsing: true);
              }
            }
          default:
            break;
        }
        return null;
      }

      if (event is PromptTextEvent && !event.paste) {
        final text = event.text;
        if (text == '/') {
          commandLine = _FilesystemEntry('/', linear: false);
          typeAhead = '';
          await emit(redrawBrowsing: true);
          return null;
        }
        if (multi && text == ' ') {
          if (focus >= 0) {
            final entry = listing.entries[focus];
            if (entry.type == FileSystemEntityType.file && entry.isCurrent) {
              toggle(entry.path);
            }
          }
          await emit(redrawBrowsing: true);
          return null;
        }
        if (text.runes.every((rune) => rune >= 32 && rune != 127)) {
          typeAhead += text;
          jumpTypeAhead();
          await emit(redrawBrowsing: true);
        }
      }
      return null;
    }

    /// Handles one linear browse-stage event: entry-line editing, numbered
    /// activation and slash commands.
    Future<PromptResult<List<String>>?> handleLinearBrowse(
      PromptInputEvent event,
    ) async {
      final edit = _applyEditingEvent(event, browseEntry);
      if (edit.kind == 'edited' || edit.kind == 'ignored') {
        await emit(
          validation: edit.rejection,
          validationIsNotice: edit.rejection != null,
        );
        return null;
      }
      if (edit.kind != 'submit') return null;
      final submitted = browseEntry.submitted(linear: linear);
      if (!browseEntry.containsPaste && browseEntry.synthetic < 0) {
        if (browseEntry.text == '/help') {
          final text = helpText();
          browseEntry.reset('', linear: linear);
          await emit(transcriptHelp: text);
          await emit();
          return null;
        }
        if (browseEntry.text == '/cancel') return Cancelled();
      }
      final text = submitted.text;
      final submission = FilesystemSubmission(
        stage: stage,
        entry: text,
        isLiteral: submitted.literal,
        containsPaste: submitted.containsPaste,
        accepted: false,
      );
      browseEntry.reset('', linear: linear);
      if (text.isEmpty) {
        if (!multi) {
          await emit(
            validation: 'Enter an entry reference or a command.',
            submission: submission,
          );
          return null;
        }
        await emit(submission: submission, includeEditor: false);
        await startReview(List.of(selected));
        return null;
      }
      if (RegExp(r'^[0-9]+$').hasMatch(text)) {
        await emit(submission: submission, includeEditor: false);
        await activate(int.parse(text));
        if (stage == FilesystemProjectionStage.browse) {
          await emit(redrawBrowsing: true);
        }
        return null;
      }
      if (text.startsWith('/')) {
        await emit(submission: submission, includeEditor: false);
        await runCommand(text);
        await emit(redrawBrowsing: true);
        return null;
      }
      await emit(
        validation:
            'Unknown action or reference; listing and context retained.',
        submission: submission,
      );
      return null;
    }

    // Initial browsing frame.
    await emit(redrawBrowsing: true);
    while (true) {
      final event = await surface.nextEvent();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded<List<String>>();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted<List<String>>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          await emit(redrawBrowsing: !linear);
          continue;
        }
        if (!linear && commandLine != null) {
          commandLine = null;
          typeAhead = '';
          await emit(redrawBrowsing: true);
          continue;
        }
        if (stage == FilesystemProjectionStage.review) {
          // Escape is the way back: review returns to the same listing
          // without accepting; cancellation remains one more Escape away in
          // the browsing stage.
          stage = FilesystemProjectionStage.browse;
          reviewEntry = _FilesystemEntry('', linear: linear);
          await relist();
          await emit(redrawBrowsing: true);
          continue;
        }
        return Cancelled<List<String>>();
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          await emit();
        }
        continue;
      }
      if (helpVisible) continue;

      final PromptResult<List<String>>? outcome;
      if (stage == FilesystemProjectionStage.review) {
        outcome = await handleReview(event);
      } else if (linear) {
        outcome = await handleLinearBrowse(event);
      } else {
        outcome = await handleRichBrowse(event);
      }
      if (outcome != null) return outcome;
    }
  }
}
