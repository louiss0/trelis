import 'dart:io';

import 'package:test/test.dart';

/// Static seam-purity gate for the public native fixture routes.
///
/// The native fixture applications are the public native evidence seam: they
/// must exercise exported structural themes composed with declarative
/// `IoRecipe` values, never direct component constructors, internal session
/// relabelling, compatibility-barrel machinery or `package:trelis/src`
/// imports. Behavioral harnesses (Windows console, POSIX PTY, ConPTY) execute
/// these applications on real terminals; this test is the durable compile-time
/// guard that the applications stay at the public composition seam so hidden
/// machinery cannot become accidental API.
void main() {
  final fixtureFiles = Directory('test')
      .listSync()
      .whereType<File>()
      .where(
        (file) =>
            file.path.endsWith('_native_app.dart') ||
            file.path.endsWith('_console_app.dart'),
      )
      .toList();

  // The voiceover probe is a macOS screen-reader hint observation probe, not
  // a prompt or feedback fixture route; it intentionally observes internal
  // hint machinery and is out of scope for this gate.
  final routes = fixtureFiles
      .where((file) => !file.path.endsWith('voiceover_native_probe_app.dart'))
      .toList();

  // The numeric locale probe is deliberately scripted rather than native
  // because it needs controlled stream input, but it is still a public
  // fixture route and must stay at the same composition seam.
  final preferencesProbe = File('test/number_input_preferences_app.dart');
  if (preferencesProbe.existsSync()) routes.add(preferencesProbe);

  test('native fixture routes exist for representative migrated families', () {
    expect(
      routes.length,
      greaterThanOrEqualTo(20),
      reason: 'representative prompt and feedback fixture routes must exist',
    );
  });

  for (final file in routes) {
    test('${file.path} composes only the public seam', () {
      var source = file.readAsStringSync();

      // The text input compatibility spelling is only a shim delegating to
      // the public implementation; audit the implementation it delegates to.
      if (file.path.endsWith('text_input_native_app.dart')) {
        expect(source, contains('text_input_public_native_app.dart'));
        expect(source, isNot(contains('package:trelis/src')));
        return;
      }

      final imports = RegExp(
        r"^import '([^']+)';",
        multiLine: true,
      ).allMatches(source).map((match) => match.group(1)!).toList();
      for (final imported in imports) {
        expect(
          imported.startsWith('package:trelis/src'),
          isFalse,
          reason: '${file.path} must not import internal library $imported',
        );
        expect(
          imported,
          isNot(contains('compat_api')),
          reason: '${file.path} must not use the compatibility barrel',
        );
      }
      expect(
        imports,
        contains('package:trelis/trelis.dart'),
        reason: '${file.path} must compose through the public barrel',
      );

      // Direct legacy component constructors and internal session
      // relabelling are forbidden; prompts and feedback must come from
      // structural theme instances.
      for (final banned in [
        'TerminalSession',
        'ThemeSession',
        'usesNativeConsole',
        'SuppliedAnswer',
        'SuppliedTags',
        'ScriptedInput',
        'TerminalEnvironment',
        'instantiateIoRecipe',
        'nativeThemeDefault',
      ]) {
        expect(
          source,
          isNot(contains(banned)),
          reason: '${file.path} must not name internal seam $banned',
        );
      }
      for (final constructor in [
        'TextInput(',
        'Password(',
        'Multiline(',
        'Confirm(',
        'Checkbox(',
        'Toggle(',
        'Select(',
        'Radio(',
        'MultiSelect(',
        'TreeSelect(',
        'SortableSelect(',
        'Autocomplete(',
        'SearchSelect(',
        'Slider(',
        'RangeSlider(',
        'NumberInput(',
        'PortInput(',
        'TimeInput(',
        'TagInput(',
        'MaskedInput(',
        'ColorInput(',
        'CronInput(',
        'DurationInput(',
        'DateInput(',
        'TimezoneSelect(',
        'IPAddressInput(',
        'URLInput(',
        'EmailInput(',
        'PathInput(',
        'FilePicker(',
        'DirectoryPicker(',
        'Keypress(',
        'Keybind(',
        'Text(',
        'Progress(',
        'Spinner(',
        'MultiSpinner(',
      ]) {
        final name = constructor.substring(0, constructor.length - 1);
        expect(
          RegExp('\\b$name\\(').hasMatch(source),
          isFalse,
          reason:
              '${file.path} must not directly construct the legacy '
              '$name component',
        );
      }

      // Declarative recipe composition is the positive shape: every fixture
      // route builds a structural theme over a native (or deliberately
      // scripted, for controlled stream-input probes) recipe.
      expect(
        source,
        anyOf(contains('IoRecipe.native'), contains('IoRecipe.scripted')),
        reason:
            '${file.path} must compose a structural theme with a '
            'declarative IoRecipe',
      );
      expect(
        source,
        contains('Theme('),
        reason: '${file.path} must instantiate a structural theme',
      );
    });
  }

  test('the shared text-input fixture support library stays seam-pure', () {
    final support = File('test/support/text_input_native_fixture.dart');
    expect(support.existsSync(), isTrue);
    final source = support.readAsStringSync();
    expect(source, isNot(contains('package:trelis/src')));
    expect(source, isNot(contains('compat_api')));
  });
}
