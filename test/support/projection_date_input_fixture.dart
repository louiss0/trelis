import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

/// Runs the projection DateInput through the canonical session route.
///
/// This fixture keeps migration evidence focused on observable behavior rather
/// than repeating the session and structural-theme wiring in every test.
Future<PromptResult<CivilDate>> promptProjectionDateInputFixture(
  Stream<String> input,
  StringSink output, {
  required String label,
  DateFieldOrder? order,
  DateCalendar? calendar,
  DateDigits? digits,
  String? initialValue,
  required PromptMode mode,
  OutputProfile outputProfile = const OutputProfile(),
  TerminalResizeObserver? resizeObserver,
}) => TerminalSession.run(
  (session) => promptProjectionDateInputWithSession(
    session,
    label: label,
    order: order,
    calendar: calendar,
    digits: digits,
    initialValue: initialValue,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    input,
    output,
    outputProfile: outputProfile,
    resizeObserver: resizeObserver,
  ),
  mode: mode,
);
