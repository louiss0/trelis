import 'dart:io';

import 'package:trelis/trelis.dart';

/// Public native fixture route for the interactive Buddhist-calendar date
/// console probe: an exported structural theme composed with the native
/// recipe, invoked through the parameterless prompt seam.
Future<void> main(List<String> args) async {
  final mode = args[0] == 'linear' ? PromptMode.linear : PromptMode.rich;
  final theme = PlainTheme(
    io: IoRecipe.native(output: stderr),
    interaction: InteractionPreferences(mode: mode),
    colors: const ColorPreferences(allowBackgroundQuery: false),
  );
  final result = await theme
      .dateInput(
        'Date',
        order: DateFieldOrder.dayMonthYear,
        calendar: DateCalendar.buddhist,
      )
      .prompt();
  if (result is Accepted<CivilDate>) {
    final value = result.value;
    print(
      '${value.year}-${value.month}-${value.day}:${value.inputYear}:${value.era}',
    );
  } else {
    print('failure:${result.runtimeType}');
  }
}
