import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main() async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .dateInput('Date', order: DateFieldOrder.dayMonthYear)
      .prompt();
  if (result is Unavailable<CivilDate>) {
    stdout.writeln('unavailable');
  } else {
    stderr.writeln('Unexpected result');
    exitCode = 1;
  }
}
