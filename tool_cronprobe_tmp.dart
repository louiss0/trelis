import 'dart:async';
import 'package:trelis/trelis.dart';

Future<void> main() async {
  final output = StringBuffer();
  final config = CronPreviewConfig(
    providerTimeout: const Duration(seconds: 5),
    zone: 'Etc/UTC',
    reference: DateTime.utc(2024),
    start: DateTime.utc(2024),
    end: DateTime.utc(2024, 1, 1, 0, 3),
    count: 1,
    budget: 3,
  );
  final theme = PlainTheme(
    io: IoRecipe.scripted(
      input: Stream.value('*\t*\t*\t*\t*\r\t\r\t\r'),
      output: output,
      profile: OutputProfile(
        cursor: CapabilitySupport.supported,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      ),
      supportsRich: true,
    ),
    interaction: const InteractionPreferences(mode: PromptMode.rich),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .cronInput('Schedule', profile: CronProfile.unix, preview: config)
      .prompt();
  print('RESULT: $result');
  final text = output.toString().replaceAll('\x1b', '<ESC>');
  print(text.length > 3000 ? text.substring(0, 3000) : text);
}
