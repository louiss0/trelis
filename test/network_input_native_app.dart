import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args.first == 'linear' ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  if (args[1] == 'ip') {
    final result = await theme
        .ipAddressInput('Address', cidr: true, scoped: true)
        .prompt();
    print(
      result is Accepted<IPAddressValue> ? result.value.spelling : 'failure',
    );
  } else {
    final result = await theme.portInput('Port').prompt();
    print(result is Accepted<int> ? result.value : 'failure');
  }
}
