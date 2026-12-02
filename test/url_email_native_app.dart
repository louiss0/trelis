import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args.first == 'linear' ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = args[1] == 'url'
      ? await theme.urlInput('URL', allowedSchemes: {'https'}).prompt()
      : await theme.emailInput('Email').prompt();
  print(result is Accepted<String> ? result.value : 'failure');
}
