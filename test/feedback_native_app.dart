import 'dart:io';

import 'package:trelis/trelis.dart';

Future<void> main(List<String> args) async {
  final mode = args.contains('linear')
      ? PromptMode.linear
      : PromptMode.automatic;
  final theme = PlainTheme(
    io: IoRecipe.native(),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );

  await theme.text('literal\x1b[31m', kind: TextKind.warning).present();

  final progress = await theme
      .progress(
        'A long operation with a task name that wraps at a narrow console width',
        total: 100,
      )
      .start();
  progress.update(20);
  await progress.finish(FeedbackOutcome.failed, detail: 'network unavailable');

  final spinner = await theme.spinner('Connection').start();
  spinner.update('waiting for server');
  await spinner.finish(FeedbackOutcome.skipped);

  final group = await theme.multiSpinner(['build', 'test']).start();
  group.update('build', TaskActivity.running, phase: 'compiling');
  group.finishTask('test', FeedbackOutcome.failed, detail: 'test failure');
  group.finishTask('build', FeedbackOutcome.completed);

  stdout.writeln('application result');
  await stdout.flush();
  await stderr.flush();
  if (args.contains('wait')) {
    await Future<void>.delayed(const Duration(seconds: 8));
  }
}
