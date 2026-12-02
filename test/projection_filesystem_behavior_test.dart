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
        ..._line('hidden'),
        ..._line('choose 1'),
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
          'open',
          'choose',
          'path',
          'parent',
          'refresh',
          'hidden',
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
          ..._line('choose 2'),
          ..._line('choose 1'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionFilesystemPicker(
          'File',
          base: root.path,
          target: 'file',
        ).prompt(surface);

        expect(
          (result as Accepted<String>).value,
          path.join(root.path, 'answer.txt'),
        );
        expect(
          surface.projections.any(
            (projection) => projection.notices.any(
              (notice) => notice.text.contains('target must be a file'),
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
            ..._line('choose 1'),
            ..._line('choose 1'),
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
        [..._line('choose 1'), const PromptKeyEvent(PromptSurfaceKey.enter)],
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
