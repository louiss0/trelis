import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args.first == 'linear' ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  if (args.first == 'keypress') {
    final result = await theme.keypress('Sequence').prompt();
    if (result is Accepted<KeyGesture>) {
      final gesture = result.value;
      final modifiers = gesture.modifiers.map((modifier) => modifier.name);
      print(
        '${gesture.provenance.name}:'
        '${modifiers.isEmpty ? '' : '${modifiers.join('+')}+'}${gesture.key}',
      );
    } else {
      print(result.runtimeType);
    }
    return;
  }
  final result = await theme
      .keybind('Sequence', symbols: const ['A', 'B', 'C'])
      .prompt();
  if (result is Accepted<List<String>>) {
    print(result.value.join(','));
  } else {
    print(result.runtimeType);
  }
}
