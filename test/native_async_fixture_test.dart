import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/bounded_wait.dart';

import 'search_select_native_app.dart' as search_select;

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 100, rows: 30),
);

void main() {
  test('search recovers after a failed query', () async {
    final input = StreamController<String>();
    final output = StringBuffer();
    final result = TerminalSession.run(
      (session) => promptProjectionSearchWithSession<String>(
        session,
        label: 'Pick',
        choices: [Choice('a', 'A'), Choice('b', 'B')],
        search: search_select.controlledSearch('failure'),
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: ScriptedInput(input.stream, output, outputProfile: _richProfile),
      mode: PromptMode.rich,
    );
    input.add('fail');
    await awaitOutputContains(output, 'Search unavailable');
    input.add('\x7f\x7f\x7f\x7fok');
    await pumpEventQueue();
    input.add('\r\r');
    expect(
      (await result.timeout(
        const Duration(seconds: 2),
      ) as Accepted<String>).value,
      'b',
    );
    await input.close();
  });
}
