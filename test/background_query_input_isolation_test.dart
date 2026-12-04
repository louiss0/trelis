import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/trelis.dart';

import 'support/background_query_sink.dart';

void main() {
  group('public background-query input isolation', () {
    test(
      'a late OSC background reply cannot cancel a prompt in rich interaction',
      () async {
        await _expectInputIsolated(
          mode: PromptMode.rich,
          script: (input) async {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            input.add('\x1b]11;rgb:0000/0000/0000\x07');
          },
        );
      },
    );

    test('a fragmented OSC background reply completed after the timeout cannot cancel a prompt in rich interaction', () async {
      await _expectInputIsolated(
        mode: PromptMode.rich,
        script: (input) async {
          input.add('\x1b]11;rgb:0000/');
          await Future<void>.delayed(const Duration(milliseconds: 300));
          input.add('0000/0000\x07');
        },
      );
    });

    test('an unterminated OSC background reply cannot starve a prompt in linear interaction', () async {
      await _expectInputIsolated(
        mode: PromptMode.linear,
        script: (input) async {
          input.add('\x1b]11;rgb:ffff/ff');
          await Future<void>.delayed(const Duration(milliseconds: 300));
          input.add('\x7f' * 512);
        },
      );
    });

    test('a late OSC background reply cannot inject text into a prompt in linear interaction', () async {
      await _expectInputIsolated(
        mode: PromptMode.linear,
        script: (input) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          input.add('\x1b]11;rgb:0000/0000/0000\x07');
        },
      );
    });
  });
}

Future<void> _expectInputIsolated({
  required PromptMode mode,
  required Future<void> Function(StreamController<String> input) script,
}) async {
  final input = StreamController<String>();
  addTearDown(input.close);
  final output = BackgroundQuerySink();
  final theme = PlainTheme(
    io: IoRecipe.scripted(
      input: input.stream,
      output: output,
      profile: OutputProfile(
        cursor: CapabilitySupport.supported,
        colorDepth: ColorDepth.rgb,
        geometry: OutputGeometry.fixed(columns: 80, rows: 24),
      ),
    ),
    interaction: InteractionPreferences(mode: mode),
  );

  final pending = theme.textInput('Name').prompt();
  await output.requested.future;
  await script(input);
  input.add('Ada\r');

  late final PromptResult<String> result;
  try {
    result = await pending.timeout(const Duration(seconds: 2));
  } on TimeoutException {
    fail('prompt did not complete after the scripted answer');
  }

  expect(result, isA<Accepted<String>>());
  expect((result as Accepted<String>).value, 'Ada');
}
