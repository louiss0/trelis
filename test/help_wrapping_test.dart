import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';

import 'support/projection_text_input_fixture.dart';

OutputProfile _profile({required bool rich}) => OutputProfile(
  cursor: rich ? CapabilitySupport.supported : CapabilitySupport.automatic,
  geometry: OutputGeometry.fixed(columns: 72, rows: 20),
  glyphs: GlyphSet.unicode,
);

List<String> _rows(String output) => [
  for (final row
      in output
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split(RegExp(r'[\r\n]')))
    if (row.trim().isNotEmpty) row,
];

void main() {
  test('inline help wraps at sentence and word boundaries', () async {
    final output = StringBuffer();
    await projectionTextInput('Name').prompt(
      source: ScriptedInput(
        Stream.value('Ada\n'),
        output,
        outputProfile: _profile(rich: false),
      ),
      mode: PromptMode.linear,
    );

    final rows = _rows(output.toString());
    expect(
      rows,
      contains(
        'Left/Right move; Home/End go to boundaries; Backspace/Delete erase;',
      ),
    );
    expect(rows, contains('Enter submits.'));
    expect(
      rows,
      contains('/help opens help. Escape cancels; Ctrl+C interrupts.'),
    );
    expect(rows, isNot(anyElement(endsWith(' En'))));
    expect(rows, isNot(anyElement(startsWith('ter submits.'))));
  });

  test('decorated inline help wraps at sentence and word boundaries', () async {
    for (final structure in [PromptStructure.line, PromptStructure.box]) {
      final output = StringBuffer();
      await projectionTextInput('Name', structure: structure).prompt(
        source: ScriptedInput(
          Stream.value('Ada\n'),
          output,
          outputProfile: _profile(rich: false),
        ),
        mode: PromptMode.linear,
      );

      final rows = _rows(output.toString());
      expect(
        rows,
        contains(
          '  Left/Right move; Home/End go to boundaries; Backspace/Delete erase;',
        ),
        reason: '${structure.name} keeps the first sentence on word boundaries',
      );
      expect(rows, contains('  Enter submits.'));
      expect(
        rows,
        contains('  /help opens help. Escape cancels; Ctrl+C interrupts.'),
      );
      expect(rows, isNot(anyElement(endsWith(' En'))));
      expect(rows, isNot(anyElement(startsWith('  ter submits.'))));
    }
  });

  test(
    'rich single-line guidance is repainted below the editable row',
    () async {
      final output = StringBuffer();
      await projectionTextInput('Name').prompt(
        source: ScriptedInput(
          Stream.value('Ada\r'),
          output,
          outputProfile: _profile(rich: true),
          supportsRich: true,
        ),
        mode: PromptMode.rich,
      );

      final text = output.toString();
      final editableRow = text.indexOf('\x1b[2K>');
      final guidance = text.indexOf('Left/Right move;');
      expect(editableRow, isNonNegative);
      expect(guidance, greaterThan(editableRow));
      expect(text.indexOf('Name (Optional).'), lessThan(editableRow));
    },
  );

  test('rich multiline guidance is repainted below the editable row', () async {
    final output = StringBuffer();
    await TerminalSession.run(
      (session) => promptProjectionMultilineWithSession(
        session,
        label: 'Notes',
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(
        Stream.value('line1\rline2\t\r'),
        output,
        outputProfile: _profile(rich: true),
        supportsRich: true,
      ),
      mode: PromptMode.rich,
    );

    final text = output.toString();
    final editableRow = text.indexOf('Line 1:');
    final guidance = text.indexOf('Enter inserts a newline;');
    expect(editableRow, isNonNegative);
    expect(guidance, greaterThan(editableRow));
    expect(text.indexOf('Notes (Optional).'), lessThan(editableRow));
    expect(
      _rows(text),
      contains(
        '> Tab selects Finish or Insert tab; Enter activates the action.',
      ),
    );
  });

  test('detailed help uses the same sentence-aware wrapping', () async {
    final output = StringBuffer();
    await projectionTextInput('Name').prompt(
      source: ScriptedInput(
        Stream.value('ab\x1bOP\x1b\r'),
        output,
        outputProfile: _profile(rich: true),
        supportsRich: true,
      ),
      mode: PromptMode.rich,
    );

    final rows = _rows(output.toString());
    expect(rows, contains('Help: TextInput'));
    expect(rows, contains('Restrictions:'));
    expect(rows, contains('  - An empty value is allowed.'));
    expect(rows, contains('Shortcuts:'));
    expect(rows, contains('  Left/Right        Move caret'));
    expect(rows, contains('  Enter             Submit'));
    expect(rows, contains('  Escape            Dismiss help or cancel'));
    expect(rows, isNot(anyElement(startsWith('ter submits.'))));
  });
}
