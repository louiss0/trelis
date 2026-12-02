import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(
      mode: args.first == 'linear' ? PromptMode.linear : PromptMode.rich,
    ),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme.timeInput('Time', initialValue: '12:34').prompt();
  if (result is Accepted<({int hour, int minute, int? second})>) {
    print('${result.value.hour}:${result.value.minute}');
  } else {
    print('failure');
  }
}
