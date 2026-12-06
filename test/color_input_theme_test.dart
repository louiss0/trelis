import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

final _asciiProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
  glyphs: GlyphSet.ascii,
);

final _narrowProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 30, rows: 30),
  glyphs: GlyphSet.ascii,
);

Future<(PromptResult<ColorValue?>, String)> _run({
  required String keys,
  required PromptStructure structure,
  OutputProfile? profile,
  PromptMode mode = PromptMode.rich,
}) async {
  final out = StringBuffer();
  final result = await TerminalSession.run(
    (session) => promptProjectionColorInputWithSession(
      session,
      label: 'Color',
      colors: ColorThemes.terminalDefault,
      structure: structure,
    ),
    source: ScriptedInput(
      Stream.value(keys),
      out,
      outputProfile: mode == PromptMode.rich
          ? (profile ?? _richProfile)
          : const OutputProfile(),
    ),
    mode: mode,
  );
  return (result, out.toString());
}

const f2 = '\x1bOQ';
const tab = '\t';

/// Strips ANSI escape sequences so width assertions measure visible cells.
String visible(String line) =>
    line.replaceAll(RegExp(r'\x1b\[[0-9;]*[A-Za-z]'), '').replaceAll('\r', '');

void main() {
  group('rich cell rendering across all 15 structural themes', () {
    for (final structure in PromptStructure.values) {
      test(
        '${structure.name} renders framed cells, cue and F2 guidance',
        () async {
          final (result, transcript) = await _run(
            keys: '${f2}255${tab}128${tab}0\r',
            structure: structure,
          );
          expect(result, isA<Accepted<ColorValue?>>());
          final value =
              (result as Accepted<ColorValue?>).value! as RgbColorValue;
          expect(value.r, closeTo(255, 1e-9));
          expect(value.g, closeTo(128, 1e-9));
          // The framed cells row marks the focused cell.
          expect(transcript, contains('[>'));
          // The active-format cue announces the focused cell.
          expect(transcript, contains('RGB'));
          expect(transcript, contains('red'));
          // The compact hint advertises F2 mode switching and F1 help.
          expect(transcript, contains('F2'));
          expect(transcript, contains('F1'));
          // Live preview rows render below the cells.
          expect(transcript, contains('rgb(255 128 0)'));
        },
      );
    }
  });

  test('ascii glyph profile renders ascii focus markers', () async {
    final (result, transcript) = await _run(
      keys: '${f2}255${tab}128${tab}0\r',
      structure: PromptStructure.rail,
      profile: _asciiProfile,
    );
    expect(result, isA<Accepted<ColorValue?>>());
    expect(transcript, contains('[>'));
    expect(transcript, isNot(contains('→')));
  });

  test('unicode profile renders unicode focus markers', () async {
    final (result, transcript) = await _run(
      keys: '${f2}255${tab}128${tab}0\r',
      structure: PromptStructure.rail,
      profile: OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 100, rows: 30),
        glyphs: GlyphSet.unicode,
      ),
    );
    expect(result, isA<Accepted<ColorValue?>>());
    expect(transcript, contains('→'));
  });

  test('narrow terminal never overflows the declared width', () async {
    final (result, transcript) = await _run(
      keys: '${f2}255${tab}128${tab}0\r',
      structure: PromptStructure.rail,
      profile: _narrowProfile,
    );
    expect(result, isA<Accepted<ColorValue?>>());
    // Every terminal row in the live region is rewritten erase-first
    // (\x1b[2K), so treating each erase as a row boundary reconstructs
    // per-row visible content despite cursor-save/restore positioning.
    final rowTranscript = transcript.replaceAll('\x1b[2K', '\n');
    for (final line in rowTranscript.split('\n')) {
      final clean = visible(line);
      expect(
        clean.length,
        lessThanOrEqualTo(30),
        reason: 'row overflows 30 columns: ${clean.codeUnits}',
      );
    }
  });

  test(
    'hsl cells render their own cue and assemble with percent signs',
    () async {
      final (result, transcript) = await _run(
        keys: '$f2${f2}200${tab}50${tab}40\r',
        structure: PromptStructure.plain,
      );
      final value = (result as Accepted<ColorValue?>).value! as HslColorValue;
      expect(value.source, 'hsl(200 50% 40%)');
      expect(transcript, contains('HSL'));
      expect(transcript, contains('hue'));
    },
  );

  test(
    'linear /rgb flow renders under enclosing and plain structures',
    () async {
      for (final structure in [PromptStructure.box, PromptStructure.plain]) {
        final (result, transcript) = await _run(
          keys: '/rgb\r255\r128\r0\r\r',
          structure: structure,
          mode: PromptMode.linear,
        );
        final value = (result as Accepted<ColorValue?>).value! as RgbColorValue;
        expect(value.r, closeTo(255, 1e-9));
        expect(transcript, contains('red'));
      }
    },
  );

  test('linear /help output is the structured menu in linear mode', () async {
    final (result, transcript) = await _run(
      keys: '/help\r/cancel\r',
      structure: PromptStructure.minimal,
      mode: PromptMode.linear,
    );
    expect(result, isA<Cancelled<ColorValue?>>());
    expect(transcript, contains('Restrictions:'));
    expect(transcript, contains('/rgb'));
    expect(transcript, contains('/hsl'));
  });
}
