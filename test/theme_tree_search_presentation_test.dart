import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/state_help_presentation.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

final _unicodeProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  glyphs: GlyphSet.unicode,
  geometry: OutputGeometry.fixed(columns: 100, rows: 20),
);

final _asciiProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  glyphs: GlyphSet.ascii,
  geometry: OutputGeometry.fixed(columns: 100, rows: 20),
);

List<String> _rows(String text) => text
    .split('\n')
    .where((line) => RegExp(r'\d+\.\s').hasMatch(line))
    .toList();

Future<String> _renderTree({
  required StateGlyphs glyphs,
  required String input,
  String? defaultValue,
}) async {
  final output = StringBuffer();
  await TerminalSession.run(
    (session) => promptProjectionTreeSelectWithSession<String>(
      session,
      label: 'Pick',
      nodes: [
        TreeNode('branch', 'Branch', children: [TreeNode('child', 'Child')]),
        TreeNode('leaf', 'Leaf'),
      ],
      defaultValue: defaultValue,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
      presentation: ChoicePresentationConfig(glyphs: glyphs),
    ),
    source: ScriptedInput(
      Stream.value(input),
      output,
      outputProfile: glyphs == StateGlyphs.ascii
          ? _asciiProfile
          : _unicodeProfile,
    ),
    mode: PromptMode.rich,
  );
  return output.toString();
}

void main() {
  test('tree disclosure uses a separate aligned position in Unicode', () async {
    final expanded = await _renderTree(
      glyphs: StateGlyphs.unicode,
      input: '\x1b',
      defaultValue: 'child',
    );
    final rows = _rows(expanded);
    expect(rows, hasLength(3));
    expect(rows[0], startsWith('▾'));
    expect(rows[1], startsWith(' '), reason: 'a leaf keeps a blank disclosure');
    expect(rows[2], startsWith(' '));
    // The restricted branch keeps its [!] marker beside the label, so its
    // label sits one marker-width right of the unrestricted leaf rows.
    expect(rows[1].indexOf('2.'), rows[0].indexOf('1.') - '[!]'.length);

    final collapsed = await _renderTree(
      glyphs: StateGlyphs.unicode,
      input: '\x1b',
    );
    expect(_rows(collapsed).first, startsWith('▸'));
  });

  test('order rows keep position, movement and locked reasons apart', () async {
    final output = StringBuffer();
    final result = await TerminalSession.run(
      (session) => promptProjectionOrderWithSession<String>(
        session,
        label: 'Order',
        choices: [
          Choice('a', 'Alpha'),
          Choice('b', 'Beta'),
          Choice('anchor', 'Anchor', disabledReason: 'protected'),
        ],
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
        presentation: const ChoicePresentationConfig(
          glyphs: StateGlyphs.ascii,
          restrictions: {3: ChoiceRestriction.locked},
        ),
      ),
      source: ScriptedInput(
        Stream.value(' \x1b[B\r\r'),
        output,
        outputProfile: _asciiProfile,
      ),
      mode: PromptMode.rich,
    );

    expect((result as Accepted<List<String>>).value, ['b', 'a', 'anchor']);
    final text = output.toString();
    expect(text, contains('Position 1 of 3'));
    expect(text, contains('Position 3 of 3'));
    expect(text, contains('(moving)'));
    expect(text, contains('[L]'));
    expect(text, contains('protected'));

    final helpOutput = StringBuffer();
    await TerminalSession.run(
      (session) => promptProjectionOrderWithSession<String>(
        session,
        label: 'Order',
        choices: [
          Choice('a', 'Alpha'),
          Choice('b', 'Beta'),
          Choice('anchor', 'Anchor', disabledReason: 'protected'),
        ],
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
        presentation: const ChoicePresentationConfig(
          restrictions: {3: ChoiceRestriction.locked},
        ),
      ),
      source: ScriptedInput(Stream.value('/help\r/cancel\r'), helpOutput),
      mode: PromptMode.linear,
    );
    expect(
      helpOutput.toString(),
      contains('Help: SortableSelect — Ordering the list'),
    );
    expect(helpOutput.toString(), contains('Ordering 3 identities.'));
    expect(helpOutput.toString(), contains('protected'));
  });

  test(
    'search and command results use themed focus, default and restrictions',
    () async {
      final searchOutput = StringBuffer();
      final cancelled = await TerminalSession.run(
        (session) => promptProjectionSearchWithSession<String>(
          session,
          label: 'Fruit',
          choices: [
            Choice('a', 'Apple', disabledReason: 'offline'),
            Choice('b', 'Banana'),
            Choice('c', 'Cherry'),
          ],
          defaultValue: 'b',
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
          presentation: const ChoicePresentationConfig(
            restrictions: {1: ChoiceRestriction.unavailable},
          ),
        ),
        source: ScriptedInput(Stream.value('\r1\r/cancel\r'), searchOutput),
        mode: PromptMode.linear,
      );
      expect(cancelled, isA<Cancelled<String>>());
      final searchText = searchOutput.toString();
      expect(searchText, contains('[!]'));
      expect(searchText, contains('offline'));
      expect(searchText, contains('→'));
      expect(searchText, contains('★'));
      expect(searchText, contains('Unavailable: offline.'));

      final commandOutput = StringBuffer();
      final accepted = await TerminalSession.run(
        (session) => promptProjectionSearchWithSession<String>(
          session,
          label: 'Commands',
          choices: [Choice('open', 'Open file'), Choice('save', 'Save file')],
          colors: ColorThemes.terminalDefault,
          structure: PromptStructure.plain,
          presentation: const ChoicePresentationConfig(
            glyphs: StateGlyphs.ascii,
            selectedReference: 2,
          ),
        ),
        source: ScriptedInput(
          Stream.value('\r2\r'),
          commandOutput,
          outputProfile: _asciiProfile,
        ),
        mode: PromptMode.linear,
      );
      expect((accepted as Accepted<String>).value, 'save');
      expect(commandOutput.toString(), contains('(*)'));
      expect(commandOutput.toString(), contains('( )'));
    },
  );

  test('tree disclosure uses the portable ASCII pair', () async {
    final expanded = await _renderTree(
      glyphs: StateGlyphs.ascii,
      input: '\x1b',
      defaultValue: 'child',
    );
    final rows = _rows(expanded);
    expect(rows[0], startsWith('v'));
    expect(rows[1], startsWith(' '));

    final collapsed = await _renderTree(
      glyphs: StateGlyphs.ascii,
      input: '\x1b',
    );
    expect(_rows(collapsed).first, startsWith('>'));
  });
}
