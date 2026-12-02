import 'text_input_public_native_app.dart';

/// Native TextInput lifecycle fixture.
///
/// The executable keeps its historical harness entry-point name, but every
/// scenario is routed through the public theme/native-recipe fixture. The
/// optional `public-` prefix remains accepted for existing harness invocations;
/// it no longer selects a different implementation seam.
Future<void> main(List<String> args) async {
  try {
    final rawScenario = args.isEmpty ? 'repeat' : args.first;
    final scenario = rawScenario.startsWith('public-')
        ? rawScenario.substring('public-'.length)
        : rawScenario;
    // Optional harness release file: a native scenario that injects its own
    // failure waits for it so the harness can observe the acquired state first.
    final trigger = args.length > 1 ? args[1] : null;
    await runPublicTextInputScenario(scenario, triggerPath: trigger);
  } catch (error) {
    // The harness consumes stdout as its machine-readable report.
    // Keep unexpected fixture failures visible in the same channel.
    // ignore: avoid_print
    print('ERROR:$error');
  }
}
