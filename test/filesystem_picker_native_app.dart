import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args[0].endsWith('linear') ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = args[0].startsWith('file')
      ? await theme.filePicker('File', base: args[1]).prompt()
      : await theme.directoryPicker('Directory', base: args[1]).prompt();
  if (result is Accepted<String>) {
    print(result.value);
  } else {
    print('failure: ${result.runtimeType}');
  }
}
