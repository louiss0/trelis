part of 'text_input.dart';

/// Session-backed adapter implementing the prompt-surface seam for tag input.
///
/// The adapter owns structural opening and collection notice rendering, while
/// delegating each composed editable line to the shared text-input projection
/// interpreter. It lives inside the legacy terminal library during the expand
/// phase because the coordination primitives are still session internals.
final class ProjectionTagInputSessionAdapter implements PromptSurface {
  ProjectionTagInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile? profile,
    required TerminalResizeObserver? resizeObserver,
    required ColorTheme colors,
    required PromptStructure structure,
    required this.interaction,
    required InstructionDisplay instructions,
    TextInputTranscript? transcript,
  }) : lineEditor = ProjectionTextInputSessionAdapter(
         output: output,
         keys: keys,
         session: session,
         profile: profile,
         resizeObserver: resizeObserver,
         colors: colors,
         structure: structure,
         interaction: interaction,
         label: '',
         required: false,
         maxLength: null,
         instructions: instructions,
         transcript: transcript,
         deferredEntryEnd: true,
         decoding: const PromptInputDecoding(gestureChords: true),
         showRichGuidance: false,
       );

  /// The composed line-editor interpreter. It shares this adapter's runtime
  /// and is never opened as a labelled standalone prompt.
  final ProjectionTextInputSessionAdapter lineEditor;

  @override
  final PromptSurfaceInteraction interaction;

  ProjectionSessionRuntime get runtime => lineEditor.runtime;
  ColorTheme get colors => lineEditor.colors;
  PromptStructure get structure => lineEditor.structure;
  OutputProfile? get profile => lineEditor.profile;
  TextInputTranscript? get transcript => lineEditor.transcript;

  void start() => runtime.startRendering();

  @override
  Future<PromptInputEvent> nextEvent() => lineEditor.nextEvent();

  late final _StructureSpine _spine = _structureSpine(
    profile,
    structure: structure,
    width: switch (profile) {
      null => null,
      final value => _textInputWidth(value),
    },
    background: colors.background,
    border: colors.border,
    session: runtime.session,
  );

  @override
  void present(PresentationProjection projection) {
    if (projection is TextInputProjection) {
      lineEditor.present(projection);
      return;
    }
    if (projection is! TagInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Tag input behavior submitted an unknown projection.',
      );
    }
    runtime.write(() {
      switch (projection.kind) {
        case TagInputProjectionKind.opening:
          transcript?._event(
            TextInputPresentationEventKind.opened,
            text: projection.label.value,
          );
          _writeStructureIntro(
            _spine,
            runtime.output,
            parts: (
              title: projection.title?.value ?? '',
              guidance: projection.guidance?.value ?? '',
            ),
            foreground: colors.foreground,
          );
        case TagInputProjectionKind.notice:
          final notice = projection.notice;
          if (notice != null) {
            _spine.write(
              runtime.output,
              notice.text.value,
              foreground: colors.foreground,
            );
          }
        case TagInputProjectionKind.listEntry:
          final index = projection.tagIndex;
          if (index != null && index >= 0 && index < projection.tags.length) {
            _spine.write(
              runtime.output,
              '${index + 1}. ${projection.tags[index]}',
              foreground: colors.foreground,
            );
          }
      }
    });
  }

  void finish() => lineEditor.finish();
}

/// Runs the projection-based tag-input behavior through the owned session.
Future<PromptResult<List<String>>> promptProjectionTagInputWithSession(
  TerminalSession session, {
  required String label,
  TagStyle style = TagStyle.kebabCase,
  int? maxLength,
  String? Function(String)? validate,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<List<String>>((
  source,
  mode, {
  outputProfile,
  keys,
  session,
}) async {
  final scripted = source as ScriptedInput;
  final effectiveProfile = _effectiveOutputProfile(scripted, outputProfile);
  final resolution = resolveProjectionInteraction(
    profile: effectiveProfile,
    mode: mode,
    screenReader: session?._screenReader == true,
  );
  final interaction = resolution.interaction;
  if (interaction == null) {
    return Unavailable<List<String>>(resolution.unavailableReason!);
  }
  final adapter = ProjectionTagInputSessionAdapter(
    output: scripted.output,
    keys: keys!,
    session: session,
    profile: effectiveProfile,
    resizeObserver: interaction == PromptSurfaceInteraction.rich
        ? scripted.resizeObserver
        : null,
    colors: colors,
    structure: structure,
    interaction: interaction,
    instructions: instructions,
    transcript: scripted.transcript,
  );
  adapter.start();
  final PromptResult<List<String>> result;
  try {
    result = await ProjectionTagInput(
      label,
      style: style,
      maxLength: maxLength,
      validate: validate,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<List<String>>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<List<String>>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<List<String>>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
  } finally {
    adapter.finish();
  }
  return result;
});
