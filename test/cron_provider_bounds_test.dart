import 'package:trelis/src/cron_domain.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';
import 'package:timezone/timezone.dart' as timezone;

import 'support/projection_cron_input_fixture.dart';

void failInitialization() => throw timezone.TimeZoneInitException('injected');
void hangInitialization() {
  while (true) {}
}

CronPreviewConfig config(void Function() initializer) => CronPreviewConfig(
  zone: 'Etc/UTC',
  reference: DateTime.utc(2024),
  start: DateTime.utc(2024),
  end: DateTime.utc(2024, 1, 1, 0, 3),
  count: 1,
  budget: 3,
  providerTimeout: const Duration(milliseconds: 200),
  providerInitializer: initializer,
);

void main() {
  test('equivalent preview configurations have record value equality', () {
    final first = config(failInitialization);
    final second = config(failInitialization);
    expect(first, second);
  });
  test('provider timeout must be explicitly positive', () {
    expect(
      () => CronPreviewConfig(
        zone: 'Etc/UTC',
        reference: DateTime.utc(2024),
        start: DateTime.utc(2024),
        end: DateTime.utc(2025),
        count: 1,
        budget: 1,
        providerTimeout: Duration.zero,
      ),
      throwsArgumentError,
    );
  });
  test(
    'initialization failure reports provider error and preserves draft',
    () async {
      final out = StringBuffer();
      final result =
          await projectionCronInput(
            'Schedule',
            profile: CronProfile.unix,
            preview: config(failInitialization),
          ).prompt(
            source: ScriptedInput(
              Stream.value('* * * * *\r/preview\r/submit\r'),
              out,
            ),
            mode: PromptMode.linear,
          );
      expect(
        (result as Accepted<CronExpression>).value.expression,
        '* * * * *',
      );
      expect(out.toString(), contains('providerError'));
    },
  );
  test('cancellation stops waiting on a hung provider', () async {
    final expression = cronExpressionFor('* * * * *', CronProfile.unix);
    var cancelled = false;
    final preview = expression.preview(
      CronPreviewConfig(
        zone: 'Etc/UTC',
        reference: DateTime.utc(2024),
        start: DateTime.utc(2024),
        end: DateTime.utc(2024, 1, 1, 0, 3),
        count: 1,
        budget: 3,
        providerTimeout: const Duration(seconds: 5),
        providerInitializer: hangInitialization,
        isCancelled: () => cancelled,
      ),
    );
    // Cancellation is observed by the preview's own polling, not by a
    // fixed delay here: whenever the hung worker finishes spawning it is
    // killed, and the future completes cancelled well before the timeout.
    cancelled = true;
    expect(
      (await preview.timeout(const Duration(seconds: 2))).status,
      CronPreviewStatus.cancelled,
    );
  });
  test('hung provider is stopped and reported as timed out', () async {
    final expression = cronExpressionFor('* * * * *', CronProfile.unix);
    final preview = await expression
        .preview(config(hangInitialization))
        .timeout(const Duration(seconds: 3));
    expect(preview.status, CronPreviewStatus.providerTimedOut);
    expect(preview.instants, isEmpty);
  });
}
