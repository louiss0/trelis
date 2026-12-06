import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_text_input_fixture.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

void main() {
  test('instruction displays vary optional opening guidance but retain context and help route', () async {
    final compact = StringBuffer();
    await projectionTextInput(
      'Name',
      maxLength: 3,
      instructions: InstructionDisplay.compact,
    ).prompt(
      source: ScriptedInput(
        Stream.value('\x03'),
        compact,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(
      compact.toString(),
      contains('Name (Optional, maximum 3 graphemes).'),
    );
    expect(compact.toString(), contains('Enter submits; F1 opens help.'));
    expect(compact.toString(), isNot(contains('Home/End go to boundaries')));

    final expanded = StringBuffer();
    await projectionTextInput(
      'Name',
      instructions: InstructionDisplay.expanded,
    ).prompt(
      source: ScriptedInput(
        Stream.value('\x03'),
        expanded,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(expanded.toString(), contains('Home/End go to boundaries'));

    final hidden = StringBuffer();
    await projectionTextInput(
      'Name',
      required: true,
      instructions: InstructionDisplay.hidden,
    ).prompt(
      source: ScriptedInput(
        Stream.value('\x03'),
        hidden,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(hidden.toString(), contains('Name (Required).'));
    expect(hidden.toString(), contains('F1 opens help.'));
    expect(hidden.toString(), contains('Enter submits; F1 opens help.'));
  });

  test(
    'full help is additive, accurate, and restores rich draft and caret',
    () async {
      final output = StringBuffer();
      final transcript = TextInputTranscript();
      final result =
          await projectionTextInput(
            'Name',
            maxLength: 3,
            supplementaryHelp: ['Names are shown to collaborators.'],
          ).prompt(
            source: ScriptedInput(
              Stream.value('ab\x1b[D\x1bOP\x1bX\r'),
              output,
              outputProfile: _richProfile,
              transcript: transcript,
            ),
            mode: PromptMode.rich,
          );

      expect((result as Accepted<String>).value, 'aXb');
      final text = output.toString();
      expect(text, contains('Restrictions:'));
      expect(text, contains('Shortcuts:'));
      expect(
        text.indexOf('Restrictions:'),
        lessThan(text.indexOf('Shortcuts:')),
      );
      expect(text, contains('Home/End'));
      expect(text, contains('maximum 3 graphemes'));
      expect(text, contains('Names are shown to collaborators.'));
      expect(
        transcript.events.map((event) => event.kind),
        contains(TextInputPresentationEventKind.help),
      );
      expect(transcript.currentView!.text, 'aXb');
      expect(transcript.currentView!.caret, 2);
    },
  );

  test('linear transcript help is reviewable and keeps validation draft and command semantics', () async {
    final output = StringBuffer();
    final transcript = TextInputTranscript();
    final result =
        await projectionTextInput(
          'Name',
          validate: (value) => value == 'ok' ? null : 'Enter ok',
          instructions: InstructionDisplay.hidden,
          supplementaryHelp: ['Use your usual name.'],
        ).prompt(
          source: ScriptedInput(
            Stream.value(
              '/help\rno\r\x01\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~\x1b[3~ok\r',
            ),
            output,
            transcript: transcript,
          ),
          mode: PromptMode.linear,
        );

    expect((result as Accepted<String>).value, 'ok');
    final text = output.toString();
    expect(text, contains('Restrictions:'));
    expect(text, contains('Commands:'));
    expect(text.indexOf('Restrictions:'), lessThan(text.indexOf('Commands:')));
    expect(text, contains('Use your usual name.'));
    expect(text, contains('Identified paste is literal'));
    expect(text, contains('Enter ok'));
    expect(
      transcript.events.map((event) => event.kind),
      containsAll([
        TextInputPresentationEventKind.help,
        TextInputPresentationEventKind.validation,
      ]),
    );
  });

  test('help keeps source line breaks and still escapes other controls', () async {
    final output = StringBuffer();
    await projectionTextInput(
      'Name',
      supplementaryHelp: const [
        'Names are shown to collaborators.',
        'Tab\there and \x1b escape.',
        'First\r\nsecond.',
      ],
    ).prompt(
      source: ScriptedInput(
        Stream.value('\x1bOP\x03'),
        output,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );

    final text = output.toString();
    // A source line break is document structure, so each paragraph reaches the
    // terminal as a real line instead of the `\u{000A}` spelling.
    expect(text, contains('  - Names are shown to collaborators.\n  - Tab'));
    expect(text, contains('  - First\n  - second.'));
    expect(text, isNot(contains(r'\u{000A}')));
    // Controls that are content rather than structure keep their visible
    // spelling, so help never emits a live tab or escape.
    expect(text, contains(r'Tab\u{0009}here and \u{001B} escape.'));
  });

  test('help preserves interruption and EOF outcomes', () async {
    for (final entry in <({String keys, Matcher matcher})>[
      (keys: '\x1bOP\x03', matcher: isA<Interrupted<String>>()),
      (keys: '\x1bOP', matcher: isA<InputEnded<String>>()),
    ]) {
      final result = await projectionTextInput('Name').prompt(
        source: ScriptedInput(
          Stream.value(entry.keys),
          StringBuffer(),
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );
      expect(result, entry.matcher);
    }
  });
}
