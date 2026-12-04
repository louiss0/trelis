import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_date_input_fixture.dart';

void main() {
  test('partial calendar override cannot be silently ignored', () async {
    await expectLater(
      promptProjectionDateInputFixture(
        const Stream.empty(),
        StringBuffer(),
        label: 'Date',
        calendar: DateCalendar.buddhist,
        mode: PromptMode.linear,
      ),
      throwsArgumentError,
    );
    await expectLater(
      promptProjectionDateInputFixture(
        const Stream.empty(),
        StringBuffer(),
        label: 'Date',
        digits: DateDigits.thai,
        mode: PromptMode.linear,
      ),
      throwsArgumentError,
    );
  });
}
