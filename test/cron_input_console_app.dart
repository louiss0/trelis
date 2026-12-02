import 'dart:io';

import 'package:trelis/trelis.dart';

/// Public native fixture route for the interactive cron console probe: an
/// exported structural theme composed with the native recipe, invoked
/// through the parameterless prompt seam.
Future<void> main(List<String> args) async {
  final cancelling = args[0].endsWith('-cancel');
  final mode = args[0].startsWith('linear')
      ? PromptMode.linear
      : PromptMode.rich;
  final config = CronPreviewConfig(
    providerTimeout: const Duration(seconds: 5),
    zone: 'Etc/UTC',
    reference: DateTime.utc(2024),
    start: DateTime.utc(2024),
    end: cancelling ? DateTime.utc(2030) : DateTime.utc(2024, 1, 1, 0, 3),
    count: 1,
    budget: cancelling ? 100000000 : 3,
  );
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .cronInput('Schedule', profile: CronProfile.unix, preview: config)
      .prompt();
  if (result is Accepted<CronExpression>) {
    print(result.value.expression);
  } else if (result is Cancelled<CronExpression>) {
    print('cancelled');
  } else if (result is Interrupted<CronExpression>) {
    print('interrupted');
  } else {
    print('failure:${result.runtimeType}');
  }
}
