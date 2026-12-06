import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/bounded_wait.dart';

OutputProfile _rich({int columns = 80, int rows = 24}) => OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: columns, rows: rows),
);

Future<PromptResult<String>> _promptMultiline(
  String label, {
  String initialValue = '',
  bool required = false,
  String? Function(String)? validate,
  int? maxLength,
  required ScriptedInput source,
  PromptMode? mode,
}) => TerminalSession.run(
  (session) => promptProjectionMultilineWithSession(
    session,
    label: label,
    initialValue: initialValue,
    required: required,
    validate: validate,
    maxLength: maxLength,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: source,
  mode: mode,
);

Future<PromptResult<String>> _sessionMultiline(
  TerminalSession session, {
  String label = 'Notes',
}) => promptProjectionMultilineWithSession(
  session,
  label: label,
  colors: ColorThemes.terminalDefault,
  structure: PromptStructure.plain,
);

Future<PromptResult<List<String>>> _promptTags(
  String label, {
  TagStyle style = TagStyle.kebabCase,
  int? maxLength,
  String? Function(String)? validate,
  required ScriptedInput source,
  PromptMode? mode,
}) => TerminalSession.run(
  (session) => promptProjectionTagInputWithSession(
    session,
    label: label,
    style: style,
    maxLength: maxLength,
    validate: validate,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: source,
  mode: mode,
);

Future<PromptResult<List<String>>> _sessionTags(
  TerminalSession session, {
  String label = 'Tags',
}) => promptProjectionTagInputWithSession(
  session,
  label: label,
  colors: ColorThemes.terminalDefault,
  structure: PromptStructure.plain,
);

void main() {
  test('a declared rich profile enables Multiline rich editing', () async {
    final output = StringBuffer();
    final result = await _promptMultiline(
      'Notes',
      source: ScriptedInput(
        Stream.value('one\rtwo\t\r'),
        output,
        supportsRich: false,
        outputProfile: _rich(),
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<String>).value, 'one\ntwo');
  });

  test(
    'Multiline rich mode stays unavailable without declared capability',
    () async {
      final output = StringBuffer();
      final result = await _promptMultiline(
        'Notes',
        source: ScriptedInput(
          Stream.value('one\r'),
          output,
          supportsRich: false,
        ),
        mode: PromptMode.rich,
      );
      expect(result, isA<Unavailable<String>>());
      expect(output.toString(), isEmpty);
    },
  );

  test(
    'a Multiline prompt keeps its draft while session feedback updates',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();
      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Upload');
          spinner.start(session: session);
          final pending = _sessionMultiline(session);
          await Future<void>.delayed(Duration.zero);
          input.add('one\r');
          await Future<void>.delayed(Duration.zero);
          final beforeUpdate = output.toString();
          spinner.update('uploading');
          await Future<void>.delayed(Duration.zero);
          // The session repaints the editable line after the status write, so
          // the caret and draft stay on screen without another keypress.
          final update = output.toString().substring(beforeUpdate.length);
          expect(update, contains('[status] - Upload: uploading'));
          expect(update, contains('Line 2:'));
          input.add('two\t\r');
          await input.close();
          spinner.finish(FeedbackOutcome.completed);
          return await pending;
        },
        source: ScriptedInput(input.stream, output, outputProfile: _rich()),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<String>).value, 'one\ntwo');
      expect(output.toString(), contains('[status] - Upload: uploading'));
    },
  );

  test('rich Multiline help describes its own editing stages', () async {
    final output = StringBuffer();
    final result = await _promptMultiline(
      'Notes',
      maxLength: 5,
      source: ScriptedInput(
        Stream.value('\x1bOP\x1b\t\r'),
        output,
        outputProfile: _rich(columns: 40),
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<String>).value, isEmpty);
    final text = output.toString();
    expect(text, contains('Help:'));
    // Help is wrapped to the declared column count, so compare content
    // without depending on where the wrap falls.
    final help = text.substring(
      text.indexOf('Help:'),
      text.indexOf('Help dismissed'),
    );
    final compact = help.replaceAll(RegExp(r'\s+'), '');
    expect(compact, contains('Restrictions:'));
    expect(compact, contains('Shortcuts:'));
    expect(
      compact.indexOf('Restrictions:'),
      lessThan(compact.indexOf('Shortcuts:')),
    );
    expect(compact, contains('Insertnewline'));
    expect(compact, contains('Switchaction(Edit/Finish/Inserttab)'));
    expect(compact, contains('Maximum5graphemes'));
    expect(compact, contains('Finishacceptsthejoinedlines'));
    expect(help.split('\n').length, greaterThan(2));
    for (final line in help.split('\n')) {
      expect(line.length, lessThanOrEqualTo(40));
    }
    expect(text, contains('Help dismissed'));
    expect(
      text.lastIndexOf('Line 1:'),
      greaterThan(text.indexOf('Help dismissed')),
    );
  });

  test('session help owns painting and restores the latest state', () async {
    final output = StringBuffer();
    final input = StreamController<String>();
    var helpBlock = '';
    var duringHelp = '';
    var afterDismissal = '';
    final result = await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Upload');
        spinner.start(session: session);
        final pending = _sessionMultiline(session);
        await Future<void>.delayed(Duration.zero);
        input.add('ab');
        await Future<void>.delayed(Duration.zero);
        spinner.update('uploading');
        await Future<void>.delayed(Duration.zero);
        final beforeHelp = output.toString();
        input.add('\x1bOP');
        await Future<void>.delayed(Duration.zero);
        helpBlock = output.toString().substring(beforeHelp.length);
        spinner.update('still uploading');
        await Future<void>.delayed(Duration.zero);
        duringHelp = output.toString().substring(beforeHelp.length);
        input.add('\x1b');
        // A lone escape is only distinguishable after the key decoder's
        // disambiguation delay, so bounded-wait for the observable
        // dismissal instead of assuming a fixed delay was enough.
        await awaitOutputContains(output, 'Help dismissed.');
        afterDismissal = output.toString().substring(beforeHelp.length);
        input.add('\t\r');
        await input.close();
        spinner.finish(FeedbackOutcome.completed);
        return await pending;
      },
      source: ScriptedInput(input.stream, output, outputProfile: _rich()),
      mode: PromptMode.rich,
    );

    expect((result as Accepted<String>).value, 'ab');
    expect(helpBlock, contains('Help:'));
    // Background updates retain their snapshot without painting into help.
    expect(duringHelp, helpBlock);
    // Dismissal restores the latest composite and repaints the draft/caret.
    expect(afterDismissal, contains('Help dismissed.'));
    expect(afterDismissal, contains(r'[status] \ Upload: still uploading'));
    expect(afterDismissal, contains('Line 1: ab'));
  });

  test('linear Multiline help is component and stage specific', () async {
    final output = StringBuffer();
    final result = await _promptMultiline(
      'Notes',
      required: true,
      validate: (value) => value == 'ok' ? null : 'Enter ok',
      source: ScriptedInput(Stream.value('/help\rok\r/done\r'), output),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<String>).value, 'ok');
    final text = output.toString();
    expect(text, contains('Help:'));
    expect(text, contains('Restrictions:'));
    expect(text, contains('Commands:'));
    expect(text.indexOf('Restrictions:'), lessThan(text.indexOf('Commands:')));
    expect(text, contains('/insert'));
    expect(text, contains('A value is required'));
    expect(text, contains('Your validator runs'));
  });

  test(
    'a resize repaints Multiline at the new width keeping draft and caret',
    () async {
      final keys = StreamController<String>();
      var cancelled = false;
      final resized = StreamController<void>(onCancel: () => cancelled = true);
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 12, rows: 4),
      );
      final result = _promptMultiline(
        'Notes',
        initialValue: 'abcdefgh',
        source: ScriptedInput(
          keys.stream,
          output,
          outputProfile: _rich(columns: 30),
          resizeObserver: observer,
        ),
        mode: PromptMode.rich,
      );
      await pumpEventQueue();
      // Move the logical caret off the end before the idle resize.
      for (var i = 0; i != 3; i++) {
        keys.add('\x1b[D');
      }
      await pumpEventQueue();
      final before = output.toString();
      resized.add(null);
      await pumpEventQueue();
      final after = output.toString().substring(before.length);
      expect(after, isNotEmpty);
      keys.add('X');
      keys.add('\x1b[C');
      keys.add('\x1b[C');
      keys.add('\x1b[C');
      keys.add('\t\r');
      expect((await result as Accepted<String>).value, 'abcdeXfgh');
      await pumpEventQueue();
      expect(cancelled, isTrue);
      await keys.close();
      await resized.close();
    },
  );

  test('a declared rich profile drives TagInput stages', () async {
    final output = StringBuffer();
    final result = await _promptTags(
      'Tags',
      source: ScriptedInput(
        Stream.value('My NewTag\r\t\r'),
        output,
        supportsRich: false,
        outputProfile: _rich(),
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<List<String>>).value, ['my-new-tag']);
    expect(output.toString(), contains('Preview: my-new-tag'));
  });

  test(
    'TagInput keeps its draft and accepted tags while feedback updates',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();
      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Upload');
          spinner.start(session: session);
          final pending = _sessionTags(session);
          await Future<void>.delayed(Duration.zero);
          input.add('one\r');
          await Future<void>.delayed(Duration.zero);
          input.add('two');
          await Future<void>.delayed(Duration.zero);
          final beforeUpdate = output.toString();
          spinner.update('uploading');
          await Future<void>.delayed(Duration.zero);
          // The session repaints the editor after the status write, so the
          // unaccepted draft stays visible without another keypress.
          final update = output.toString().substring(beforeUpdate.length);
          expect(update, contains('[status] - Upload: uploading'));
          expect(update, contains('two'));
          input.add('\r');
          await Future<void>.delayed(Duration.zero);
          input.add('\t\r');
          await input.close();
          spinner.finish(FeedbackOutcome.completed);
          return await pending;
        },
        source: ScriptedInput(input.stream, output, outputProfile: _rich()),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<List<String>>).value, ['one', 'two']);
    },
  );

  test('TagInput help names its stage actions and constraints', () async {
    final richOutput = StringBuffer();
    final rich = await _promptTags(
      'Tags',
      maxLength: 6,
      source: ScriptedInput(
        Stream.value('\x1bOP\x1b\t\r'),
        richOutput,
        outputProfile: _rich(),
      ),
      mode: PromptMode.rich,
    );
    expect((rich as Accepted<List<String>>).value, isEmpty);
    final richText = richOutput.toString();
    expect(richText, contains('Help:'));
    expect(richText, contains('Restrictions:'));
    expect(richText, contains('Shortcuts:'));
    expect(
      richText.indexOf('Restrictions:'),
      lessThan(richText.indexOf('Shortcuts:')),
    );
    expect(richText, contains('Add canonical'));
    expect(richText, contains('Discard draft'));
    expect(richText, contains('Maximum 6 graphemes per canonical tag'));

    final linearOutput = StringBuffer();
    final linear = await _promptTags(
      'Tags',
      style: TagStyle.snakeCase,
      validate: (value) => value == 'bad' ? 'Not allowed' : null,
      source: ScriptedInput(Stream.value('/help\r/done\r'), linearOutput),
      mode: PromptMode.linear,
    );
    expect(linear, isA<Accepted<List<String>>>());
    final linearText = linearOutput.toString();
    expect(linearText, contains('Help:'));
    expect(linearText, contains('Restrictions:'));
    expect(linearText, contains('Commands:'));
    expect(
      linearText.indexOf('Restrictions:'),
      lessThan(linearText.indexOf('Commands:')),
    );
    expect(linearText, contains('snake_case'));
    expect(linearText, contains('/remove'));
    expect(linearText, contains('Your validator runs on each canonical tag'));
    expect(linearText, contains('Discard draft'));
  });

  test('a resize repaints TagInput keeping draft and accepted tags', () async {
    final keys = StreamController<String>();
    var cancelled = false;
    final resized = StreamController<void>.broadcast(
      onCancel: () => cancelled = true,
    );
    final output = StringBuffer();
    final observer = _ResizeObserver(
      resized.stream,
      () => (columns: 8, rows: 4),
    );
    final result = _promptTags(
      'Tags',
      source: ScriptedInput(
        keys.stream,
        output,
        outputProfile: _rich(columns: 40),
        resizeObserver: observer,
      ),
      mode: PromptMode.rich,
    );
    await pumpEventQueue();
    keys.add('one\r');
    await pumpEventQueue();
    for (final character in 'abcdefgh'.split('')) {
      keys.add(character);
    }
    await pumpEventQueue();
    final before = output.toString();
    resized.add(null);
    await pumpEventQueue();
    final after = output.toString().substring(before.length);
    expect(after, contains('<'), reason: 'narrow width uses overflow markers');
    keys.add('\r');
    keys.add('\t\r');
    expect((await result as Accepted<List<String>>).value, ['one', 'abcdefgh']);
    await pumpEventQueue();
    expect(cancelled, isTrue);
    await keys.close();
    await resized.close();
  });

  test(
    'draft tags stay separate with canonical casing and edit/remove rules',
    () async {
      final output = StringBuffer();
      final result = await _promptTags(
        'Tags',
        source: ScriptedInput(
          Stream.value(
            'HelloWorld\r'
            'hello world\r'
            '\x7f\x7f\x7f\x7f\x7fThere\r'
            '\x7f\x1b[D\x1b[3~'
            '\t\r',
          ),
          output,
          outputProfile: _rich(),
        ),
        mode: PromptMode.rich,
      );

      // The unaccepted draft never becomes a tag, casing is canonical, a
      // duplicate leaves the accepted collection untouched, and an edit or
      // removal targets an existing tag without reordering the rest.
      expect((result as Accepted<List<String>>).value, ['hello-there']);
      final text = output.toString();
      expect(text, contains('Added: hello-world'));
      expect(text, contains('Duplicate tag; edit the draft.'));
      expect(text, contains('Preview: hello-there'));
      expect(text, contains('Focused: hello-there'));
      expect(text, contains('Removed: hello-world'));
      expect(text, contains('Added: hello-there'));
    },
  );

  test('both modes keep explicit outcomes and source invocation', () async {
    Future<PromptResult<String>> multiline(String input, PromptMode mode) =>
        _promptMultiline(
          'Notes',
          source: ScriptedInput(
            Stream.value(input),
            StringBuffer(),
            outputProfile: mode == PromptMode.rich
                ? _rich()
                : const OutputProfile(),
          ),
          mode: mode,
        );
    Future<PromptResult<List<String>>> tags(String input, PromptMode mode) =>
        _promptTags(
          'Tags',
          source: ScriptedInput(
            Stream.value(input),
            StringBuffer(),
            outputProfile: mode == PromptMode.rich
                ? _rich()
                : const OutputProfile(),
          ),
          mode: mode,
        );

    expect(await multiline('', PromptMode.rich), isA<InputEnded<String>>());
    expect(await multiline('', PromptMode.linear), isA<InputEnded<String>>());
    expect(await multiline('\x1bx', PromptMode.rich), isA<Cancelled<String>>());
    expect(
      await multiline('/cancel\r', PromptMode.linear),
      isA<Cancelled<String>>(),
    );
    expect(
      await multiline('\x03', PromptMode.rich),
      isA<Interrupted<String>>(),
    );
    expect(
      await multiline('\x03', PromptMode.linear),
      isA<Interrupted<String>>(),
    );
    expect(await tags('', PromptMode.rich), isA<InputEnded<List<String>>>());
    expect(await tags('', PromptMode.linear), isA<InputEnded<List<String>>>());
    expect(
      await tags('\x1bx', PromptMode.rich),
      isA<Cancelled<List<String>>>(),
    );
    expect(
      await tags('/cancel\r', PromptMode.linear),
      isA<Cancelled<List<String>>>(),
    );
    expect(
      await tags('\x03', PromptMode.rich),
      isA<Interrupted<List<String>>>(),
    );
    expect(
      await tags('\x03', PromptMode.linear),
      isA<Interrupted<List<String>>>(),
    );

    // Source invocation without a declared profile keeps working.
    expect(
      (await _promptMultiline(
        'Notes',
        source: ScriptedInput(Stream.value('plain\r/done\r'), StringBuffer()),
        mode: PromptMode.linear,
      ) as Accepted<String>).value,
      'plain',
    );
    expect(
      (await _promptTags(
        'Tags',
        source: ScriptedInput(Stream.value('One\r/done\r'), StringBuffer()),
        mode: PromptMode.linear,
      ) as Accepted<List<String>>).value,
      ['one'],
    );
  });
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._dimensions);

  @override
  final Stream<void> notifications;
  final ({int columns, int rows})? Function() _dimensions;

  @override
  ({int columns, int rows})? readDimensions() => _dimensions();

  @override
  Duration get fallbackInterval => const Duration(days: 1);
}
