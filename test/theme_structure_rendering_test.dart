import 'dart:async';

import 'package:trelis/trelis.dart';
import 'package:test/test.dart';

import 'support/structural_theme_fixture.dart';

final _syntheticRichProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
  glyphs: GlyphSet.unicode,
);

/// A 72-column Unicode profile, so a pinned line actually wraps.
final _wrappedProfile = OutputProfile(
  geometry: OutputGeometry.fixed(columns: 72, rows: 20),
  glyphs: GlyphSet.unicode,
);

ScriptedThemeFixture _scriptedInput(
  PromptMode mode,
  Stream<String> input,
  StringSink output, {
  OutputProfile? profile,
}) => ScriptedThemeFixture(
  input,
  output,
  outputProfile:
      profile ??
      (mode == PromptMode.rich ? _syntheticRichProfile : const OutputProfile()),
);

StructuralTheme _theme(
  PromptStructure structure,
  PromptMode mode,
  Stream<String> input,
  StringSink output, {
  OutputProfile? profile,
}) => structuralThemeFor(
  structure,
  mode,
  _scriptedInput(mode, input, output, profile: profile),
);

void main() {
  group('linear TextInput output keeps its end-state bytes', () {
    // These are the exact end-state projection bytes for the merged rail and
    // branch themes. A prefix grammar is
    // a byte contract, not a `contains('|')` property: the guidance continues
    // the spine and only the command hint closes it, and a later enclosure
    // change must never turn that into `guidance-closes` plus a reopened line.
    Future<String> render(
      PromptStructure structure,
      OutputProfile profile,
    ) async {
      final out = StringBuffer();
      await _theme(
        structure,
        PromptMode.linear,
        Stream.value('Ada\n'),
        out,
        profile: profile,
      ).textInput('Name').prompt();
      return out.toString();
    }

    test('RailTheme / automatic glyphs', () async {
      expect(
        await render(PromptStructure.rail, const OutputProfile()),
        '''| Name (Optional).\n| Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. /help opens help. Escape cancels; Ctrl+C interrupts.\n\\ Exact /help and /cancel are commands. Quote a command with a backslash; double a leading backslash to enter one. Identified paste is literal.\n| Current text: \n\\ Cursor position: 0 of 0 graphemes.\n| Current text: A\n\\ Cursor position: 1 of 1 graphemes.\n| Current text: Ad\n\\ Cursor position: 2 of 2 graphemes.\n| Current text: Ada\n\\ Cursor position: 3 of 3 graphemes.\n\n''',
      );
    });

    test('RailTheme / wrapped Unicode', () async {
      expect(
        await render(PromptStructure.rail, _wrappedProfile),
        '''│ Name (Optional).\n│ Left/Right move; Home/End go to boundaries; Backspace/Delete erase;\n│ Enter submits.\n│ /help opens help. Escape cancels; Ctrl+C interrupts.\n│ Exact /help and /cancel are commands.\n│ Quote a command with a backslash; double a leading backslash to enter\n│ one.\n└ Identified paste is literal.\n│ Current text: \n└ Cursor position: 0 of 0 graphemes.\n│ Current text: A\n└ Cursor position: 1 of 1 graphemes.\n│ Current text: Ad\n└ Cursor position: 2 of 2 graphemes.\n│ Current text: Ada\n└ Cursor position: 3 of 3 graphemes.\n\n''',
      );
    });

    test('BranchTheme / automatic glyphs', () async {
      expect(
        await render(PromptStructure.branch, const OutputProfile()),
        '''+-Name (Optional).\n| Left/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. /help opens help. Escape cancels; Ctrl+C interrupts.\n\\-Exact /help and /cancel are commands. Quote a command with a backslash; double a leading backslash to enter one. Identified paste is literal.\n+-Current text: \n\\-Cursor position: 0 of 0 graphemes.\n+-Current text: A\n\\-Cursor position: 1 of 1 graphemes.\n+-Current text: Ad\n\\-Cursor position: 2 of 2 graphemes.\n+-Current text: Ada\n\\-Cursor position: 3 of 3 graphemes.\n\n''',
      );
    });

    test('BranchTheme / wrapped Unicode', () async {
      expect(
        await render(PromptStructure.branch, _wrappedProfile),
        '''├ Name (Optional).\n│ Left/Right move; Home/End go to boundaries; Backspace/Delete erase;\n│ Enter submits.\n│ /help opens help. Escape cancels; Ctrl+C interrupts.\n│ Exact /help and /cancel are commands.\n│ Quote a command with a backslash; double a leading backslash to enter\n│ one.\n└ Identified paste is literal.\n├ Current text: \n└ Cursor position: 0 of 0 graphemes.\n├ Current text: A\n└ Cursor position: 1 of 1 graphemes.\n├ Current text: Ad\n└ Cursor position: 2 of 2 graphemes.\n├ Current text: Ada\n└ Cursor position: 3 of 3 graphemes.\n\n''',
      );
    });

    test('PlainTheme / automatic glyphs', () async {
      expect(
        await render(PromptStructure.plain, const OutputProfile()),
        '''Name (Optional).\nLeft/Right move; Home/End go to boundaries; Backspace/Delete erase; Enter submits. /help opens help. Escape cancels; Ctrl+C interrupts.\nExact /help and /cancel are commands. Quote a command with a backslash; double a leading backslash to enter one. Identified paste is literal.\nCurrent text: \nCursor position: 0 of 0 graphemes.\nCurrent text: A\nCursor position: 1 of 1 graphemes.\nCurrent text: Ad\nCursor position: 2 of 2 graphemes.\nCurrent text: Ada\nCursor position: 3 of 3 graphemes.\n\n''',
      );
    });

    test('PlainTheme / wrapped Unicode', () async {
      expect(
        await render(PromptStructure.plain, _wrappedProfile),
        '''Name (Optional).\nLeft/Right move; Home/End go to boundaries; Backspace/Delete erase;\nEnter submits.\n/help opens help. Escape cancels; Ctrl+C interrupts.\nExact /help and /cancel are commands.\nQuote a command with a backslash; double a leading backslash to enter\none.\nIdentified paste is literal.\nCurrent text: \nCursor position: 0 of 0 graphemes.\nCurrent text: A\nCursor position: 1 of 1 graphemes.\nCurrent text: Ad\nCursor position: 2 of 2 graphemes.\nCurrent text: Ada\nCursor position: 3 of 3 graphemes.\n\n''',
      );
    });
  });

  group('RailTheme rendering', () {
    test(
      'TextInput / linear uses ASCII rail spine and closure by default',
      () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.rail,
          PromptMode.linear,
          Stream.value('Ada\n'),
          out,
        ).textInput('Name').prompt();
        final text = out.toString();
        expect(text, contains('Name'));
        expect(text, contains('|'));
        expect(text, contains(r'\'));
        expect(text, isNot(contains('│')));
      },
    );

    test(
      'TextInput / rich uses Unicode rail continuation when declared',
      () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.rail,
          PromptMode.rich,
          Stream.value('Ada\r'),
          out,
        ).textInput('Name').prompt();
        final text = out.toString();
        expect(text, contains('Name'));
        expect(text, contains('│'));
      },
    );

    test('PortInput / linear inherits TextInput rail rendering', () async {
      final out = StringBuffer();
      await _theme(
        PromptStructure.rail,
        PromptMode.linear,
        Stream.value('8080\n'),
        out,
      ).portInput('Port').prompt();
      expect(out.toString(), contains('|'));
    });
  });

  group('BranchTheme rendering', () {
    test(
      'TextInput / linear uses ASCII branch start and closure by default',
      () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.branch,
          PromptMode.linear,
          Stream.value('Ada\n'),
          out,
        ).textInput('Name').prompt();
        final text = out.toString();
        expect(text, contains('Name'));
        expect(text, contains('+-'));
        expect(text, contains(r'\-'));
        expect(text, isNot(contains('├')));
      },
    );

    test(
      'TextInput / rich uses Unicode branch continuation when declared',
      () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.branch,
          PromptMode.rich,
          Stream.value('Ada\r'),
          out,
        ).textInput('Name').prompt();
        final text = out.toString();
        expect(text, contains('Name'));
        expect(text, contains('│'));
      },
    );

    test('BranchTheme is distinct from RailTheme', () async {
      final railOut = StringBuffer();
      await _theme(
        PromptStructure.rail,
        PromptMode.linear,
        Stream.value('Ada\n'),
        railOut,
      ).textInput('Name').prompt();
      final branchOut = StringBuffer();
      await _theme(
        PromptStructure.branch,
        PromptMode.linear,
        Stream.value('Ada\n'),
        branchOut,
      ).textInput('Name').prompt();
      expect(railOut.toString(), isNot(branchOut.toString()));
      expect(branchOut.toString(), contains('+-'));
    });
  });

  group('PlainTheme remains unchanged', () {
    test('TextInput / linear keeps plain grammar', () async {
      final out = StringBuffer();
      await _theme(
        PromptStructure.plain,
        PromptMode.linear,
        Stream.value('Ada\n'),
        out,
      ).textInput('Name').prompt();
      final text = out.toString();
      expect(text, contains('Name'));
      expect(text, isNot(contains('│')));
      expect(text, isNot(contains('├')));
      expect(text, isNot(contains('| Left/Right')));
    });
  });
}
