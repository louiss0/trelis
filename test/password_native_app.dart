import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main() async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.linear),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final prompt = theme.password('Password');
  final results = <String>[];
  for (var i = 0; i < 2; i++) {
    final result = await prompt.prompt();
    results.add(
      result is Accepted<String> && result.value == 'disposable'
          ? 'accepted'
          : 'failed',
    );
  }
  print(results.join(','));
}
