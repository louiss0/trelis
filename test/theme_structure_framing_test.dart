import 'dart:async';
import 'dart:io';

import 'package:trelis/trelis.dart';
import 'package:trelis/src/text_measurement.dart';
import 'package:test/test.dart';

import 'support/structural_theme_fixture.dart';
import 'theme_matrix_cases.dart';

/// Verification of the rail and branch grammars on every distinct render path.
///
/// Behavior, accepted values, input bindings and outcomes are covered by the
/// per-theme acceptance matrices. These tests assert the presentation contract
/// instead: a rail or branch theme frames the stage it renders, an unframed
/// theme does not, the prefix is measured as part of the width, ASCII and
/// Unicode are chosen by capability, and palette overrides style the frame
/// without changing the accepted answer.

const _railStart = '│ ';
const _railEnd = '└ ';
const _branchStart = '├ ';
const _asciiRailStart = '| ';
const _asciiRailEnd = r'\ ';
const _asciiBranchStart = '+-';
const _asciiBranchEnd = r'\-';

OutputProfile _profile(
  PromptMode mode, {
  bool ascii = false,
  int columns = 80,
  bool styled = false,
}) => mode == PromptMode.rich
    ? OutputProfile(
        cursor: CapabilitySupport.supported,
        styles: styled
            ? CapabilitySupport.supported
            : CapabilitySupport.automatic,
        colorDepth: styled ? ColorDepth.rgb : ColorDepth.automatic,
        geometry: OutputGeometry.fixed(columns: columns, rows: 20),
        glyphs: ascii ? GlyphSet.ascii : GlyphSet.unicode,
      )
    : OutputProfile(
        styles: styled
            ? CapabilitySupport.supported
            : CapabilitySupport.automatic,
        colorDepth: styled ? ColorDepth.rgb : ColorDepth.automatic,
        geometry: OutputGeometry.fixed(columns: columns, rows: 20),
        glyphs: ascii ? GlyphSet.ascii : GlyphSet.automatic,
      );

ScriptedThemeFixture _scripted(
  PromptMode mode,
  String data,
  StringSink out, {
  bool ascii = false,
  int columns = 80,
  bool styled = false,
}) => ScriptedThemeFixture(
  Stream.value(data),
  out,
  outputProfile: _profile(mode, ascii: ascii, columns: columns, styled: styled),
);

StructuralTheme _theme(
  PromptStructure structure,
  PromptMode mode,
  ScriptedThemeFixture fixture,
) => structuralThemeForIO(
  structure,
  mode,
  input: fixture.input,
  output: fixture.output,
  profile: fixture.outputProfile,
  resizeObserver: fixture.resizeObserver,
);

/// Splits output into display lines, dropping carriage returns a rich repaint
/// leaves at the start of a repainted row.
List<String> _lines(String text) => [
  for (final line in text.split('\n'))
    if (line.isNotEmpty) line.replaceFirst(RegExp(r'^\r+'), ''),
];

/// Asserts that [text] opens with [start] and, when [closes] is set, ends a
/// framed block with [end].
void _expectFramed(
  String text, {
  required String start,
  required String end,
  bool closes = true,
}) {
  final lines = _lines(text);
  expect(lines, isNotEmpty);
  expect(
    text,
    startsWith(start),
    reason: 'the first framed line opens the structure',
  );
  if (closes) {
    expect(text, contains(end), reason: 'a compact hint closes the structure');
  }
}

/// Asserts that [text] keeps every line inside [columns] display cells.
void _expectFitsWidth(String text, int columns) {
  for (final line in _lines(text)) {
    expect(
      TextDisplayMap(line).cellWidth,
      lessThanOrEqualTo(columns),
      reason: 'framed line "$line" must fit $columns columns',
    );
  }
}

typedef _Case = ThemeMatrixCase;

/// The consolidated matrix case table already describes every public
/// component once and runs it through the real theme-instance route.
List<_Case> _cases() => themeMatrixCases(pickerBase: () => _pickerBase);

/// A directory the picker cases browse; created once for the file tree.
late String _pickerBase;

