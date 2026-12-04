import 'dart:async';

import 'package:trelis/trelis.dart';

/// Deterministic I/O facts for one scripted structural-theme invocation.
///
/// This is a test fixture record, not a prompt invocation seam: the theme owns
/// the environment created from these values, and interaction direction is
/// application-level configuration on that theme.
final class ScriptedThemeFixture {
  ScriptedThemeFixture(
    this.input,
    this.output, {
    this.outputProfile = const OutputProfile(),
    this.resizeObserver,
  });

  final Stream<String> input;
  final StringSink output;
  final OutputProfile outputProfile;
  final TerminalResizeObserver? resizeObserver;
}

/// Creates the real public structural theme instance for [structure].
///
/// Every invocation uses declarative scripted I/O and application interaction
/// preferences; prompts are then created through the instance API and started
/// without invocation-level source or mode parameters.
StructuralTheme structuralThemeFor(
  PromptStructure structure,
  PromptMode mode,
  ScriptedThemeFixture fixture, {
  SingleSelectionStyle selectionStyle = SingleSelectionStyle.circles,
}) => structuralThemeForIO(
  structure,
  mode,
  input: fixture.input,
  output: fixture.output,
  profile: fixture.outputProfile,
  resizeObserver: fixture.resizeObserver,
  selectionStyle: selectionStyle,
);

/// Creates a structural theme directly from scripted I/O parts.
///
/// This lower-level fixture entry point lets a migrated matrix consume an
/// older test-owned input record without reintroducing invocation-level I/O
/// into the prompt under test.
StructuralTheme structuralThemeForIO(
  PromptStructure structure,
  PromptMode mode, {
  required Stream<String> input,
  required StringSink output,
  OutputProfile profile = const OutputProfile(),
  TerminalResizeObserver? resizeObserver,
  SingleSelectionStyle selectionStyle = SingleSelectionStyle.circles,
}) {
  final io = IoRecipe.scripted(
    input: input,
    output: output,
    profile: profile,
    resizeObserver: resizeObserver,
  );
  final interaction = InteractionPreferences(mode: mode);
  return switch (structure) {
    PromptStructure.plain => PlainTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.rail => RailTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.branch => BranchTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.box => BoxTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.round => RoundTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.double => DoubleTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.minimal => MinimalTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.ascii => AsciiTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.chevron => ChevronTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.bracket => BracketTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.form => FormTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.ledger => LedgerTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.colon => ColonTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.line => LineTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
    PromptStructure.block => BlockTheme(
      io: io,
      interaction: interaction,
      selectionStyle: selectionStyle,
    ),
  };
}
