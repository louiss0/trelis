import 'dart:async';
import 'dart:io';

import 'package:trelis/trelis.dart';

import 'support/text_input_native_fixture.dart';

/// Public-theme native fixture routes.
///
/// This library deliberately imports only the public barrel. Every route
/// constructs exported theme instances over [IoRecipe.native]
/// and invokes parameterless prompt or feedback methods; native input, console
/// acquisition and restoration stay behind that public seam.
Future<void> runPublicTextInputScenario(
  String scenario, {
  String? triggerPath,
}) async {
  final mode = switch (scenario) {
    'rich' || 'dumb-rich' || 'resize' => PromptMode.rich,
    'dumb-auto' => PromptMode.automatic,
    _ when scenario.startsWith('help-') && scenario.endsWith('-rich') =>
      PromptMode.rich,
    _ => PromptMode.linear,
  };
  final initialValue = switch (scenario) {
    'paste' || 'unicode' => '',
    'linear-long' => '0123456789' * 30,
    // Long enough to be windowed at a narrow width and fully visible at a
    // wide one, so an idle resize is visible as a changed draft row.
    'resize' => '0123456789' * 6,
    _ => 'alpha',
  };

  PlainTheme theme({Stdout? output}) => PlainTheme(
    io: IoRecipe.native(output: output ?? stderr),
    interaction: InteractionPreferences(mode: mode),
    // Native lifecycle probes inject input as soon as acquisition is visible.
    // Palette querying is unrelated to those probes; disabling it keeps an
    // in-flight terminal colour reply from racing the ordered input fixture.
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );

  ThemePrompt<String> namePrompt(PlainTheme owner) =>
      owner.textInput('Name', initialValue: initialValue);

  String describe(PromptResult<String> result) => switch (result) {
    Accepted<String>(:final value) => value,
    Cancelled<String>() => 'cancel',
    Interrupted<String>() => 'interrupt',
    InputEnded<String>() => 'eof',
    Unavailable<String>(:final reason) => 'unavailable:$reason',
  };

  if (scenario.startsWith('help-')) {
    final result = scenario.contains('password')
        ? await theme().password('Synthetic password').prompt()
        : await namePrompt(theme()).prompt();
    print(switch (result) {
      Accepted<String>(:final value) =>
        scenario.contains('password')
            ? (value == 'TrelisCanary7Q9' ? 'accepted' : 'wrong')
            : value,
      Cancelled<String>() => 'cancel',
      Interrupted<String>() => 'interrupt',
      InputEnded<String>() => 'eof',
      Unavailable<String>(:final reason) => 'unavailable:$reason',
    });
    return;
  }

  if (scenario == 'error') {
    final owner = theme();
    final failing = owner.textInput(
      'Failure',
      validate: (_) => throw StateError('validation'),
    );
    try {
      await failing.prompt();
    } on StateError {
      // A subsequent prompt on the same reusable theme must still be usable
      // after validation throws.
    }
    final result = await namePrompt(owner).prompt();
    print(result is Accepted<String> ? result.value : 'failed');
    return;
  }

  if (scenario == 'concurrent') {
    // Both themes select the same physical output object, so ownership
    // coordination is observable through the public seam itself. The second
    // prompt must be refused while the first public theme owns that terminal.
    final output = NativeFixtureRecordingStdout(stderr);
    final pending = namePrompt(theme(output: output)).prompt();
    var outcome = 'overlap';
    if (!await recordedPaintedTextWithin(
      output,
      'Name',
      const Duration(seconds: 5),
    )) {
      outcome = 'no-console';
    } else {
      try {
        final second = await namePrompt(theme(output: output))
            .prompt()
            .timeout(const Duration(seconds: 1));
        outcome = second is Unavailable<String> ? 'busy' : 'overlap';
      } on TimeoutException {
        outcome = 'timeout';
      }
    }
    final result = await pending;
    print('$outcome,${result is Accepted<String> ? result.value : 'failed'}');
    return;
  }

  if (scenario == 'repeat') {
    final owner = theme();
    final reusable = namePrompt(owner);
    final first = describe(await reusable.prompt());
    final second = describe(await reusable.prompt());
    // Reacquisition through a second exported theme over the same selected
    // output must still prompt after the first theme has retired its period.
    final third = describe(await namePrompt(theme()).prompt());
    print(third == initialValue ? '$first,$second' : 'third:$third');
    return;
  }

  if (scenario == 'session-retire') {
    // Theme-owned live feedback and a prompt intentionally share one native
    // session. The selected writer fails while the prompt is parked on the
    // native read; feedback is the failing participant, so this also proves
    // feedback/prompt coexistence rather than a writer failure in isolation.
    final output = NativeFixtureFailingStdout();
    final failure = StateError('synthetic shared writer failure');
    final owner = theme(output: output);
    var outcome = 'scope-returned';
    final spinner = await owner.spinner('Index').start();
    final pending = namePrompt(owner).prompt();

    // Wait until the prompt has painted and is parked on the console.
    if (!await paintedTextWithin(output, 'Name', const Duration(seconds: 5))) {
      final result = await pending.timeout(
        const Duration(seconds: 1),
        onTimeout: () => Unavailable<String>('prompt did not start'),
      );
      outcome =
          'no-console:${result is Unavailable<String> ? result.reason : result.runtimeType}';
    } else {
      // The harness captures the acquired console state while the prompt is
      // parked, so it releases the failure through a trigger file.
      if (triggerPath != null &&
          !await fileAppearedWithin(File(triggerPath), nativeTriggerLimit)) {
        outcome = 'no-trigger';
      } else {
        output.failure = failure;
        try {
          spinner.update('tick');
          outcome = 'writer-accepted-update';
        } catch (error) {
          if (!identical(error, failure)) outcome = 'other-writer-error';
        }
        try {
          final result = await pending.timeout(
            const Duration(seconds: 5),
            onTimeout: () => Unavailable<String>('parked'),
          );
          outcome = result is Unavailable<String>
              ? 'parked'
              : 'ended-without-failure';
        } catch (error) {
          if (identical(error, failure)) outcome = 'retired';
        }
      }
    }
    print(outcome);
    return;
  }

  final selectedOutput = scenario == 'stdout' ? stdout : stderr;
  final result = await namePrompt(theme(output: selectedOutput)).prompt();
  print(
    scenario == 'unicode'
        ? switch (result) {
            Accepted<String>(:final value) =>
              value.runes.map((rune) => rune.toRadixString(16)).join(','),
            _ => describe(result),
          }
        : describe(result),
  );
}
