import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionCronInputSliceEnabled;
import 'package:trelis/trelis.dart';

import 'support/bounded_wait.dart';

void main() {
  group('projection CronInput vertical slice', () {
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      geometry: OutputGeometry.fixed(columns: 80, rows: 24),
    );

    CronPreviewConfig config() => CronPreviewConfig(
      providerTimeout: const Duration(seconds: 5),
      zone: 'Etc/UTC',
      reference: DateTime.utc(2024),
      start: DateTime.utc(2024),
      end: DateTime.utc(2024, 1, 1, 0, 3),
      count: 1,
      budget: 3,
    );

    Future<String> transcriptFor({
      required bool projection,
      required InteractionPreferences interaction,
      OutputProfile? profile,
      required String input,
      CronProfile cronProfile = CronProfile.unix,
      bool preview = false,
      void Function(PromptResult<CronExpression>)? verify,
    }) async {
      projectionCronInputSliceEnabled = projection;
      final output = StringBuffer();
      final theme = PlainTheme(
        io: IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile ?? const OutputProfile(),
          supportsRich: profile != null,
        ),
        interaction: interaction,
      );
      final result = await theme
          .cronInput(
            'Schedule',
            profile: cronProfile,
            preview: preview ? config() : null,
          )
          .prompt();
      verify?.call(result);
      return output.toString();
    }

    Future<void> expectParity({
      required InteractionPreferences interaction,
      OutputProfile? profile,
      required String input,
      CronProfile cronProfile = CronProfile.unix,
      bool preview = false,
      void Function(PromptResult<CronExpression>)? verify,
    }) async {
      final projected = await transcriptFor(
        projection: true,
        interaction: interaction,
        profile: profile,
        input: input,
        cronProfile: cronProfile,
        preview: preview,
        verify: verify,
      );
      final legacy = await transcriptFor(
        projection: false,
        interaction: interaction,
        profile: profile,
        input: input,
        cronProfile: cronProfile,
        preview: preview,
        verify: verify,
      );
      expect(projected, legacy);
    }

    group('linear without a configured preview', () {
      const linear = InteractionPreferences(mode: PromptMode.linear);

      test('simple submit matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          input: '* * * * *\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('validation recovery matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          input: 'bad\r\x7f\x7f\x7f* * * * *\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('/help command output matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          input: '/help\r* * * * *\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('quartz simple submit matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          cronProfile: CronProfile.quartz,
          input: '0 0 12 ? * MON\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '0 0 12 ? * MON');
          },
        );
      });

      test('/cancel, interruption and EOF match byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          input: '/cancel\r',
          verify: (result) => expect(result, isA<Cancelled<CronExpression>>()),
        );
        await expectParity(
          interaction: linear,
          input: '\x03',
          verify: (result) =>
              expect(result, isA<Interrupted<CronExpression>>()),
        );
        await expectParity(
          interaction: linear,
          input: 'partial',
          verify: (result) => expect(result, isA<InputEnded<CronExpression>>()),
        );
      });
    });

    group('rich without a configured preview', () {
      const rich = InteractionPreferences(mode: PromptMode.rich);

      test('simple submit matches byte-for-byte', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '*\t*\t*\t*\t*\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('editing keys match byte-for-byte', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '5\t\x1b[Z0\t*\t*\t*\t*\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '50 * * * *');
          },
        );
      });

      test('validation recovery matches byte-for-byte', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '99\t*\t*\t*\t*\r\x7f\x7f5\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '5 * * * *');
          },
        );
      });

      test('help open and dismiss matches byte-for-byte', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          input: '*\x1bOP\x1b\t*\t*\t*\t*\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test(
        'narrow geometry and colour rendering match byte-for-byte',
        () async {
          await expectParity(
            interaction: rich,
            profile: OutputProfile(
              cursor: CapabilitySupport.supported,
              styles: CapabilitySupport.supported,
              colorDepth: ColorDepth.ansi16,
              geometry: OutputGeometry.fixed(columns: 32, rows: 10),
            ),
            input: '*\t*\t*\t*\t*\r',
            verify: (result) {
              final accepted = result as Accepted<CronExpression>;
              expect(accepted.value.expression, '* * * * *');
            },
          );
        },
      );
    });

    group('screen-reader without a configured preview', () {
      const screenReader = InteractionPreferences(
        screenReader: ScreenReaderPreference.on,
      );

      test('simple submit matches byte-for-byte', () async {
        await expectParity(
          interaction: screenReader,
          input: '* * * * *\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });
    });

    group('linear with a configured preview', () {
      const linear = InteractionPreferences(mode: PromptMode.linear);

      test('entry then /submit matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          preview: true,
          input: '* * * * *\r/submit\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('entry, /preview, then /submit matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          preview: true,
          input: '* * * * *\r/preview\r/submit\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('entry, /edit, resubmit matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          preview: true,
          input: '* * * * *\r/edit\r\r/submit\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('active preview cancellation matches byte-for-byte', () async {
        final longPreview = CronPreviewConfig(
          providerTimeout: const Duration(seconds: 5),
          zone: 'Etc/UTC',
          reference: DateTime.utc(2024),
          start: DateTime.utc(2024),
          end: DateTime.utc(2030),
          count: 1,
          budget: 2000000,
        );

        Future<(PromptResult<CronExpression>, String)> run(
          bool projection,
        ) async {
          projectionCronInputSliceEnabled = projection;
          final input = StreamController<String>();
          final output = StringBuffer();
          final theme = PlainTheme(
            io: IoRecipe.scripted(
              input: input.stream,
              output: output,
              profile: const OutputProfile(),
              supportsRich: false,
            ),
            interaction: linear,
          );
          final result = theme
              .cronInput(
                'Schedule',
                profile: CronProfile.unix,
                preview: longPreview,
              )
              .prompt();
          input.add('0 0 31 2 *\r/preview\r');
          await awaitOutputContains(output, 'Calculating preview');
          input.add('/cancel\r');
          await awaitOutputContains(output, 'Matching preview: cancelled');
          input.add('/cancel\r');
          final outcome = await result.timeout(const Duration(seconds: 3));
          await input.close();
          return (outcome, output.toString());
        }

        final projected = await run(true);
        final legacy = await run(false);
        expect(projected.$1, isA<Cancelled<CronExpression>>());
        expect(legacy.$1, isA<Cancelled<CronExpression>>());
        expect(projected.$2, legacy.$2);
      });

      test('active preview interruption matches byte-for-byte', () async {
        final longPreview = CronPreviewConfig(
          providerTimeout: const Duration(seconds: 5),
          zone: 'Etc/UTC',
          reference: DateTime.utc(2024),
          start: DateTime.utc(2024),
          end: DateTime.utc(2030),
          count: 1,
          budget: 2000000,
        );

        Future<(PromptResult<CronExpression>, String)> run(
          bool projection,
        ) async {
          projectionCronInputSliceEnabled = projection;
          final input = StreamController<String>();
          final output = StringBuffer();
          final theme = PlainTheme(
            io: IoRecipe.scripted(
              input: input.stream,
              output: output,
              profile: const OutputProfile(),
              supportsRich: false,
            ),
            interaction: linear,
          );
          final result = theme
              .cronInput(
                'Schedule',
                profile: CronProfile.unix,
                preview: longPreview,
              )
              .prompt();
          input.add('0 0 31 2 *\r/preview\r');
          await awaitOutputContains(output, 'Calculating preview');
          input.add('\x03');
          final outcome = await result.timeout(const Duration(seconds: 3));
          await input.close();
          return (outcome, output.toString());
        }

        final projected = await run(true);
        final legacy = await run(false);
        expect(projected.$1, isA<Interrupted<CronExpression>>());
        expect(legacy.$1, isA<Interrupted<CronExpression>>());
        expect(projected.$2, legacy.$2);
      });

      test('EOF during review matches byte-for-byte', () async {
        await expectParity(
          interaction: linear,
          preview: true,
          input: '* * * * *\r',
          verify: (result) => expect(result, isA<InputEnded<CronExpression>>()),
        );
      });
    });

    group('rich with a configured preview', () {
      const rich = InteractionPreferences(mode: PromptMode.rich);

      test('cell entry then submit review matches byte-for-byte', () async {
        // Five unix cells: type one character per cell, tab between them,
        // then Enter to open review and Enter again to activate the
        // focused Edit action is not what we want: instead tab to Submit.
        await expectParity(
          interaction: rich,
          profile: richProfile,
          preview: true,
          input: '*\t*\t*\t*\t*\r\t\t\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });

      test('cell paste distribution matches byte-for-byte', () async {
        await expectParity(
          interaction: rich,
          profile: richProfile,
          preview: true,
          input: '\x1b[200~* * * * *\x1b[201~\r\t\t\r',
          verify: (result) {
            final accepted = result as Accepted<CronExpression>;
            expect(accepted.value.expression, '* * * * *');
          },
        );
      });
    });
  });
}
