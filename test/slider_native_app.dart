import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  if (args.first == 'slider') {
    final result = await theme
        .slider(
          'Level',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialValue: '2',
        )
        .prompt();
    print(result is Accepted<String> ? result.value : 'failure');
  } else {
    final result = await theme
        .rangeSlider(
          'Range',
          minimum: '0',
          maximum: '10',
          step: '1',
          initialLower: '2',
          initialUpper: '5',
        )
        .prompt();
    print(
      result is Accepted<(String, String)>
          ? '${result.value.$1},${result.value.$2}'
          : 'failure',
    );
  }
}
