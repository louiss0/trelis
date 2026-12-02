import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args[0] == 'linear' ? PromptMode.linear : PromptMode.rich;
  final durationMode = args[1] == 'calendar'
      ? DurationInputMode.calendarRelative
      : DurationInputMode.elapsed;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .durationInput('Duration', durationMode: durationMode)
      .prompt();
  print(result is Accepted<DurationValue> ? result.value.draft : 'failure');
}
