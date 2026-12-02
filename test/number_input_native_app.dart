import 'dart:async';
import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final system = args.first == 'system-rich' || args.first == 'system-linear';
  final mode = args.first.endsWith('linear')
      ? PromptMode.linear
      : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .numberInput(
        'Number',
        convention: system ? null : NumericConvention.ascii(),
        decimal: system,
      )
      .prompt();
  print(
    result is Accepted<NumericAnswer?> ? result.value?.spelling : 'failure',
  );
}
