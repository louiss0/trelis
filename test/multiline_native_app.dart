import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final scenario = args.single;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(
      mode: scenario == 'linear' ? PromptMode.linear : PromptMode.rich,
    ),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme.multiline('Notes').prompt();
  print(switch (result) {
    Accepted<String>(:final value) =>
      value.runes.map((r) => r.toRadixString(16)).join(','),
    Cancelled<String>() => 'cancel',
    Interrupted<String>() => 'interrupt',
    InputEnded<String>() => 'eof',
    Unavailable<String>(:final reason) => 'unavailable:$reason',
  });
}
