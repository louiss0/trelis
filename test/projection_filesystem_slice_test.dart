import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';
import 'package:trelis/src/theme_filesystem_components.dart'
    show projectionFilesystemSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection filesystem slice scripted parity', () {
    Future<(PromptResult<String>, String)> runFor({
      required bool projection,
      required String family,
      required String input,
      required String base,
      InteractionPreferences interaction = const InteractionPreferences(
        mode: PromptMode.linear,
      ),
      OutputProfile profile = const OutputProfile(),
      String initialValue = '',
      bool allowNonexistent = true,
      PathTarget target = PathTarget.any,
    }) async {
      projectionFilesystemSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        ),
        interaction: interaction,
      );
      final result = await switch (family) {
        'path' =>
          theme
              .pathInput(
                'Path',
                base: base,
                initialValue: initialValue,
                allowNonexistent: allowNonexistent,
                target: target,
              )
              .prompt(),
        'file' => theme.filePicker('File', base: base).prompt(),
        _ => theme.directoryPicker('Directory', base: base).prompt(),
      };
      return (result, output.toString());
    }

    Future<void> expectParity({
      required String family,
      required String input,
      required String base,
      PromptMode mode = PromptMode.linear,
      bool screenReader = false,
      bool richCapable = false,
      bool colored = false,
      String initialValue = '',
      bool allowNonexistent = true,
      PathTarget target = PathTarget.any,
    }) async {
      final profile = richCapable
          ? OutputProfile(
              cursor: CapabilitySupport.supported,
              colorDepth: colored
                  ? ColorDepth.indexed256
                  : ColorDepth.automatic,
              geometry: OutputGeometry.fixed(columns: 100, rows: 30),
            )
          : colored
          ? OutputProfile(colorDepth: ColorDepth.indexed256)
          : const OutputProfile();
      final interaction = InteractionPreferences(
        mode: mode,
        screenReader: screenReader
            ? ScreenReaderPreference.on
            : ScreenReaderPreference.automatic,
      );
      final projection = await runFor(
        projection: true,
        family: family,
        input: input,
        base: base,
        interaction: interaction,
        profile: profile,
        initialValue: initialValue,
        allowNonexistent: allowNonexistent,
        target: target,
      );
      final legacy = await runFor(
        projection: false,
        family: family,
        input: input,
        base: base,
        interaction: interaction,
        profile: profile,
        initialValue: initialValue,
        allowNonexistent: allowNonexistent,
        target: target,
      );
      expect(
        projection.$1.runtimeType,
        legacy.$1.runtimeType,
        reason: 'outcome type diverges for $family input ${input.codeUnits}',
      );
      if (projection.$1 is Accepted<String> && legacy.$1 is Accepted<String>) {
        expect(
          (projection.$1 as Accepted<String>).value,
          (legacy.$1 as Accepted<String>).value,
          reason:
              'accepted value diverges for $family input ${input.codeUnits}',
        );
      }
      expect(
        projection.$2,
        legacy.$2,
        reason: 'scripted output diverges for $family input ${input.codeUnits}',
      );
    }

    test(
      'path entry linear answers, validation recovery and outcomes match',
      () async {
        final root = await Directory.systemTemp.createTemp('fs-parity-path-');
        addTearDown(() => root.delete(recursive: true));
        final base = path.join(root.path, 'base');
        await Directory(base).create();
        await Directory(path.join(base, 'folder')).create();
        await File(path.join(base, 'answer.txt')).writeAsString('data');
        await expectParity(family: 'path', base: base, input: 'draft\r\r');
        await expectParity(
          family: 'path',
          base: base,
          input: '\r.\r\r',
          allowNonexistent: false,
        );
        await expectParity(
          family: 'path',
          base: base,
          input: '/help\rdraft\r\r',
        );
        await expectParity(family: 'path', base: base, input: '/cancel\r');
        await expectParity(family: 'path', base: base, input: '');
        await expectParity(family: 'path', base: base, input: '\x03');
        await expectParity(
          family: 'path',
          base: base,
          input:
              r'\/help'
              '\r\r',
        );
        await expectParity(
          family: 'path',
          base: base,
          input: 'draft\redit\r\r',
          initialValue: 'seed',
        );
        await expectParity(
          family: 'path',
          base: base,
          input: '\x1b[200~/cancel\x1b[201~\r\r',
        );
        await expectParity(
          family: 'path',
          base: base,
          input: '\x1b[200~a\nb\x1b[201~draft\r\r',
        );
        await expectParity(family: 'path', base: base, input: 'éx\x7f\r\r');
        await expectParity(
          family: 'path',
          base: base,
          input: '\r\r',
          initialValue: '/cancel',
        );
        if (Platform.isWindows) {
          await expectParity(
            family: 'path',
            base: base,
            input:
                r'\\\server\share\folder'
                '\r\r',
          );
        }
        await expectParity(
          family: 'path',
          base: base,
          input: 'folder\r\x7f\x7f\x7f\x7f\x7f\x7fanswer.txt\r\r',
          allowNonexistent: false,
          target: PathTarget.file,
        );
        await expectParity(
          family: 'path',
          base: base,
          input: 'folder\r\x7f\x7f\x7f\x7f\x7f\x7fanswer.txt\r\r',
          allowNonexistent: false,
          target: PathTarget.file,
          colored: true,
        );
        await expectParity(
          family: 'path',
          base: base,
          input: '\x1b[200~a\nb\x1b[201~answer.txt\r\r',
          allowNonexistent: false,
          target: PathTarget.file,
          colored: true,
        );
      },
    );

    test('path entry rich help, review and cancellation match', () async {
      final root = await Directory.systemTemp.createTemp(
        'fs-parity-path-rich-',
      );
      addTearDown(() => root.delete(recursive: true));
      final base = path.join(root.path, 'base');
      await Directory(base).create();
      for (final input in [
        'draft\r\r',
        '\x1bOP\x1bdraft\r\r',
        'draft\r\x1bOP\x1b\r',
        'draft\r\x1b',
        '\x03',
      ]) {
        await expectParity(
          family: 'path',
          base: base,
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      }
    });

    test(
      'browser linear actions, type rules, hidden entries and help match',
      () async {
        final root = await Directory.systemTemp.createTemp('fs-parity-browse-');
        addTearDown(() => root.delete(recursive: true));
        final file = await File(path.join(root.path, 'answer.txt'))
            .writeAsString('data');
        await Directory(path.join(root.path, 'folder')).create();
        await File(path.join(root.path, '.hidden')).writeAsString('hidden');
        expect(file.existsSync(), isTrue);
        for (final input in [
          'choose 1\r\r',
          'choose 3\rchoose 2\rchoose 1\r\r',
          'hidden\rchoose 1\r\r',
          '/help\rchoose 1\r\r',
          'path\ranswer.txt\r\r',
          'unknown\rchoose 1\r\r',
          '\x1b[200~/cancel\x1b[201~\rchoose 1\r\r',
          '\x1b[200~a\nb\x1b[201~choose 1\r\r',
          'chooose 1\x7f\rchoose 1\r\r',
          '/cancel\r',
          '',
          '\x03',
        ]) {
          await expectParity(family: 'file', base: root.path, input: input);
        }
        await expectParity(
          family: 'directory',
          base: root.path,
          input: 'choose\r\r',
        );
        await expectParity(
          family: 'directory',
          base: root.path,
          input: 'open 1\rchoose\r\r',
        );

        final target = await Directory(path.join(root.path, 'target')).create();
        final browser = await Directory(path.join(root.path, 'browser'))
            .create();
        await _directoryLink(path.join(browser.path, 'linked'), target.path);
        await expectParity(
          family: 'directory',
          base: browser.path,
          input: 'open 1\ropen 1 links\rchoose\r\r',
        );
        await expectParity(
          family: 'file',
          base: root.path,
          input: 'path\ranswer.txt\r\r',
          colored: true,
        );
        await expectParity(
          family: 'file',
          base: root.path,
          input: 'choose 2\rchoose 1\r\r',
          colored: true,
        );
      },
    );

    test('browser rich help, review exit and outcomes match', () async {
      final root = await Directory.systemTemp.createTemp(
        'fs-parity-browse-rich-',
      );
      addTearDown(() => root.delete(recursive: true));
      await File(path.join(root.path, 'answer.txt')).writeAsString('data');
      await Directory(path.join(root.path, 'folder')).create();
      for (final input in [
        'choose 1\r\r',
        '\x1bOP\x1bchoose 1\r\r',
        'choose 1\r\x1b',
        '\x03',
        '',
      ]) {
        await expectParity(
          family: 'file',
          base: root.path,
          input: input,
          mode: PromptMode.rich,
          richCapable: true,
        );
      }
    });

    test(
      'automatic, screen-reader and unavailable rich outcomes match',
      () async {
        final root = await Directory.systemTemp.createTemp('fs-parity-modes-');
        addTearDown(() => root.delete(recursive: true));
        final base = path.join(root.path, 'base');
        await Directory(base).create();
        await File(path.join(root.path, 'answer.txt')).writeAsString('data');
        for (final family in ['path', 'file']) {
          await expectParity(
            family: family,
            base: family == 'path' ? base : root.path,
            input: family == 'path' ? 'draft\r\r' : 'choose 1\r\r',
            mode: PromptMode.automatic,
          );
          await expectParity(
            family: family,
            base: family == 'path' ? base : root.path,
            input: family == 'path' ? 'draft\r\r' : 'choose 1\r\r',
            screenReader: true,
          );
          await expectParity(
            family: family,
            base: family == 'path' ? base : root.path,
            input: family == 'path' ? 'draft\r\r' : 'choose 1\r\r',
            mode: PromptMode.rich,
          );
        }
      },
    );

    test('structural theme output matches across representative grammars', () async {
      final root = await Directory.systemTemp.createTemp(
        'fs-parity-structure-',
      );
      addTearDown(() => root.delete(recursive: true));
      final base = path.join(root.path, 'base');
      await Directory(base).create();
      await File(path.join(base, 'draft')).writeAsString('data');
      await File(path.join(root.path, 'answer.txt')).writeAsString('data');
      for (final makeTheme
          in <StructuralTheme Function({required IoRecipe io})>[
            PlainTheme.new,
            BoxTheme.new,
            BlockTheme.new,
            BranchTheme.new,
            RailTheme.new,
          ]) {
        for (final scenario in [
          ('path', 'draft\r\r', base),
          ('path', 'missing\r\x7f\x7f\x7f\x7f\x7f\x7f\x7f.\r\r', base),
          ('path', '/help\rdraft\r\r', base),
          ('file', 'choose 1\r\r', root.path),
          ('file', 'choose 2\rchoose 1\r\r', root.path),
          ('file', '/help\rchoose 1\r\r', root.path),
        ]) {
          final outputs = <String>[];
          final results = <PromptResult<String>>[];
          for (final projection in [true, false]) {
            projectionFilesystemSliceEnabled = projection;
            final output = StringBuffer();
            final theme = makeTheme(
              io: IoRecipe.scripted(
                input: Stream.value(scenario.$2),
                output: output,
                profile: const OutputProfile(),
              ),
            );
            final result = await (scenario.$1 == 'path'
                ? theme
                      .pathInput(
                        'Path',
                        base: scenario.$3,
                        allowNonexistent: scenario.$2.startsWith('missing'),
                      )
                      .prompt()
                : theme.filePicker('File', base: scenario.$3).prompt());
            results.add(result);
            outputs.add(output.toString());
          }
          expect(results[0].runtimeType, results[1].runtimeType);
          expect(
            outputs[0],
            outputs[1],
            reason:
                'structural output diverges for ${scenario.$1} input ${scenario.$2.codeUnits}',
          );
        }
      }

      final coloredOutputs = <String>[];
      for (final projection in [true, false]) {
        projectionFilesystemSliceEnabled = projection;
        final output = StringBuffer();
        final theme = BoxTheme(
          io: IoRecipe.scripted(
            input: Stream.value('choose 1\r\r'),
            output: output,
            profile: OutputProfile(colorDepth: ColorDepth.indexed256),
          ),
        );
        await theme.filePicker('File', base: root.path).prompt();
        coloredOutputs.add(output.toString());
      }
      expect(
        coloredOutputs[0],
        coloredOutputs[1],
        reason: 'colored structural browser output diverges',
      );
    });
  });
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
      throw StateError('Could not create junction: ${result.stderr}');
    }
  } else {
    await Link(linked).create(target);
  }
}
