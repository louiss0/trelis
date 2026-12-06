import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 40, rows: 8),
);

final _narrowProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 30, rows: 8),
);

/// Renders the emitted transcript as physical terminal lines: a carriage
/// return followed by an erase-line sequence leaves only the rewritten tail of
/// that line, so a repainted editable line is measured once.
Iterable<String> _visibleLines(String text) => text
    .split('\n')
    .map(
      (line) => line
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split('\r')
          .last,
    )
    .where((line) => line.isNotEmpty);

/// Prose guidance wraps inside the declared width, so phrases are compared
/// without whitespace.
String _withoutWrapping(String transcript) =>
    transcript.replaceAll(RegExp(r'\s+'), '');

typedef _TimeValue = ({int hour, int minute, int? second});

Future<PromptResult<CivilDate>> _promptProjectionDate(
  Stream<String> input,
  StringSink output, {
  required String label,
  required DateFieldOrder order,
  String? initialValue,
  required PromptMode mode,
  required OutputProfile outputProfile,
  TerminalResizeObserver? resizeObserver,
}) => TerminalSession.run(
  (session) => promptProjectionDateInputWithSession(
    session,
    label: label,
    order: order,
    initialValue: initialValue,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    input,
    output,
    outputProfile: outputProfile,
    resizeObserver: resizeObserver,
  ),
  mode: mode,
);

Future<PromptResult<_TimeValue>> _promptProjectionTime(
  Stream<String> input,
  StringSink output, {
  required String label,
  bool seconds = false,
  String? initialValue,
  required PromptMode mode,
  required OutputProfile outputProfile,
  TerminalResizeObserver? resizeObserver,
}) => TerminalSession.run(
  (session) => promptProjectionTimeInputWithSession(
    session,
    label: label,
    seconds: seconds,
    initialValue: initialValue,
    colors: ColorThemes.terminalDefault,
    structure: PromptStructure.plain,
  ),
  source: ScriptedInput(
    input,
    output,
    outputProfile: outputProfile,
    resizeObserver: resizeObserver,
  ),
  mode: mode,
);