void main() {
  late Directory pickerDirectory;

  setUpAll(() async {
    pickerDirectory = await Directory.systemTemp.createTemp('structure-');
    await File('${pickerDirectory.path}${Platform.pathSeparator}answer.txt')
        .writeAsString('data');
    _pickerBase = pickerDirectory.path;
  });

  tearDownAll(() => pickerDirectory.delete(recursive: true));

  for (final mode in [PromptMode.linear, PromptMode.rich]) {
    group('RailTheme frames every component / ${mode.name}', () {
      for (final testCase in _cases()) {
        test(testCase.name, () async {
          final out = StringBuffer();
          final fixture = _scripted(mode, testCase.answerFor(mode), out);
          final result = await testCase.run(
            structuralThemeForIO(
              PromptStructure.rail,
              mode,
              input: fixture.input,
              output: fixture.output,
              profile: fixture.outputProfile,
              resizeObserver: fixture.resizeObserver,
            ),
          );
          expect(result, isNot(isA<Unavailable<Object?>>()));
          if (mode == PromptMode.rich) {
            _expectFramed(
              out.toString(),
              start: _railStart,
              end: _railEnd,
              closes: false,
            );
          } else {
            _expectFramed(
              out.toString(),
              start: _asciiRailStart,
              end: _asciiRailEnd,
              closes: false,
            );
            expect(
              out.toString(),
              isNot(contains('│')),
              reason: 'automatic glyph support falls back to ASCII',
            );
          }
        });
      }
    });

    group('BranchTheme frames every component / ${mode.name}', () {
      for (final testCase in _cases()) {
        test(testCase.name, () async {
          final out = StringBuffer();
          final result = await _branchRun(testCase, mode, out);
          expect(result, isNot(isA<Unavailable<Object?>>()));
          if (mode == PromptMode.rich) {
            _expectFramed(
              out.toString(),
              start: _branchStart,
              end: _railEnd,
              closes: false,
            );
          } else {
            _expectFramed(
              out.toString(),
              start: _asciiBranchStart,
              end: _asciiBranchEnd,
              closes: false,
            );
            expect(out.toString(), isNot(contains('├')));
          }
        });
      }
    });
  }

  group('PlainTheme stays unframed', () {
    for (final mode in [PromptMode.linear, PromptMode.rich]) {
      test('TextInput / ${mode.name}', () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.plain,
          mode,
          _scripted(mode, 'Ada\r', out, ascii: true),
        ).textInput('Name').prompt();
        for (final glyph in [
          _railStart.trim(),
          _railEnd.trim(),
          _branchStart.trim(),
          _asciiRailStart.trim(),
          _asciiRailEnd.trim(),
          _asciiBranchStart,
        ]) {
          expect(out.toString(), isNot(contains(glyph)));
        }
      });
    }
  });

  group('structure width and carets', () {
    test('a narrow rail keeps every framed line inside the declared width', () async {
      final out = StringBuffer();
      await _theme(
            PromptStructure.rail,
            PromptMode.rich,
            _scripted(PromptMode.rich, 'Ada\r', out, columns: 28),
          )
          .textInput(
            'A deliberately long label that must wrap inside a narrow terminal',
          )
          .prompt();
      _expectFitsWidth(
        out
            .toString()
            .split('\n')
            .where((line) => !line.contains('[2K'))
            .join('\n'),
        28,
      );
    });

    test('a narrow branch keeps wrapping inside the declared width', () async {
      final out = StringBuffer();
      await _theme(
        PromptStructure.branch,
        PromptMode.rich,
        _scripted(PromptMode.rich, '\r', out, columns: 30),
      ).select<String>('Pick', [
        Choice('a', 'A very long choice label that needs wrapping'),
      ]).prompt();
      _expectFitsWidth(
        out
            .toString()
            .split('\n')
            .where((line) => !line.contains('[2K'))
            .join('\n'),
        30,
      );
    });

    test(
      'the rich editable row keeps the rail prefix and the caret anchor',
      () async {
        final out = StringBuffer();
        await _theme(
          PromptStructure.rail,
          PromptMode.rich,
          _scripted(PromptMode.rich, 'Ada\r', out),
        ).textInput('Name').prompt();
        expect(out.toString(), contains('\r\x1b[2K$_railStart'));
        expect(out.toString(), contains('\x1b[s'));
        expect(out.toString(), contains('\x1b[u'));
      },
    );
  });

  group('structure stage help and protected content', () {
    test('rail help keeps the structure grammar in linear mode', () async {
      final out = StringBuffer();
      await _theme(
        PromptStructure.rail,
        PromptMode.linear,
        _scripted(PromptMode.linear, '/help\rAda\r', out),
      ).textInput('Name').prompt();
      expect(out.toString(), contains('Help:'));
      expect(out.toString(), contains(_asciiRailStart));
    });

    test('branch help keeps the structure grammar in rich mode', () async {
      final out = StringBuffer();
      await _theme(
        PromptStructure.branch,
        PromptMode.rich,
        _scripted(PromptMode.rich, '\x1bOP\x1bAda\r', out),
      ).textInput('Name').prompt();
      expect(out.toString(), contains('Help:'));
      expect(out.toString(), contains(_branchContinue));
    });

    test(
      'a protected validation message keeps its spelling inside the frame',
      () async {
        final out = StringBuffer();
        final result =
            await _theme(
                  PromptStructure.rail,
                  PromptMode.linear,
                  _scripted(PromptMode.linear, 'Bob\r\x7f\x7f\x7fAda\r', out),
                )
                .textInput(
                  'Name',
                  validate: (value) =>
                      value == 'Ada' ? null : 'Name must be Ada\u0007.',
                )
                .prompt();
        expect((result as Accepted<String>).value, 'Ada');
        expect(out.toString(), contains('Name must be Ada\\u{0007}.'));
        expect(out.toString(), contains(_asciiRailStart));
      },
    );

    test(
      'the compact hint closes the rail before the accepted summary',
      () async {
        final out = StringBuffer();
        final result = await _theme(
          PromptStructure.rail,
          PromptMode.linear,
          _scripted(PromptMode.linear, 'yes\r', out),
        ).confirm('Decision').prompt();
        expect((result as Accepted<bool>).value, isTrue);
        expect(out.toString(), contains(_asciiRailEnd));
        expect(out.toString(), contains('Accepted: Yes.'));
      },
    );
  });

  group('structure palette overrides', () {
    test(
      'a custom palette styles the framed rail without changing the answer',
      () async {
        final out = StringBuffer();
        final result =
            await _theme(
                  PromptStructure.rail,
                  PromptMode.linear,
                  _scripted(PromptMode.linear, 'Ada\r', out, styled: true),
                )
                .textInput(
                  'Name',
                  colors: ComponentColors.palette(ColorThemes.midnightMint),
                )
                .prompt();
        expect((result as Accepted<String>).value, 'Ada');
        expect(out.toString(), contains('\x1b['));
        expect(out.toString(), contains(_asciiRailStart));
      },
    );

    test(
      'feedback keeps its lifecycle while gaining a structure prefix',
      () async {
        final out = StringBuffer();
        final spinner = await _theme(
          PromptStructure.branch,
          PromptMode.linear,
          _scripted(PromptMode.linear, '', out),
        ).spinner('Build').start();
        await spinner.finish(FeedbackOutcome.failed, detail: 'disk');
        expect(out.toString(), contains('failed: disk'));
        expect(out.toString(), contains(_asciiBranchStart));
      },
    );
  });
}

const _branchContinue = '│ ';

Future<Object?> _branchRun(
  _Case testCase,
  PromptMode mode,
  StringSink out,
) async {
  final fixture = _scripted(mode, testCase.answerFor(mode), out);
  return testCase.run(
    structuralThemeForIO(
      PromptStructure.branch,
      mode,
      input: fixture.input,
      output: fixture.output,
      profile: fixture.outputProfile,
      resizeObserver: fixture.resizeObserver,
    ),
  );
}
