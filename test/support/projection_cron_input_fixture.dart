import 'dart:io';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/cron_domain.dart';
import 'package:trelis/src/cron_field_cells.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_cron_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

/// Runs the projection CronInput through the canonical session route.
///
/// The small prompt-shaped fixture keeps migration evidence focused on the
/// observable cron workflow while avoiding the removed direct-component
/// implementation. Invocation-only terminal/output/preference parameters are
/// accepted only so accidental legacy uses fail explicitly during migration;
/// they are not part of the end-state route.
final class ProjectionCronInputFixture {
  ProjectionCronInputFixture(
    this.label, {
    required this.profile,
    this.initialValue = '',
    this.preview,
    this.instructions = InstructionDisplay.themeDefault,
    this.cellFrame = CronCellFrame.square,
    this.supplementaryHelp = const [],
  }) {
    // Constructor validation is end-state domain evidence, so exercise it at
    // construction rather than deferring it until a prompt session starts.
    ProjectionCronInput(
      label,
      profile: profile,
      initialValue: initialValue,
      preview: preview,
      supplementaryHelp: supplementaryHelp,
    );
  }

  final String label;
  final CronProfile profile;
  final String initialValue;
  final CronPreviewConfig? preview;
  final InstructionDisplay instructions;
  final CronCellFrame cellFrame;
  final List<String> supplementaryHelp;

  Future<PromptResult<CronExpression>> prompt({
    PromptSource? source,
    PromptMode? mode,
    PromptMode? userPreference,
    PromptMode? applicationPreference,
    Stdout? output,
    IoAdapter? terminal,
    OutputProfile? outputProfile,
    TerminalSession? session,
  }) {
    if (terminal != null ||
        output != null ||
        userPreference != null ||
        applicationPreference != null ||
        outputProfile != null) {
      throw UnsupportedError(
        'Legacy invocation configuration is outside the projection session route.',
      );
    }
    if (session != null) {
      if (source != null || mode != null) {
        throw ArgumentError(
          'A session-owned prompt inherits its session input and mode.',
        );
      }
      return promptProjectionCronInputWithSession(
        session,
        label: label,
        profile: profile,
        initialValue: initialValue,
        preview: preview,
        instructions: instructions,
        cellFrame: cellFrame,
        supplementaryHelp: supplementaryHelp,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
    }
    final scripted = source;
    if (scripted is SuppliedAnswer) {
      final error = cronExpressionError(profile, scripted.value);
      return Future.value(
        error == null
            ? Accepted<CronExpression>(
                cronExpressionFor(scripted.value, profile),
              )
            : Unavailable<CronExpression>(error),
      );
    }
    if (scripted is! ScriptedInput) {
      return Future.value(
        Unavailable<CronExpression>('Unsupported input source.'),
      );
    }
    return TerminalSession.run(
      (owned) => promptProjectionCronInputWithSession(
        owned,
        label: label,
        profile: profile,
        initialValue: initialValue,
        preview: preview,
        instructions: instructions,
        cellFrame: cellFrame,
        supplementaryHelp: supplementaryHelp,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      ),
      source: scripted,
      mode: mode ?? PromptMode.automatic,
    );
  }
}

/// Constructs the migration fixture with the legacy constructor-shaped call
/// sites used by the cron evidence suites.
ProjectionCronInputFixture projectionCronInput(
  String label, {
  required CronProfile profile,
  String initialValue = '',
  CronPreviewConfig? preview,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  CronCellFrame cellFrame = CronCellFrame.square,
  List<String> supplementaryHelp = const [],
}) => ProjectionCronInputFixture(
  label,
  profile: profile,
  initialValue: initialValue,
  preview: preview,
  instructions: instructions,
  cellFrame: cellFrame,
  supplementaryHelp: supplementaryHelp,
);
