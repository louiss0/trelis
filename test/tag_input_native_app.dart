import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main() async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme.tagInput('Tags').prompt();
  print(result is Accepted<List<String>> ? result.value.join(',') : 'failure');
}
