import 'dart:io';

import 'package:characters/characters.dart';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/presentation_preferences.dart';
import 'package:trelis/src/projection_text_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';

/// Constructor-shaped test fixture over the canonical projection session route.
final class ProjectionTextInputFixture {
  ProjectionTextInputFixture(
    this.label, {
    this.initialValue = '',
    this.required = false,
    this.validate,
    this.maxLength,
    this.instructions = InstructionDisplay.themeDefault,
    this.supplementaryHelp = const [],
    this.colors = ColorThemes.terminalDefault,
    this.structure = PromptStructure.plain,
  }) {
    ProjectionTextInput(
      label,
      initialValue: initialValue,
      required: required,
      validate: validate,
      maxLength: maxLength,
      supplementaryHelp: supplementaryHelp,
    );
  }

  final String label;
  final String initialValue;
  final bool required;
  final String? Function(String)? validate;
  final int? maxLength;
  final InstructionDisplay instructions;
  final List<String> supplementaryHelp;
  final ColorTheme colors;
  final PromptStructure structure;

  Future<PromptResult<String>> prompt({
    PromptSource? source,
    PromptMode? mode,
    PromptMode? userPreference,
    PromptMode? applicationPreference,
    Stdout? output,
    IoAdapter? terminal,
    OutputProfile? outputProfile,
    TerminalSession? session,
    PresentationPreferences? presentation,
  }) {
    if (presentation != null) {
      throw UnsupportedError('legacy invocation configuration');
    }
    Future<PromptResult<String>> run(TerminalSession owned) =>
        promptProjectionTextInputWithSession(
          owned,
          label: label,
          initialValue: initialValue,
          required: required,
          validate: validate,
          maxLength: maxLength,
          instructions: instructions,
          supplementaryHelp: supplementaryHelp,
          colors: colors,
          structure: structure,
        );
    if (session != null) {
      if (source != null ||
          mode != null ||
          userPreference != null ||
          applicationPreference != null ||
          output != null ||
          terminal != null ||
          outputProfile != null) {
        return Future.error(
          ArgumentError('session-owned prompt inherits input and mode'),
        );
      }
      return run(session);
    }
    if (source is SuppliedAnswer) {
      final value = source.value;
      if ((required && value.isEmpty) ||
          value.contains('\n') ||
          value.contains('\n') ||
          (maxLength != null && value.characters.length > maxLength!)) {
        return Future.value(
          Unavailable<String>(
            'Supplied answer does not satisfy text constraints.',
          ),
        );
      }
      final error = validate?.call(value);
      return Future.value(
        error == null ? Accepted<String>(value) : Unavailable<String>(error),
      );
    }
    if (terminal == null && source is! ScriptedInput) {
      return Future.value(Unavailable<String>('Unsupported input source.'));
    }
    return TerminalSession.run(
      run,
      output: output,
      source: source is ScriptedInput ? source : null,
      terminal: terminal,
      mode: mode ?? PromptMode.automatic,
      userPreference: userPreference,
      applicationPreference: applicationPreference,
      outputProfile: outputProfile,
    );
  }
}

ProjectionTextInputFixture projectionTextInput(
  String label, {
  String initialValue = '',
  bool required = false,
  String? Function(String)? validate,
  int? maxLength,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  ColorTheme colors = ColorThemes.terminalDefault,
  PromptStructure structure = PromptStructure.plain,
}) => ProjectionTextInputFixture(
  label,
  initialValue: initialValue,
  required: required,
  validate: validate,
  maxLength: maxLength,
  instructions: instructions,
  supplementaryHelp: supplementaryHelp,
  colors: colors,
  structure: structure,
);
