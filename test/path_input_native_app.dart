import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args.first == 'linear' ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .pathInput('Path', initialValue: 'draft', allowNonexistent: true)
      .prompt();
  if (result is Accepted<String>) {
    print(result.value);
  } else {
    print('failure');
  }
}
