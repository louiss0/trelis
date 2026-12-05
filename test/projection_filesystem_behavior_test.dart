import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';
import 'package:trelis/src/projection_filesystem.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
    this.beforeFirstEvent,
    this.onPresent,
  }) : events = List.of(events);

  final List<PromptInputEvent> events;
  final projections = <FilesystemProjection>[];
  final void Function()? beforeFirstEvent;
  final void Function(FilesystemProjection)? onPresent;
  var _firstEvent = true;

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (_firstEvent) {
      _firstEvent = false;
      beforeFirstEvent?.call();
    }
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    final filesystem = projection as FilesystemProjection;
    projections.add(filesystem);
    onPresent?.call(filesystem);
  }
}

Future<void> _directoryLink(String linked, String target) async {
  if (Platform.isWindows) {
    final result = await Process.run('cmd', [
      '/c',
      'mklink',
      '/J',
      linked,
      target,
    ]);
    if (result.exitCode != 0) {
      throw StateError('mklink failed: ${result.stdout} ${result.stderr}');
    }
  } else {
    await Link(linked).create(target);
  }
}

List<PromptInputEvent> _line(String text) => [
  for (final char in text.split('')) PromptTextEvent(char),
  const PromptKeyEvent(PromptSurfaceKey.enter),
];

