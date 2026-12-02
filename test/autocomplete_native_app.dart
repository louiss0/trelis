import 'dart:async';
import 'dart:io';

import 'package:trelis/trelis.dart';

// In stale mode, type a then b: the a response is released after ab.
Future<List<String>> Function(String) controlledSuggestions(String scenario) {
  final old = Completer<List<String>>();
  return (query) async {
    if (scenario == 'failure' && query == 'fail') {
      throw StateError('controlled search failure');
    }
    if (scenario == 'stale' && query == 'a') return old.future;
    if (scenario == 'stale' && query == 'ab') {
      Timer.run(() {
        if (!old.isCompleted) old.complete(['Obsolete']);
      });
      return ['Current'];
    }
    return query == 'ok' ? ['Recovered'] : <String>[];
  };
}

Future<void> main(List<String> args) async {
  final scenario = args.firstOrNull;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .autocomplete(
        'Name',
        suggestions: scenario == 'stale' || scenario == 'failure'
            ? controlledSuggestions(scenario!)
            : (_) => ['Ada', 'Grace'],
      )
      .prompt();
  print(switch (result) {
    Accepted<String>(:final value) => value,
    Cancelled<String>() => 'cancel',
    Interrupted<String>() => 'interrupt',
    InputEnded<String>() => 'eof',
    Unavailable<String>(:final reason) => 'unavailable:$reason',
  });
}
