import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/choice_tracer.dart';
import 'package:trelis/src/color_resolution.dart';
import 'package:trelis/src/interaction_resolution.dart';
import 'package:trelis/src/state_help_presentation.dart';
import 'package:trelis/src/structural_theme_palettes.dart';
import 'package:trelis/src/text_input_tracer.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

/// Internal-seam evidence for the Box adaptive defaults.
///
/// The public static factories stay on `ColorThemes.terminalDefault` until the
/// coordinated cutover; these tests exercise a real component through the
/// theme-owned tracer with the authored Box light/dark defaults injected.
void main() {
  test(
    'a Box text input renders the light default through the internal seam',
    () async {
      final output = StringBuffer();
      final tracer = ThemeTextInputTracer(
        'Project name',
        io: IoEnvironment.scripted(
          input: Stream.value('Ada\r'),
          output: output,
          profile: _rgbProfile,
        ),
        structure: PromptStructure.box,
        palettes: StructuralThemePalettes.box.defaults,
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        themeColors: const ColorPreferences(
          background: BackgroundPreference.light,
        ),
      );

      final result = await tracer.prompt();

      expect((result as Accepted<String>).value, 'Ada');
      final text = output.toString();
      expect(text, contains('┌'));
      expect(text, contains('└'));
      // Warm-ink foreground and rust border are painted on the terminal default
      // surface, never on a whole-screen background.
      expect(text, contains('\x1b[38;2;51;41;31;49m'));
      expect(text, contains('\x1b[38;2;122;102;80;49m'));
      expect(text, isNot(contains('\x1b[48;2;')));
      expect(text, contains('F1'));
    },
  );

  test(
    'a Box text input renders the dark default through the internal seam',
    () async {
      final output = StringBuffer();
      final tracer = ThemeTextInputTracer(
        'Project name',
        io: IoEnvironment.scripted(
          input: Stream.value('Ada\r'),
          output: output,
          profile: _rgbProfile,
        ),
        structure: PromptStructure.box,
        palettes: StructuralThemePalettes.box.defaults,
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        themeColors: const ColorPreferences(
          background: BackgroundPreference.dark,
        ),
      );

      expect((await tracer.prompt() as Accepted<String>).value, 'Ada');
      final text = output.toString();
      expect(text, contains('\x1b[38;2;243;233;220;49m'));
      expect(text, contains('\x1b[38;2;156;132;110;49m'));
      expect(text, isNot(contains('\x1b[48;2;')));
      _expectHintBelowContent(text, '└');
    },
  );

  test(
    'a real Box choice renders focus, selection and default independently',
    () async {
      final output = StringBuffer();
      final tracer = ThemeChoiceTracer<String>(
        'Choose features',
        _choices,
        io: IoEnvironment.scripted(
          input: Stream.value('\r'),
          output: output,
          profile: _rgbProfile,
        ),
        structure: PromptStructure.box,
        palettes: StructuralThemePalettes.box.defaults,
        defaultValues: const ['starter'],
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        themeColors: const ColorPreferences(
          background: BackgroundPreference.dark,
        ),
      );

      final result = await tracer.prompt();

      expect((result as Accepted<List<String>>).value, ['starter']);
      final text = output.toString();
      expect(text, contains('┌'));
      expect(text, contains('└'));
      expect(text, contains('[focused]'));
      expect(text, contains('[default]'));
      expect(text, contains('[checked]'));
      expect(text, contains('[unchecked]'));
      expect(text, contains('Not provisioned'));
      expect(text, contains('Enter submits'));
      expect(text, contains('F1'));
      // The focused row uses the dark rust accent on the default surface.
      expect(text, contains('\x1b[38;2;232;135;90;49m'));
      expect(text, isNot(contains('\x1b[48;2;')));
      _expectHintBelowContent(text, '└');
    },
  );

  test(
    'a light Box choice paints its rust accent on the default surface',
    () async {
      final output = StringBuffer();
      final tracer = ThemeChoiceTracer<String>(
        'Choose features',
        _choices,
        io: IoEnvironment.scripted(
          input: Stream.value('\r'),
          output: output,
          profile: _rgbProfile,
        ),
        structure: PromptStructure.box,
        palettes: StructuralThemePalettes.box.defaults,
        defaultValues: const ['starter'],
        interaction: const InteractionPreferences(mode: PromptMode.rich),
        themeColors: const ColorPreferences(
          background: BackgroundPreference.light,
        ),
      );

      expect((await tracer.prompt() as Accepted<List<String>>).value, [
        'starter',
      ]);
      final text = output.toString();
      expect(text, contains('\x1b[38;2;166;69;38;49m'));
      expect(text, contains('\x1b[38;2;51;41;31;49m'));
      expect(text, isNot(contains('\x1b[48;2;')));
      _expectHintBelowContent(text, '└');
    },
  );

  test('a Box choice keeps its structure and markers without colour', () async {
    final output = StringBuffer();
    final tracer = ThemeChoiceTracer<String>(
      'Choose features',
      _choices,
      io: IoEnvironment.scripted(
        input: Stream.value('\r'),
        output: output,
        profile: OutputProfile(
          cursor: CapabilitySupport.supported,
          styles: CapabilitySupport.supported,
          colorDepth: ColorDepth.none,
          geometry: OutputGeometry.fixed(columns: 40, rows: 12),
          glyphs: GlyphSet.ascii,
        ),
      ),
      structure: PromptStructure.box,
      palettes: StructuralThemePalettes.box.defaults,
      defaultValues: const ['starter'],
      interaction: const InteractionPreferences(mode: PromptMode.rich),
      themeColors: const ColorPreferences(
        background: BackgroundPreference.light,
      ),
    );

    final result = await tracer.prompt();

    expect((result as Accepted<List<String>>).value, ['starter']);
    final text = output.toString();
    expect(text, contains('+---'));
    expect(text, contains('[focused]'));
    expect(text, contains('[default]'));
    expect(text, contains('[checked]'));
    expect(text, contains('[unchecked]'));
    expect(text, contains('Not provisioned'));
    expect(text, contains('F1'));
    _expectHintBelowContent(text, '+');
    expect(text, isNot(contains('\x1b[3')));
    expect(text, isNot(contains('\x1b[4')));
    expect(text, isNot(contains('\x1b[?1049h')));
    for (final line in _plainLines(text)) {
      expect(line.length, lessThanOrEqualTo(40), reason: line);
    }
  });

  test(
    'Box state glyphs keep focus, selection, default and status separate',
    () {
      final row = ChoicePresentation(
        label: 'Starter',
        focused: true,
        checked: true,
        isDefault: true,
      );
      final ascii = row.markers(glyphs: StateGlyphs.ascii);
      expect(ascii.focus, '>');
      expect(ascii.selection, 'x');
      expect(ascii.defaultMarker, 'D');
      final plain = ChoicePresentation(
        label: 'Library',
        checked: false,
      ).markers(glyphs: StateGlyphs.ascii);
      expect(plain.selection, '-');
      expect(plain.focus, ' ');
      expect(
        renderStatus(
          Status.warning,
          'Not provisioned',
          glyphs: StateGlyphs.ascii,
        ),
        '! Warning: Not provisioned',
      );
    },
  );
}

/// The compact hint closes the active content after the frame's bottom rule.
void _expectHintBelowContent(String text, String bottomRule) {
  final primary = text.indexOf('F1 opens help.');
  final hint = primary >= 0 ? primary : text.indexOf('F1 help');
  expect(hint, greaterThan(0));
  final bottom = text.lastIndexOf(bottomRule, hint);
  expect(bottom, greaterThan(0));
  expect(bottom, lessThan(hint));
}

List<String> _plainLines(String text) => [
  for (final line in text.split('\n'))
    line.replaceAll(RegExp(r'\x1b\[[0-9;?]*[a-zA-Z]'), ''),
];

final _choices = <Choice<String>>[
  Choice('starter', 'Starter'),
  Choice('library', 'Library'),
  Choice('legacy', 'Legacy', disabledReason: 'Not provisioned'),
];

final _rgbProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  styles: CapabilitySupport.supported,
  colorDepth: ColorDepth.rgb,
  geometry: OutputGeometry.fixed(columns: 60, rows: 12),
  glyphs: GlyphSet.unicode,
);
