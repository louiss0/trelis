import 'dart:async';
import 'package:trelis/src/theme_formatted_components.dart' show projectionDurationInputSliceEnabled;
import 'package:trelis/trelis.dart';

Future<String> run(bool projection) async {
  projectionDurationInputSliceEnabled = projection;
  final output = StringBuffer();
  final theme = PlainTheme(
    io: IoRecipe.scripted(input: Stream.value('bad\r1h\r'), output: output, profile: const OutputProfile()),
    interaction: const InteractionPreferences(mode: PromptMode.linear),
  );
  await theme.durationInput('Span', durationMode: DurationInputMode.elapsed).prompt();
  return output.toString();
}

Future<void> main() async {
  final p = await run(true);
  final l = await run(false);
  print('projection length: ${p.length}, legacy length: ${l.length}, equal: ${p == l}');
  print('sample: ${l.substring(0, l.length > 300 ? 300 : l.length).replaceAll('\x1b', '<esc>')}');
  if (p != l) {
    for (var i = 0; i < p.length && i < l.length; i++) {
      if (p[i] != l[i]) { print('first diff at $i: proj=${p.substring(i, i+80).replaceAll('\x1b','<esc>')} vs leg=${l.substring(i, i+80).replaceAll('\x1b','<esc>')}'); break; }
    }
  }
}
