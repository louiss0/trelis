import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

void main() {
  group('projection filesystem transcript evidence', () {
    Future<PromptResult<String>> runPath(
      String input, {
      required TextInputTranscript transcript,
      required String base,
      bool allowNonexistent = true,
    }) => TerminalSession.run(
      (session) => promptProjectionPathInputWithSession(
        session,
        label: 'Path',
        base: base,
        target: PathTarget.any,
        allowNonexistent: allowNonexistent,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value(input),
        StringBuffer(),
        transcript: transcript,
      ),
      mode: PromptMode.linear,
    );

    Future<PromptResult<String>> runFile(
      String input, {
      required TextInputTranscript transcript,
      required String base,
    }) => TerminalSession.run(
      (session) => promptProjectionFilesystemPickerWithSession(
        session,
        label: 'File',
        base: base,
        target: PathTarget.file,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value(input),
        StringBuffer(),
        transcript: transcript,
      ),
      mode: PromptMode.linear,
    );

    test(
      'records opening, validation retries and submission evidence',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'fs-transcript-path-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'draft')).writeAsString('data');
        final transcript = TextInputTranscript();
        final result = await runPath(
          'missing\r\x7f\x7f\x7f\x7f\x7f\x7f\x7fdraft\r\r',
          transcript: transcript,
          base: root.path,
          allowNonexistent: false,
        );

        expect((result as Accepted<String>).value, endsWith('draft'));
        expect(
          transcript.events.first.kind,
          TextInputPresentationEventKind.opened,
        );
        expect(
          transcript.events.map((event) => event.kind),
          contains(TextInputPresentationEventKind.validation),
        );
        final submissions = transcript.events
            .where(
              (event) => event.kind == TextInputPresentationEventKind.submitted,
            )
            .toList();
        expect(submissions.length, greaterThanOrEqualTo(3));
        expect(submissions.first.text, 'missing');
        expect(submissions.any((event) => event.text == 'draft'), isTrue);
      },
    );

    test(
      'records literal paste provenance and current editable view',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'fs-transcript-paste-',
        );
        addTearDown(() => root.delete(recursive: true));
        final transcript = TextInputTranscript();
        await runPath(
          '\x1b[200~/cancel\x1b[201~\r\r',
          transcript: transcript,
          base: root.path,
        );

        final submitted = transcript.events.firstWhere(
          (event) => event.kind == TextInputPresentationEventKind.submitted,
        );
        expect(submitted.text, '/cancel');
        expect(submitted.isLiteral, isTrue);
        expect(submitted.containsPaste, isTrue);

        final unsubmitted = TextInputTranscript();
        expect(
          await runPath(
            '\x1b[200~/cancel\x1b[201~',
            transcript: unsubmitted,
            base: root.path,
          ),
          isA<InputEnded<String>>(),
        );
        expect(unsubmitted.currentView?.text, '/cancel');
        expect(unsubmitted.currentView?.containsPaste, isTrue);
      },
    );

    test('records help, cancellation, interruption and input end', () async {
      final root = await Directory.systemTemp.createTemp('fs-transcript-end-');
      addTearDown(() => root.delete(recursive: true));

      final helped = TextInputTranscript();
      await runPath('/help\rdraft\r\r', transcript: helped, base: root.path);
      expect(
        helped.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.help),
      );

      final cancelled = TextInputTranscript();
      expect(
        await runPath('/cancel\r', transcript: cancelled, base: root.path),
        isA<Cancelled<String>>(),
      );
      expect(
        cancelled.events.last.kind,
        TextInputPresentationEventKind.cancelled,
      );

      final interrupted = TextInputTranscript();
      expect(
        await runPath('\x03', transcript: interrupted, base: root.path),
        isA<Interrupted<String>>(),
      );
      expect(
        interrupted.events.last.kind,
        TextInputPresentationEventKind.interrupted,
      );

      final ended = TextInputTranscript();
      expect(
        await runPath('', transcript: ended, base: root.path),
        isA<InputEnded<String>>(),
      );
      expect(ended.events.last.kind, TextInputPresentationEventKind.inputEnded);
    });

    test('Windows UNC quoting preserves both leading backslashes', () async {
      final transcript = TextInputTranscript();
      final result = await runPath(
        r'\\\server\share\folder'
        '\r\r',
        transcript: transcript,
        base: Directory.current.path,
      );

      expect((result as Accepted<String>).value, r'\\server\share\folder');
    }, skip: Platform.isWindows ? false : 'requires a Windows host');

    test(
      'records browser action and accepted review submissions distinctly',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'fs-transcript-file-',
        );
        addTearDown(() => root.delete(recursive: true));
        await File(path.join(root.path, 'answer.txt')).writeAsString('data');
        final transcript = TextInputTranscript();
        final result = await runFile(
          'choose 1\r\r',
          transcript: transcript,
          base: root.path,
        );

        expect(result, isA<Accepted<String>>());
        final submissions = transcript.events
            .where(
              (event) => event.kind == TextInputPresentationEventKind.submitted,
            )
            .toList();
        expect(submissions.length, 2);
        expect(submissions.first.text, 'choose 1');
        expect(submissions.last.text, isEmpty);
        expect(
          transcript.events.first.kind,
          TextInputPresentationEventKind.opened,
        );
      },
    );
  });
}