void main() {
  group('supplemental internal prompt-surface evidence: projection filesystem behavior', () {
    test('path behavior emits immutable draft, completion, validation and submission facts', () async {
      final root = await Directory.systemTemp.createTemp('projection-path-');
      addTearDown(() => root.delete(recursive: true));
      await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
      await Directory(path.join(root.path, 'adir')).create();
      await File(path.join(root.path, '.hidden')).writeAsString('hidden');
      final surface = _FakeSurface([
        ..._line('missing'),
        for (var i = 0; i < 7; i++)
          const PromptKeyEvent(PromptSurfaceKey.backspace),
        ..._line('alpha.txt'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionPathInput(
        'Path',
        base: root.path,
      ).prompt(surface);

      expect(
        (result as Accepted<String>).value,
        path.join(root.path, 'alpha.txt'),
      );
      final initial = surface.projections.first;
      expect(initial.stage, FilesystemProjectionStage.entry);
      expect(initial.editor, isNotNull);
      expect(
        initial.completionCandidates.map((candidate) => candidate.text),
        containsAll(<String>['alpha.txt', 'adir']),
      );
      expect(
        initial.completionCandidates.map((candidate) => candidate.text),
        isNot(contains('.hidden')),
      );
      expect(
        surface.projections.any(
          (projection) =>
              projection.validation?.value.contains('Target must exist') ==
                  true &&
              projection.submission?.accepted == false,
        ),
        isTrue,
      );
      final accepted = surface.projections.last;
      expect(accepted.stage, FilesystemProjectionStage.review);
      expect(accepted.submission?.accepted, isTrue);
      expect(accepted.submission?.candidate, path.join(root.path, 'alpha.txt'));
      expect(accepted.completionCandidates, isNotNull);
    });

    test(
      'path input review Escape returns to entry and a second Escape cancels',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-path-escape-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
        // _line's Enter opens the review; the first Escape returns to
        // entry and the second cancels.
        final surface = _FakeSurface([
          ..._line('alpha.txt'),
          const PromptKeyEvent(PromptSurfaceKey.escape),
          const PromptKeyEvent(PromptSurfaceKey.escape),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionPathInput(
          'Path',
          base: root.path,
        ).prompt(surface);

        expect(result, isA<Cancelled<String>>());
        final reviewIndex = surface.projections.indexWhere(
          (projection) => projection.stage == FilesystemProjectionStage.review,
        );
        expect(reviewIndex, isNonNegative);
        // Escape returned to the entry stage before the prompt cancelled.
        expect(
          surface.projections
              .skip(reviewIndex + 1)
              .any(
                (projection) =>
                    projection.stage == FilesystemProjectionStage.entry,
              ),
          isTrue,
        );
      },
    );

    test(
      'dot-led completion exposes hidden paths without showing them by default',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-hidden-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, '.hidden')).writeAsString('hidden');
        await File(path.join(root.path, 'visible')).writeAsString('visible');
        final surface = _FakeSurface([
          const PromptTextEvent('.'),
          const PromptKeyEvent(PromptSurfaceKey.escape),
        ]);

        final result = await ProjectionPathInput(
          'Path',
          base: root.path,
          allowNonexistent: true,
        ).prompt(surface);

        expect(result, isA<Cancelled<String>>());
        expect(
          surface.projections.first.completionCandidates.map((c) => c.text),
          isNot(contains('.hidden')),
        );
        final dotted = surface.projections.lastWhere(
          (projection) => projection.stage == FilesystemProjectionStage.entry,
        );
        expect(
          dotted.completionCandidates.map((candidate) => candidate.text),
          contains('.hidden'),
        );
      },
    );

    test('picker projections carry browsing state, type facts, hidden toggle and review submission', () async {
      final root = await Directory.systemTemp.createTemp('projection-picker-');
      addTearDown(() => root.delete(recursive: true));
      await File(path.join(root.path, 'answer.txt')).writeAsString('data');
      await Directory(path.join(root.path, 'folder')).create();
      await File(path.join(root.path, '.hidden')).writeAsString('hidden');
      final surface = _FakeSurface([
        ..._line('/hidden'),
        ..._line('1'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionFilesystemPicker(
        'File',
        base: root.path,
        target: 'file',
      ).prompt(surface);

      expect(
        (result as Accepted<String>).value,
        path.join(root.path, '.hidden'),
      );
      final browsing = surface.projections.firstWhere(
        (projection) => projection.redrawBrowsing,
      );
      expect(browsing.stage, FilesystemProjectionStage.browse);
      expect(browsing.currentDirectory, root.path);
      expect(browsing.showHidden, isFalse);
      expect(browsing.entries.map((entry) => entry.type), contains('file'));
      expect(
        browsing.entries.map((entry) => entry.type),
        contains('directory'),
      );
      expect(
        browsing.completionCandidates.map((candidate) => candidate.text),
        containsAll(<String>[
          '/parent',
          '/refresh',
          '/hidden',
          '/links',
          '/next',
          '/previous',
        ]),
      );
      final shown = surface.projections.firstWhere(
        (projection) => projection.redrawBrowsing && projection.showHidden,
      );
      expect(shown.entries.map((entry) => entry.name), contains('.hidden'));
      expect(
        shown.entries.firstWhere((entry) => entry.name == '.hidden').hidden,
        isTrue,
      );
      expect(surface.projections.last.stage, FilesystemProjectionStage.review);
      expect(surface.projections.last.submission?.accepted, isTrue);
    });

    test(
      'file versus directory validation is behavior-owned and recoverable',
      () async {
        final root = await Directory.systemTemp.createTemp('projection-types-');
        addTearDown(() => root.delete(recursive: true));
        await Directory(path.join(root.path, 'folder')).create();
        await File(path.join(root.path, 'answer.txt')).writeAsString('data');
        final surface = _FakeSurface([
          ..._line('1'),
          ..._line('/select'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionFilesystemPicker(
          'Directory',
          base: root.path,
          target: 'directory',
        ).prompt(surface);

        expect((result as Accepted<String>).value, root.path);
        expect(
          surface.projections.any(
            (projection) => projection.notices.any(
              (notice) => notice.text.contains('target must be a directory'),
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'help, initial draft, cancellation, interruption and EOF remain distinct',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-outcomes-',
        );
        addTearDown(() => root.delete(recursive: true));
        final helpSurface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.help),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.escape),
        ]);
        expect(
          await ProjectionPathInput(
            'Path',
            base: root.path,
            initialValue: 'seed',
            allowNonexistent: true,
          ).prompt(helpSurface),
          isA<Cancelled<String>>(),
        );
        expect(helpSurface.projections.first.editor?.visible, isTrue);
        expect(
          helpSurface.projections.first.editor?.editable.beforeCaret.value,
          'seed',
        );
        expect(
          helpSurface.projections.any(
            (projection) =>
                projection.helpActive &&
                projection.help!
                    .map((line) => line.value)
                    .join('\n')
                    .contains('Help: PathInput'),
          ),
          isTrue,
        );
        expect(
          await ProjectionPathInput('Path', base: root.path).prompt(
            _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
          ),
          isA<Interrupted<String>>(),
        );
        expect(
          await ProjectionPathInput(
            'Path',
            base: root.path,
          ).prompt(_FakeSurface(const [])),
          isA<InputEnded<String>>(),
        );
      },
    );

    test(
      'stale references refresh instead of targeting replacements',
      () async {
        final root = await Directory.systemTemp.createTemp('projection-stale-');
        addTearDown(() => root.delete(recursive: true));
        final file = await File(path.join(root.path, 'answer.txt'))
            .writeAsString('old');
        final surface = _FakeSurface(
          [
            ..._line('1'),
            ..._line('1'),
            const PromptKeyEvent(PromptSurfaceKey.enter),
          ],
          interaction: PromptSurfaceInteraction.linear,
          beforeFirstEvent: () {
            file.writeAsStringSync('replacement is longer');
          },
        );

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        expect((result as Accepted<String>).value, file.path);
        expect(
          surface.projections.any(
            (projection) => projection.notices.any(
              (notice) => notice.text.contains('is stale; refreshing'),
            ),
          ),
          isTrue,
        );
      },
    );

    test('acceptance re-inspects a selection removed during review', () async {
      final root = await Directory.systemTemp.createTemp('projection-removed-');
      addTearDown(() => root.delete(recursive: true));
      final file = await File(path.join(root.path, 'answer.txt'))
          .writeAsString('data');
      var removed = false;
      final surface = _FakeSurface(
        [..._line('1'), const PromptKeyEvent(PromptSurfaceKey.enter)],
        interaction: PromptSurfaceInteraction.linear,
        onPresent: (projection) {
          if (!removed &&
              projection.notices.any(
                (notice) => notice.text.startsWith('Choose ${file.path}.'),
              )) {
            removed = true;
            file.deleteSync();
          }
        },
      );

      final result = await ProjectionFilesystemPicker(
        'File',
        base: root.path,
        target: 'file',
      ).prompt(surface);

      expect(removed, isTrue);
      expect(result, isA<InputEnded<String>>());
      expect(
        surface.projections.any(
          (projection) => projection.notices.any(
            (notice) => notice.text.contains('Cannot choose ${file.path}:'),
          ),
        ),
        isTrue,
      );
    });

    test('literal paths preserve dot segments and shell punctuation', () async {
      final root = await Directory.systemTemp.createTemp('projection-literal-');
      addTearDown(() => root.delete(recursive: true));
      final value = 'folder${path.separator}..${path.separator}\$HOME *';
      final surface = _FakeSurface([
        ..._line(value),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionPathInput(
        'Path',
        base: root.path,
        allowNonexistent: true,
      ).prompt(surface);

      expect(
        (result as Accepted<String>).value,
        '${root.path}${path.separator}$value',
      );
    });

    test(
      'invalid names and file parents fail closed with correction evidence',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-invalid-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'file')).writeAsString('x');
        for (final (draft, expected) in [
          ('bad<name', 'Cannot inspect target'),
          ('file${path.separator}child', 'not a directory'),
        ]) {
          final surface = _FakeSurface([
            ..._line(draft),
            const PromptKeyEvent(PromptSurfaceKey.interrupt),
          ], interaction: PromptSurfaceInteraction.linear);

          final result = await ProjectionPathInput(
            'Path',
            base: root.path,
            allowNonexistent: true,
            target: 'file',
          ).prompt(surface);

          expect(result, isA<Interrupted<String>>());
          expect(
            surface.projections.any(
              (projection) =>
                  projection.validation?.value.contains(expected) == true,
            ),
            isTrue,
            reason: draft,
          );
        }
      },
      skip: Platform.isWindows ? false : 'requires a Windows host',
    );

    test('missing nested prospective targets remain acceptable', () async {
      final root = await Directory.systemTemp.createTemp('projection-nested-');
      addTearDown(() => root.delete(recursive: true));
      final value = 'new${path.separator}child';
      final surface = _FakeSurface([
        ..._line(value),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionPathInput(
        'Path',
        base: root.path,
        allowNonexistent: true,
        target: 'file',
      ).prompt(surface);

      expect((result as Accepted<String>).value, path.join(root.path, value));
    });

    test(
      'parent navigation stays at roots and otherwise moves upward',
      () async {
        final root = path.rootPrefix(Directory.current.path);
        for (final (base, expected) in [
          (root, root),
          (Directory.current.path, path.dirname(Directory.current.path)),
        ]) {
          final surface = _FakeSurface([
            ..._line('/parent'),
            ..._line('/select'),
            const PromptKeyEvent(PromptSurfaceKey.enter),
          ], interaction: PromptSurfaceInteraction.linear);

          final result = await ProjectionFilesystemPicker(
            'Directory',
            base: base,
            target: 'directory',
          ).prompt(surface);

          expect((result as Accepted<String>).value, expected);
        }
      },
    );

    test('linked directories require explicit approval and cycles remain contextual', () async {
      final root = await Directory.systemTemp.createTemp('projection-links-');
      addTearDown(() => root.delete(recursive: true));
      final target = await Directory(path.join(root.path, 'target')).create();
      final browser = await Directory(path.join(root.path, 'browser')).create();
      final linked = path.join(browser.path, 'linked');
      await _directoryLink(linked, target.path);
      final surface = _FakeSurface([
        ..._line('1'),
        ..._line('/links 1'),
        ..._line('/select'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionFilesystemPicker(
        'Directory',
        base: browser.path,
        target: 'directory',
      ).prompt(surface);

      expect((result as Accepted<String>).value, linked);
      expect(
        surface.projections.any(
          (projection) => projection.notices.any(
            (notice) => notice.text.contains('Linked traversal approved'),
          ),
        ),
        isTrue,
      );

      final loop = path.join(root.path, 'loop');
      await _directoryLink(loop, root.path);
      final cycleSurface = _FakeSurface([
        ..._line('/links 2'),
        ..._line('/select'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);
      final cycle = await ProjectionFilesystemPicker(
        'Directory',
        base: root.path,
        target: 'directory',
      ).prompt(cycleSurface);
      expect((cycle as Accepted<String>).value, root.path);
      expect(
        cycleSurface.projections.any(
          (projection) =>
              projection.notices.any((notice) => notice.text.contains('cycle')),
        ),
        isTrue,
      );
    });

    test(
      'rich cursor navigation reviews the focused file with arrows',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-cursor-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
        await File(path.join(root.path, 'beta.txt')).writeAsString('data');
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.arrowDown),
          PromptKeyEvent(PromptSurfaceKey.arrowUp),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        expect(
          (result as Accepted<String>).value,
          path.join(root.path, 'alpha.txt'),
        );
        expect(
          surface.projections.any(
            (projection) =>
                projection.stage == FilesystemProjectionStage.browse &&
                projection.focusReference == 2,
          ),
          isTrue,
        );
        expect(surface.projections.last.submission?.accepted, isTrue);
      },
    );

    test('rich type-ahead jumps focus to the next prefix match', () async {
      final root = await Directory.systemTemp.createTemp('projection-jump-');
      addTearDown(() => root.delete(recursive: true));
      await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
      await File(path.join(root.path, 'beta.txt')).writeAsString('data');
      final surface = _FakeSurface([
        const PromptTextEvent('b'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionFilesystemPicker(
        'File',
        base: root.path,
        target: 'file',
      ).prompt(surface);

      expect(
        (result as Accepted<String>).value,
        path.join(root.path, 'beta.txt'),
      );
      expect(
        surface.projections.any(
          (projection) =>
              projection.focusReference == 2 &&
              projection.typeAheadPrefix == 'b',
        ),
        isTrue,
      );
    });

    test('rich slash command line opens, edits and runs parent', () async {
      final root = await Directory.systemTemp.createTemp('projection-slash-');
      addTearDown(() => root.delete(recursive: true));
      final nested = await Directory(path.join(root.path, 'nested')).create();
      final surface = _FakeSurface([
        const PromptTextEvent('/'),
        const PromptTextEvent('p'),
        const PromptTextEvent('a'),
        const PromptTextEvent('r'),
        const PromptTextEvent('e'),
        const PromptTextEvent('n'),
        const PromptTextEvent('t'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptKeyEvent(PromptSurfaceKey.escape),
      ]);

      final result = await ProjectionFilesystemPicker(
        'File',
        base: nested.path,
        target: 'file',
      ).prompt(surface);

      expect(result, isA<Cancelled<String>>());
      expect(
        surface.projections.any(
          (projection) =>
              projection.editor != null &&
              (projection.editor!.editable.beforeCaret.value +
                      projection.editor!.editable.afterCaret.value)
                  .contains('/parent'),
        ),
        isTrue,
      );
      expect(
        surface.projections.any(
          (projection) => projection.currentDirectory == root.path,
        ),
        isTrue,
      );
    });

    test(
      'rich right arrow descends and left arrow returns to the parent',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-arrows-',
        );
        addTearDown(() => root.delete(recursive: true));
        await Directory(path.join(root.path, 'folder')).create();
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.arrowRight),
          PromptKeyEvent(PromptSurfaceKey.arrowLeft),
          PromptKeyEvent(PromptSurfaceKey.escape),
        ]);

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        expect(result, isA<Cancelled<String>>());
        final directories = surface.projections
            .map((projection) => projection.currentDirectory)
            .toSet();
        expect(directories, contains(path.join(root.path, 'folder')));
        expect(directories, contains(root.path));
      },
    );

    test(
      'filesPicker toggles accumulate in selection order through review',
      () async {
        final root = await Directory.systemTemp.createTemp('projection-multi-');
        addTearDown(() => root.delete(recursive: true));
        final alpha = path.join(root.path, 'alpha.txt');
        final beta = path.join(root.path, 'beta.txt');
        await File(alpha).writeAsString('data');
        await File(beta).writeAsString('data');
        await Directory(path.join(root.path, 'folder')).create();
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.arrowDown),
          PromptTextEvent(' '),
          PromptKeyEvent(PromptSurfaceKey.arrowUp),
          PromptTextEvent(' '),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionFilesPicker(
          'Files',
          base: root.path,
        ).prompt(surface);

        expect((result as Accepted<List<String>>).value, [beta, alpha]);
        expect(
          surface.projections.any(
            (projection) =>
                projection.stage == FilesystemProjectionStage.review &&
                projection.selectedPaths.length == 2,
          ),
          isTrue,
        );
      },
    );

    test(
      'filesPicker acceptance blocks when a selected path vanishes',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-vanish-',
        );
        addTearDown(() => root.delete(recursive: true));
        final file = await File(path.join(root.path, 'alpha.txt'))
            .writeAsString('data');
        var removed = false;
        final surface = _FakeSurface(
          const [
            PromptTextEvent(' '),
            PromptKeyEvent(PromptSurfaceKey.enter),
            PromptKeyEvent(PromptSurfaceKey.enter),
          ],
          onPresent: (projection) {
            if (!removed &&
                projection.notices.any(
                  (notice) => notice.text.startsWith('Review 1 selected file'),
                )) {
              removed = true;
              file.deleteSync();
            }
          },
        );

        final result = await ProjectionFilesPicker(
          'Files',
          base: root.path,
        ).prompt(surface);

        expect(removed, isTrue);
        expect(result, isA<InputEnded<List<String>>>());
        expect(
          surface.projections.any(
            (projection) => projection.notices.any(
              (notice) => notice.text.contains('Cannot accept the selection'),
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'linear filesPicker toggles with numbers and submits on bare enter',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-linmulti-',
        );
        addTearDown(() => root.delete(recursive: true));
        final alpha = path.join(root.path, 'alpha.txt');
        await File(alpha).writeAsString('data');
        final surface = _FakeSurface([
          ..._line('1'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionFilesPicker(
          'Files',
          base: root.path,
        ).prompt(surface);

        expect((result as Accepted<List<String>>).value, [alpha]);
      },
    );

    test(
      'escape during review returns to the listing without accepting',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-escreview-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.escape),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        expect(
          (result as Accepted<String>).value,
          path.join(root.path, 'alpha.txt'),
        );
        // After the first Enter the review is open; Escape returns to browse,
        // and a further Escape would cancel rather than accept.
        expect(
          surface.projections.any(
            (projection) =>
                projection.stage == FilesystemProjectionStage.review,
          ),
          isTrue,
        );
        final reviewIndex = surface.projections.indexWhere(
          (projection) => projection.stage == FilesystemProjectionStage.review,
        );
        expect(
          surface.projections
              .skip(reviewIndex + 1)
              .any(
                (projection) =>
                    projection.stage == FilesystemProjectionStage.browse &&
                    projection.redrawBrowsing,
              ),
          isTrue,
        );
      },
    );

    test('escape during review then escape again cancels the picker', () async {
      final root = await Directory.systemTemp.createTemp(
        'projection-esccancel-',
      );
      addTearDown(() => root.delete(recursive: true));
      await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptKeyEvent(PromptSurfaceKey.escape),
        PromptKeyEvent(PromptSurfaceKey.escape),
      ]);

      final result = await ProjectionFilesystemPicker(
        'File',
        base: root.path,
        target: 'file',
      ).prompt(surface);

      expect(result, isA<Cancelled<String>>());
    });

    test(
      'typed review text no longer returns through an edit command',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'projection-noedit-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'alpha.txt')).writeAsString('data');
        final surface = _FakeSurface([
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('e'),
          const PromptTextEvent('d'),
          const PromptTextEvent('i'),
          const PromptTextEvent('t'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        // Typing edit no longer navigates: it is unknown review input, and the
        // following bare Enter still accepts the candidate.
        expect(
          (result as Accepted<String>).value,
          path.join(root.path, 'alpha.txt'),
        );
        expect(
          surface.projections.any(
            (projection) =>
                projection.validation?.value.contains('Escape returns') == true,
          ),
          isTrue,
        );
      },
    );

    test('constructor validation preserves path and picker contracts', () {
      expect(
        () => ProjectionPathInput(' ', base: Directory.current.path),
        throwsArgumentError,
      );
      expect(
        () => ProjectionPathInput('Path', target: 'other'),
        throwsArgumentError,
      );
      expect(
        () => ProjectionPathInput('Path', base: 'relative'),
        throwsArgumentError,
      );
      expect(
        () => ProjectionFilesystemPicker('File', target: 'any'),
        throwsArgumentError,
      );
      expect(
        () => ProjectionFilesystemPicker(
          'File',
          base: 'relative',
          target: 'file',
        ),
        throwsArgumentError,
      );
    });

    test('behavior and projection vocabulary do not import terminal ownership machinery', () {
      for (final sourcePath in [
        'lib/src/projection_filesystem.dart',
        'lib/src/prompt_surface.dart',
      ]) {
        final source = File(sourcePath).readAsStringSync();

        expect(source, isNot(contains('terminal_io.dart')), reason: sourcePath);
        expect(source, isNot(contains('text_input.dart')), reason: sourcePath);
        expect(
          source,
          isNot(contains('theme_session.dart')),
          reason: sourcePath,
        );
        expect(
          source,
          isNot(contains('shared_terminal.dart')),
          reason: sourcePath,
        );
        expect(
          source,
          isNot(contains('output_profile.dart')),
          reason: sourcePath,
        );
      }
    });
  });
}
