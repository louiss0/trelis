import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main() async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme.sortableSelect<String>('Pick', [
    Choice('a', 'A'),
    Choice('b', 'B'),
  ]).prompt();
  print(switch (result) {
    Accepted<List<String>>(:final value) => value.join(','),
    Cancelled<List<String>>() => 'cancel',
    Interrupted<List<String>>() => 'interrupt',
    InputEnded<List<String>>() => 'eof',
    Unavailable<List<String>>(:final reason) => 'unavailable:$reason',
  });
}