void main() {
  test(
    'time keeps incomplete field drafts local before explicit review submit',
    () async {
      final output = StringBuffer();

      final result = await _promptProjectionTime(
        Stream.value('12\r34\r\t\r'),
        output,
        label: 'Departure',
        mode: PromptMode.rich,
        outputProfile: _richProfile,
      );

      expect(
        (result as Accepted<({int hour, int minute, int? second})>).value,
        (hour: 12, minute: 34, second: null),
      );
      expect(output.toString(), contains('Focus: Hour'));
      expect(output.toString(), contains('Focus: Minute'));
      expect(output.toString(), contains('Review: 12:34'));
      expect(output.toString(), contains('Format: HH:mm'));
    },
  );

  test(
    'date uses the session profile and preserves feedback during edit',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();

      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Calendar');
          spinner.start(session: session);
          final pending = promptProjectionDateInputWithSession(
            session,
            label: 'Date',
            order: DateFieldOrder.dayMonthYear,
            initialValue: '29/2/2024',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          );
          await Future<void>.delayed(Duration.zero);
          spinner.update('checking');
          input.add('\t\t\t\r\t\r');
          await input.close();
          final answer = await pending;
          spinner.finish(FeedbackOutcome.completed);
          return answer;
        },
        source: ScriptedInput(
          input.stream,
          output,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<CivilDate>).value.day, 29);
      expect(output.toString(), contains('[status] - Calendar: checking'));
      expect(output.toString(), contains('Focus: Review'));
    },
  );

  test('narrow declared width wraps date guidance without losing it', () async {
    final output = StringBuffer();

    final result = await _promptProjectionDate(
      Stream.value('29\t2\t2024\t\r\t\r'),
      output,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.rich,
      outputProfile: _narrowProfile,
    );

    expect((result as Accepted<CivilDate>).value.day, 29);
    final lines = _visibleLines(output.toString()).toList();
    for (final line in lines) {
      expect(
        line.length,
        lessThanOrEqualTo(30),
        reason: 'line exceeds the declared width: "$line"',
      );
    }
    final guidance = _withoutWrapping(lines.join());
    expect(guidance, contains(_withoutWrapping('CE 0001-9999')));
    expect(
      guidance,
      contains(_withoutWrapping('Arithmetic profile; date only, no timezone.')),
    );
    // Guidance never overwrites the field the user just left.
    expect(
      lines.where(
        (line) => line.contains('> 29') && line.contains('Focus: month'),
      ),
      isEmpty,
    );
  });

  test('narrow time guidance wraps in both interaction modes', () async {
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      final output = StringBuffer();

      final result = await _promptProjectionTime(
        Stream.value(mode == PromptMode.rich ? '12\t34\t\r\t\r' : '12:34\r'),
        output,
        label: 'Departure',
        mode: mode,
        outputProfile: _narrowProfile,
      );

      expect(
        (result as Accepted<({int hour, int minute, int? second})>).value,
        (hour: 12, minute: 34, second: null),
      );
      final lines = _visibleLines(output.toString()).toList();
      for (final line in lines) {
        expect(
          line.length,
          lessThanOrEqualTo(30),
          reason: '${mode.name} line exceeds the declared width: "$line"',
        );
      }
      expect(lines.join(), contains('minutes only; 24-hour clock'));
    }
  });

  test(
    'rich time fields repaint at new idle geometry and release the watcher',
    () async {
      final keys = StreamController<String>();
      var watcherCancelled = false;
      final resized = StreamController<void>.broadcast(
        onCancel: () => watcherCancelled = true,
      );
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 18, rows: 6),
      );

      final pending = _promptProjectionTime(
        keys.stream,
        output,
        label: 'Departure',
        mode: PromptMode.rich,
        outputProfile: _richProfile,
        resizeObserver: observer,
      );
      await pumpEventQueue();
      keys.add('12');
      await pumpEventQueue();
      final beforeResize = output.length;

      resized.add(null);
      await pumpEventQueue();

      // A resize is a repaint only: the hour draft stays in the field and the
      // editable line is redrawn at the observed geometry.
      expect(output.length, greaterThan(beforeResize));
      expect(_visibleLines(output.toString()).last, contains('12'));

      keys.add('\t34\t\r\t\r');
      expect(
        (await pending as Accepted<({int hour, int minute, int? second})>)
            .value,
        (hour: 12, minute: 34, second: null),
      );
      await keys.close();
      await resized.close();
      expect(watcherCancelled, isTrue);
    },
  );

  test(
    'idle resize in the date review stage repaints without accepting the draft',
    () async {
      final keys = StreamController<String>();
      final resized = StreamController<void>.broadcast();
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 18, rows: 6),
      );

      final pending = _promptProjectionDate(
        keys.stream,
        output,
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        mode: PromptMode.rich,
        outputProfile: _richProfile,
        resizeObserver: observer,
      );
      await pumpEventQueue();
      keys.add('29\t2\t2024\t\r');
      await pumpEventQueue();
      final beforeResize = output.length;

      resized.add(null);
      await pumpEventQueue();

      var completed = false;
      unawaited(pending.then((_) => completed = true));

      expect(output.length, greaterThan(beforeResize));
      await pumpEventQueue();
      expect(completed, isFalse, reason: 'a repaint must not accept the draft');

      keys.add('\t\r');
      expect((await pending as Accepted<CivilDate>).value.day, 29);
      await keys.close();
      await resized.close();
    },
  );

  test(
    'session help leads with the current date stage while feedback updates',
    () async {
      final output = StringBuffer();
      final input = StreamController<String>();

      final result = await TerminalSession.run(
        (session) async {
          final spinner = Spinner('Calendar');
          spinner.start(session: session);
          final pending = promptProjectionDateInputWithSession(
            session,
            label: 'Date',
            order: DateFieldOrder.dayMonthYear,
            initialValue: '29/2/2024',
            colors: ColorThemes.terminalDefault,
            structure: PromptStructure.plain,
          );
          await pumpEventQueue();
          input.add('\t\t\t\r');
          await pumpEventQueue();
          input.add('\x1bOP');
          await pumpEventQueue();
          spinner.update('checking');
          await pumpEventQueue();
          input.add('\x1b');
          await pumpEventQueue();
          input.add('\t\r');
          await input.close();
          final answer = await pending;
          spinner.finish(FeedbackOutcome.completed);
          return answer;
        },
        source: ScriptedInput(
          input.stream,
          output,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );

      expect((result as Accepted<CivilDate>).value.day, 29);
      final text = output.toString();
      // Help leads with the review stage that requested it.
      expect(text, contains('Help: DateInput — Review'));
      expect(text, contains('Restrictions:'));
      expect(text, contains('/submit'));
      expect(text, contains('day/month/year'));
      // Background feedback continued while help owned the screen, and the
      // retained draft survived dismissal.
      expect(text, contains('[status] - Calendar: checking'));
      expect(text, contains('Help dismissed.'));
    },
  );

  test('rich field help names the focused date and time fields', () async {
    final dateOutput = StringBuffer();
    await _promptProjectionDate(
      Stream.value('\x1bOP\x1b\x03'),
      dateOutput,
      label: 'Date',
      order: DateFieldOrder.dayMonthYear,
      mode: PromptMode.rich,
      outputProfile: _richProfile,
    );
    expect(
      dateOutput.toString(),
      contains('Help: DateInput — Editing the day field'),
    );
    expect(dateOutput.toString(), contains('Shortcuts:'));

    final timeOutput = StringBuffer();
    await _promptProjectionTime(
      Stream.value('\x1bOP\x1b\x03'),
      timeOutput,
      label: 'Departure',
      mode: PromptMode.rich,
      outputProfile: _richProfile,
    );
    expect(
      timeOutput.toString(),
      contains('Help: TimeInput — Editing the Hour field'),
    );
    expect(timeOutput.toString(), contains('Shortcuts:'));
  });

  test(
    'both modes keep typed date results, validation and terminal outcomes',
    () async {
      Accepted<CivilDate> accepted(PromptResult<CivilDate> result) =>
          result as Accepted<CivilDate>;

      final rich = await _promptProjectionDate(
        Stream.value('\t\t\t\r\t\r'),
        StringBuffer(),
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        initialValue: '29/2/2024',
        mode: PromptMode.rich,
        outputProfile: _richProfile,
      );
      expect(accepted(rich).value.day, 29);
      expect(accepted(rich).value.era, 'CE');
      expect(accepted(rich).value.inputYear, 2024);

      final linear = await _promptProjectionDate(
        Stream.value('29/2/2024\r/submit\r'),
        StringBuffer(),
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        mode: PromptMode.linear,
        outputProfile: const OutputProfile(),
      );
      expect(accepted(linear).value.day, 29);

      // An invalid draft is retained for correction in both modes.
      final invalidRichOutput = StringBuffer();
      final invalidRich = await _promptProjectionDate(
        Stream.value('\t\x7f2\t\t\r\t\x7f4\t\t\r\t\r'),
        invalidRichOutput,
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        initialValue: '30/4/2024',
        mode: PromptMode.rich,
        outputProfile: _richProfile,
      );
      expect(accepted(invalidRich).value.day, 30);
      expect(accepted(invalidRich).value.month, 4);
      expect(
        _withoutWrapping(_visibleLines(invalidRichOutput.toString()).join()),
        contains(
          _withoutWrapping('day does not exist in the selected month and year'),
        ),
      );

      final invalidLinearOutput = StringBuffer();
      final invalidLinear = await _promptProjectionDate(
        Stream.value('29/2/2023\r\x7f\x7f\x7f\x7f2024\r/submit\r'),
        invalidLinearOutput,
        label: 'Date',
        order: DateFieldOrder.dayMonthYear,
        mode: PromptMode.linear,
        outputProfile: const OutputProfile(),
      );
      expect(accepted(invalidLinear).value.day, 29);
      expect(accepted(invalidLinear).value.year, 2024);
      expect(
        _visibleLines(invalidLinearOutput.toString()).join(),
        contains('Correct the retained draft'),
      );

      expect(
        await _promptProjectionDate(
          Stream.value('\x1bx'),
          StringBuffer(),
          label: 'Date',
          order: DateFieldOrder.dayMonthYear,
          mode: PromptMode.rich,
          outputProfile: _richProfile,
        ),
        isA<Cancelled<CivilDate>>(),
      );
      expect(
        await _promptProjectionDate(
          Stream.value('/cancel\r'),
          StringBuffer(),
          label: 'Date',
          order: DateFieldOrder.dayMonthYear,
          mode: PromptMode.linear,
          outputProfile: const OutputProfile(),
        ),
        isA<Cancelled<CivilDate>>(),
      );
      expect(
        await _promptProjectionDate(
          Stream.value('\x03'),
          StringBuffer(),
          label: 'Date',
          order: DateFieldOrder.dayMonthYear,
          mode: PromptMode.rich,
          outputProfile: _richProfile,
        ),
        isA<Interrupted<CivilDate>>(),
      );
      expect(
        await _promptProjectionDate(
          const Stream.empty(),
          StringBuffer(),
          label: 'Date',
          order: DateFieldOrder.dayMonthYear,
          mode: PromptMode.linear,
          outputProfile: const OutputProfile(),
        ),
        isA<InputEnded<CivilDate>>(),
      );
    },
  );

  test(
    'date and time provide field-specific help in rich and linear modes',
    () async {
      final dateOutput = StringBuffer();
      final date = await _promptProjectionDate(
        Stream.value('\x1bOP\x1b\x03'),
        dateOutput,
        label: 'Date',
        order: DateFieldOrder.yearMonthDay,
        mode: PromptMode.rich,
        outputProfile: _richProfile,
      );
      expect(date, isA<Interrupted<CivilDate>>());
      expect(dateOutput.toString(), contains('year/month/day'));
      expect(dateOutput.toString(), contains('numeric field at a time'));

      final timeOutput = StringBuffer();
      final time = await _promptProjectionTime(
        Stream.value('/help\r/cancel\r'),
        timeOutput,
        label: 'Time',
        seconds: true,
        mode: PromptMode.linear,
        outputProfile: const OutputProfile(),
      );
      expect(time, isA<Cancelled<({int hour, int minute, int? second})>>());
      expect(timeOutput.toString(), contains('HH:mm:ss'));
      expect(
        timeOutput.toString(),
        contains('time of day, not a date or timezone'),
      );
    },
  );
}

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._dimensions);

  @override
  final Stream<void> notifications;
  final ({int columns, int rows})? Function() _dimensions;

  @override
  ({int columns, int rows})? readDimensions() => _dimensions();

  @override
  Duration get fallbackInterval => const Duration(days: 1);
}
