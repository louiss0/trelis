part of 'text_input.dart';

/// Runs projection-based TimezoneSelect behavior through the owned session.
///
/// The timezone task is a domain-configured use of the migrated search
/// projection seam: behavior consumes decoded events and submits typed query
/// projections, while the session adapter owns rendering, geometry, glyphs,
/// colour, resize and modal-help coordination. Canonical IANA identity and
/// snapshot filtering remain component semantics configured here.
Future<PromptResult<String>> promptProjectionTimezoneSelectWithSession(
  TerminalSession session, {
  required String label,
  String? defaultValue,
  Map<String, String> unavailable = const {},
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
  ChoicePresentationConfig? presentation,
}) {
  final behavior = createProjectionTimezoneSelectBehavior(
    label: label,
    defaultValue: defaultValue,
    unavailable: unavailable,
    supplementaryHelp: supplementaryHelp,
  );
  return _promptProjectionQueryWithSession<String>(
    session,
    label: behavior.label,
    component: 'TimezoneSelect',
    instructions: instructions,
    colors: colors,
    structure: structure,
    presentation: presentation,
    run: behavior.prompt,
  );
}

/// Creates the environment-agnostic timezone search behavior used by the
/// projection session adapter. This factory is internal implementation API:
/// it is not exported by the package barrel and is not a component-authoring
/// surface.
ProjectionSearchSelect<String> createProjectionTimezoneSelectBehavior({
  required String label,
  String? defaultValue,
  Map<String, String> unavailable = const {},
  List<String> supplementaryHelp = const [],
}) {
  final configuration = _timezoneConfiguration(
    label,
    defaultValue: defaultValue,
    unavailable: unavailable,
  );
  return ProjectionSearchSelect<String>(
    configuration.label,
    [
      for (final choice in configuration.choices)
        ProjectionSearchChoice<String>(
          value: choice.value,
          label: choice.label,
          disabledReason: choice.disabledReason,
        ),
    ],
    defaultValue: configuration.defaultValue,
    matches: (choice, query) =>
        _matchesTimezoneIdentity(choice.value, choice.label, query),
    component: 'TimezoneSelect',
    supplementaryHelp: supplementaryHelp,
  );
}

({String label, List<Choice<String>> choices, String? defaultValue})
_timezoneConfiguration(
  String label, {
  required String? defaultValue,
  required Map<String, String> unavailable,
}) {
  if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
    throw ArgumentError.value(label, 'label');
  }
  final disabled = <String, String>{};
  for (final entry in unavailable.entries) {
    final name = _canonicalZone(entry.key);
    if (disabled.containsKey(name)) {
      throw ArgumentError('Duplicate unavailable zone identity.');
    }
    disabled[name] = entry.value;
  }
  return (
    label:
        '$label (IANA tzdata 2025c; search identifiers, city names and aliases; no offset previews)',
    choices: [
      for (final name in _ianaZones.keys)
        Choice(name, name.replaceAll('_', ' '), disabledReason: disabled[name]),
    ],
    defaultValue: defaultValue == null ? null : _canonicalZone(defaultValue),
  );
}

bool _matchesTimezoneIdentity(String value, String label, String query) {
  final q = query.toLowerCase();
  return value.toLowerCase().contains(q) ||
      label.toLowerCase().contains(q) ||
      _ianaZones[value]!.any((alias) => alias.toLowerCase().contains(q));
}

String _canonicalZone(String identifier) {
  if (_ianaZones.containsKey(identifier)) return identifier;
  for (final entry in _ianaZones.entries) {
    if (entry.value.contains(identifier)) return entry.key;
  }
  throw ArgumentError.value(
    identifier,
    'defaultValue',
    'Unknown IANA zone in tzdata 2025c.',
  );
}
