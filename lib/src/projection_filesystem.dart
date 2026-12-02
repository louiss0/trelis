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
  final controls = linear
      ? r'Enter submits the path for review; an empty line submits the current draft. Exact /help and /cancel are commands, and /help is cleared instead of being typed into the path; enter \/help or \/cancel for those literal paths, double a leading backslash to enter one, and enter three for a UNC pair. Identified paste is literal; unframed paste cannot be distinguished from typing.'
      : 'Enter submits the path for review. F1 opens this help; Escape dismisses help or cancels; Ctrl+C interrupts.';
  return 'Help: PathInput accepts one literal native path relative to $base. Entry is not evaluated by a shell, so there is no variable, tilde or glob expansion, no quote stripping, no link canonicalization and no working-directory change; .. segments are retained and a drive-relative Windows path such as C:name is rejected. $existence $type A path with an unusable name, an uninspectable target, or a parent that is not a directory is rejected rather than assumed absent. FilePicker and DirectoryPicker browse the filesystem instead, and opening a link there requires explicit per-open approval. Review shows the resolved candidate before it is returned. Nothing is created, opened or changed, and the result is a snapshot: later filesystem operations can still fail. $controls';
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
    'file' => 'a file target was required',
    'directory' => 'a directory target was required',
    _ => 'no target type is required',
  };
  final controls = linear
      ? r'Enter accepts the reviewed candidate; type edit and press Enter to return to path entry without accepting. Exact /help and /cancel are commands, and /help is cleared instead of being accepted; enter \/help for that literal path. Escape cancels; Ctrl+C interrupts.'
      : 'Enter accepts the reviewed candidate; type edit to return to path entry without accepting. F1 opens this help; Escape dismisses help or cancels; Ctrl+C interrupts.';
  return 'Help: PathInput review. The candidate ${DisplayText.from(candidate).value} was resolved from the captured base and is returned only after this review. $existence, $type, and nothing was opened, created or changed. Existence and type are a snapshot rather than permission, so a later filesystem operation can still fail. $controls';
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
          : _actionCompletions(entry.text, const ['edit']);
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
              'Base: $capturedBase. Resolved candidate: $reviewCandidate. Enter to accept, or type edit to correct.',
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
      if (submitted.text == 'edit') {
        stage = FilesystemProjectionStage.entry;
        helpVisible = false;
        entry = _FilesystemEntry(draft, linear: linear);
        await emit(submission: submission);
        continue;
      }
      entry.reset('', linear: linear);
      await emit(
        validation: 'Enter to accept, or type edit to correct.',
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

/// Immutable FilePicker/DirectoryPicker configuration.
final class ProjectionFilesystemPicker {
  ProjectionFilesystemPicker(
    this.label, {
    this.base,
    required this.target,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
    if (!const {'file', 'directory'}.contains(target)) {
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
  final String target;
  final List<String> supplementaryHelp;

  String get component =>
      target == 'directory' ? 'DirectoryPicker' : 'FilePicker';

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
        'Cannot list $current: ${error.message}. Context retained; use Parent, Path or Refresh.',
      );
    }
  }

  String _browseHelp({
    required bool linear,
    required String current,
    required bool showHidden,
    required int entries,
  }) {
    final wanted = target == 'file'
        ? 'one existing file'
        : 'one existing directory';
    final controls = linear
        ? r'Enter runs the typed action; exact /help and /cancel are commands, and /help is cleared instead of being run. Quote a literal leading backslash with another backslash, and double both leading backslashes of a UNC pair. Identified paste is literal; unframed paste cannot be distinguished from typing. Escape cancels; Ctrl+C interrupts.'
        : 'Enter runs the typed action. F1 opens this help; Escape dismisses help or cancels; Ctrl+C interrupts.';
    return 'Help: $component browses $current and returns $wanted. The listing shows $entries entries and hidden entries are ${showHidden ? 'shown' : 'hidden'}. Actions: open <n> enters a listed directory; choose <n> chooses a listed entry and shows it for review${target == 'directory' ? '; choose without a number reviews the current directory' : ''}; path enters one literal native path; parent moves to the containing directory; refresh relists and replaces the displayed references; hidden toggles hidden entries. An entry number identifies the displayed listing rather than a filesystem identity, so an entry replaced after it was listed is reported as stale and the listing is refreshed instead of targeting the replacement. Links are never followed implicitly: open <n> links approves exactly that one open, a linked cycle or an unresolvable link keeps the current directory, and link approval has no effect on a non-link entry. The base is not a sandbox, so parent and path can leave it. Nothing is created, opened for reading or changed, and the selection is re-inspected at review, so later filesystem operations can still fail. $controls';
  }

  String _literalPathHelp({required bool linear, required String current}) {
    final wanted = target == 'file'
        ? 'The target must be an existing file.'
        : 'The target must be an existing directory.';
    final controls = linear
        ? r'Enter submits the typed path for review; an empty line submits an empty path and is rejected. Exact /help and /cancel are commands, and /help is cleared instead of becoming the path; enter \/help for that literal path, quote a literal leading backslash with another backslash, and double both leading backslashes of a UNC pair. Identified paste is literal. Escape cancels; Ctrl+C interrupts.'
        : 'Enter submits the typed path for review. F1 opens this help; Escape dismisses help or cancels; Ctrl+C interrupts.';
    return 'Help: $component literal path. The path is literal and relative to $current, with no shell expansion, no quote stripping, no link canonicalization and no working-directory change; .. segments are retained and a drive-relative Windows path such as C:name is rejected. $wanted A path with an unusable name, an uninspectable target, or a parent that is not a directory is rejected rather than assumed absent. Review shows the resolved candidate before it is returned, this browser is not a sandbox, and a returned path is a snapshot: later filesystem operations can still fail. $controls';
  }

  String _reviewHelp({required bool linear, required String candidate}) {
    final wanted = target == 'file' ? 'that file' : 'that directory';
    final controls = linear
        ? r'Enter accepts the reviewed candidate; type edit and press Enter to return to the listing without accepting. Exact /help and /cancel are commands, and /help is cleared instead of being accepted. Escape cancels; Ctrl+C interrupts.'
        : 'Enter accepts the reviewed candidate; type edit to return to the listing without accepting. F1 opens this help; Escape dismisses help or cancels; Ctrl+C interrupts.';
    return 'Help: $component review. The candidate ${DisplayText.from(candidate).value} was re-inspected at review and is returned only when it is still $wanted. The listing is retained, so typing edit returns to the same directory context. Nothing was created, opened for reading or changed, and the result is a snapshot rather than permission, so later filesystem operations can still fail. $controls';
  }

  Future<PromptResult<String>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final kind = target == 'directory'
        ? FilesystemProjectionKind.directoryPicker
        : FilesystemProjectionKind.filePicker;
    var current = base ?? Directory.current.path;
    var showHidden = false;
    var stage = FilesystemProjectionStage.browse;
    var listing = await _list(current, showHidden);
    var entry = _FilesystemEntry('', linear: linear);
    var reviewCandidate = '';
    var helpVisible = false;

    String helpText() => switch (stage) {
      FilesystemProjectionStage.browse => _browseHelp(
        linear: linear,
        current: current,
        showHidden: showHidden,
        entries: listing.entries.length,
      ),
      FilesystemProjectionStage.literalPath => _literalPathHelp(
        linear: linear,
        current: current,
      ),
      _ => _reviewHelp(linear: linear, candidate: reviewCandidate),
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
      final completions = stage == FilesystemProjectionStage.browse
          ? _actionCompletions(entry.text.toLowerCase(), const [
              'open',
              'choose',
              'path',
              'parent',
              'refresh',
              'hidden',
            ])
          : stage == FilesystemProjectionStage.literalPath
          ? await _pathCompletions(entry.text, current)
          : _actionCompletions(entry.text, const ['edit']);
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
          editor: includeEditor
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

    Future<void> emitNotice(FilesystemPresentationNotice notice) =>
        emit(notices: [notice], includeEditor: false);

    Future<PromptResult<String>?> review(String candidate) async {
      final initialError = await _pathError(
        candidate,
        allowNonexistent: false,
        target: target,
      );
      if (initialError != null) {
        await emitNotice(
          FilesystemPresentationNotice(
            'Cannot choose $candidate: $initialError',
            kind: FilesystemNoticeKind.warning,
            closes: true,
          ),
        );
        return null;
      }
      reviewCandidate = candidate;
      stage = FilesystemProjectionStage.review;
      helpVisible = false;
      entry = _FilesystemEntry('', linear: linear);
      await emit(
        notices: [
          FilesystemPresentationNotice(
            'Choose $candidate. Enter to accept, or type edit to return.',
            kind: FilesystemNoticeKind.accent,
            closes: true,
          ),
        ],
      );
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
        final submission = FilesystemSubmission(
          stage: stage,
          entry: submitted.text,
          candidate: candidate,
          isLiteral: submitted.literal,
          containsPaste: submitted.containsPaste,
          accepted: submitted.text.isEmpty,
        );
        if (submitted.text.isEmpty) {
          final finalError = await _pathError(
            candidate,
            allowNonexistent: false,
            target: target,
          );
          if (finalError == null) {
            await emit(submission: submission, editorVisible: false);
            return Accepted<String>(candidate);
          }
          await emit(
            notices: [
              FilesystemPresentationNotice(
                'Cannot choose $candidate: $finalError',
                kind: FilesystemNoticeKind.warning,
                closes: true,
              ),
            ],
            submission: submission,
            includeEditor: false,
          );
          return null;
        }
        // Browser review returns to the retained listing for any non-empty
        // correction entry; only acceptance is distinguished in the legacy
        // workflow.
        await emit(submission: submission, includeEditor: false);
        return null;
      }
    }

    // Initial browsing frame and editor.
    await emit(redrawBrowsing: true);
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
      final submission = FilesystemSubmission(
        stage: stage,
        entry: submitted.text,
        isLiteral: submitted.literal,
        containsPaste: submitted.containsPaste,
        accepted: false,
      );
      var browseSubmissionRecorded = false;

      if (stage == FilesystemProjectionStage.literalPath) {
        final valid = _pathInputValid(submitted.text);
        final candidate = valid
            ? _pathCandidate(submitted.text, current)
            : null;
        final error = await _pathError(
          candidate,
          allowNonexistent: false,
          target: target,
        );
        if (error != null) {
          await emit(
            validation: 'Cannot choose $candidate: $error',
            submission: submission,
            includeEditor: false,
          );
        } else {
          // A valid literal-path submission enters the nested review workflow,
          // so it must be recorded before control leaves this stage. The
          // editorless projection carries metadata only and paints nothing.
          await emit(submission: submission, includeEditor: false);
          final result = await review(candidate!);
          if (result != null) return result;
        }
        stage = FilesystemProjectionStage.browse;
        helpVisible = false;
        entry = _FilesystemEntry('', linear: linear);
        listing = await _list(current, showHidden);
        await emit(redrawBrowsing: true);
        continue;
      }

      // Browse-stage action interpretation. Actions are ASCII-case-insensitive
      // in the legacy command workflow.
      final command = submitted.text.toLowerCase();
      if (command == 'parent') {
        current = path.dirname(current);
      } else if (command == 'refresh') {
        // Relisting below is the whole action.
      } else if (command == 'hidden') {
        showHidden = !showHidden;
      } else if (command == 'path') {
        stage = FilesystemProjectionStage.literalPath;
        helpVisible = false;
        entry = _FilesystemEntry('', linear: linear);
        await emit(
          notices: [
            FilesystemPresentationNotice(
              'Enter literal path:',
              kind: FilesystemNoticeKind.body,
            ),
          ],
          submission: submission,
        );
        continue;
      } else {
        final match = RegExp(r'^(open|choose)(?: ([0-9]+))?( links)?$')
            .firstMatch(command);
        if (match != null) {
          final reference = match[2] == null ? null : int.parse(match[2]!);
          if (reference == null) {
            if (match[1] == 'choose' && target == 'directory') {
              await emit(submission: submission, includeEditor: false);
              browseSubmissionRecorded = true;
              final result = await review(current);
              if (result != null) return result;
            } else {
              await emitNotice(
                FilesystemPresentationNotice(
                  'An entry reference is required.',
                  kind: FilesystemNoticeKind.warning,
                ),
              );
            }
          } else if (reference < 1 || reference > listing.entries.length) {
            await emitNotice(
              FilesystemPresentationNotice(
                'Invalid entry reference; listing retained.',
                kind: FilesystemNoticeKind.warning,
              ),
            );
          } else {
            final selected = listing.entries[reference - 1];
            if (!selected.isCurrent) {
              await emitNotice(
                FilesystemPresentationNotice(
                  'Entry reference $reference is stale; refreshing instead of targeting a replacement.',
                  kind: FilesystemNoticeKind.warning,
                ),
              );
            } else if (match[1] == 'open') {
              final linked = selected.type == FileSystemEntityType.link;
              if (linked && match[3] == null) {
                await emitNotice(
                  FilesystemPresentationNotice(
                    'Cannot open linked directory ${selected.path} without explicit opt-in; use open $reference links.',
                    kind: FilesystemNoticeKind.warning,
                  ),
                );
              } else if (!linked && match[3] != null) {
                await emitNotice(
                  FilesystemPresentationNotice(
                    'Link approval only applies to links.',
                    kind: FilesystemNoticeKind.warning,
                  ),
                );
              } else if (await FileSystemEntity.type(selected.path) !=
                  FileSystemEntityType.directory) {
                await emitNotice(
                  FilesystemPresentationNotice(
                    'Cannot open ${selected.path}: not an accessible directory.',
                    kind: FilesystemNoticeKind.warning,
                  ),
                );
              } else {
                try {
                  final resolved = await Directory(selected.path)
                      .resolveSymbolicLinks();
                  var ancestor = await Directory(current)
                      .resolveSymbolicLinks();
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
                    await emitNotice(
                      FilesystemPresentationNotice(
                        'Cannot open ${selected.path}: linked-directory cycle to $resolved; current directory retained.',
                        kind: FilesystemNoticeKind.warning,
                      ),
                    );
                  } else {
                    if (linked) {
                      await emitNotice(
                        FilesystemPresentationNotice(
                          'Linked traversal approved for this open: ${selected.path}.',
                          kind: FilesystemNoticeKind.accent,
                        ),
                      );
                    }
                    current = selected.path;
                  }
                } on FileSystemException catch (error) {
                  await emitNotice(
                    FilesystemPresentationNotice(
                      'Cannot resolve linked directory ${selected.path}: ${error.message}; current directory retained.',
                      kind: FilesystemNoticeKind.warning,
                    ),
                  );
                }
              }
            } else {
              if ((target == 'file' &&
                      selected.type != FileSystemEntityType.file) ||
                  (target == 'directory' &&
                      selected.type != FileSystemEntityType.directory)) {
                await emitNotice(
                  FilesystemPresentationNotice(
                    'Cannot choose ${selected.path}: target must be a $target.',
                    kind: FilesystemNoticeKind.warning,
                  ),
                );
              } else {
                await emit(submission: submission, includeEditor: false);
                browseSubmissionRecorded = true;
                final result = await review(selected.path);
                if (result != null) return result;
              }
            }
          }
        } else {
          await emitNotice(
            FilesystemPresentationNotice(
              'Unknown action; listing and context retained.',
              kind: FilesystemNoticeKind.warning,
              closes: true,
            ),
          );
        }
      }

      stage = FilesystemProjectionStage.browse;
      helpVisible = false;
      entry = _FilesystemEntry('', linear: linear);
      listing = await _list(current, showHidden);
      await emit(
        redrawBrowsing: true,
        submission: browseSubmissionRecorded ? null : submission,
      );
    }
  }
}
