import 'dart:async';

import 'package:trelis/trelis.dart';

/// Non-interactive numeric locale-resolution probe.
///
/// This is intentionally separate from the native console fixture: the probe
/// needs controlled stream input, while every native lifecycle route uses
/// `IoRecipe.native`. It still enters through the public theme seam rather
/// than a supplied-answer or direct-component compatibility API.
Future<void> main(List<String> args) async {
  final output = StringBuffer();
  final theme = PlainTheme(
    io: IoRecipe.scripted(
      input: Stream.value('${args.first}\r'),
      output: output,
    ),
    interaction: const InteractionPreferences(mode: PromptMode.linear),
  );
  final result = await theme.numberInput('Number', decimal: true).prompt();
  print(
    result is Accepted<NumericAnswer?>
        ? '${result.value?.coefficient}:${result.value?.scale}'
        : 'failure',
  );
}
