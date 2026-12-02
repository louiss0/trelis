import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(
      mode: args.contains('linear') ? PromptMode.linear : PromptMode.rich,
    ),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme.treeSelect<String>('Pick', [
    TreeNode('a', 'A', children: [TreeNode('b', 'B')]),
  ]).prompt();
  print(switch (result) {
    Accepted<String>(:final value) => value,
    Cancelled<String>() => 'cancel',
    Interrupted<String>() => 'interrupt',
    InputEnded<String>() => 'eof',
    Unavailable<String>(:final reason) => 'unavailable:$reason',
  });
}
