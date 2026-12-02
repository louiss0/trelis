part of 'text_input.dart';

/// The nested-editor output sink used by the legacy masked component.
///
/// Legacy masked input passed its wrapping notice sink itself into `_edit`, so
/// lines the nested editor already structured were wrapped once more as stage
/// content while direct writes (notably ANSI repaint bytes) passed through.
/// Keeping that sink composition is essential for byte parity in heading and
/// enclosure structures.
final class _ProjectionMaskedNestedEditorOutput implements StringSink {
  _ProjectionMaskedNestedEditorOutput(this._notices);

  final _WrappedNotices Function() _notices;

  @override
  void write(Object? object) => _notices().write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _notices().writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _notices().writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _notices().writeln(object);
}

/// Session-backed adapter implementing the prompt-surface seam for masked input.
///
/// The adapter owns structural opening/notice rendering, width-dependent draft
/// layout, resize repaint and composed line-editor interpretation. Behavior
/// across the seam supplies immutable semantic facts only. This file lives in
/// the legacy terminal library during the expand phase because coordination
/// primitives are still session internals.
final class ProjectionMaskedInputSessionAdapter implements PromptSurface {
  ProjectionMaskedInputSessionAdapter({
    required StringSink output,
    required SharedTerminalReader keys,
    required TerminalSession? session,
    required OutputProfile profile,
    required TerminalResizeObserver? resizeObserver,
    required ColorTheme colors,
    required PromptStructure structure,
    required this.interaction,
    required InstructionDisplay instructions,
    TextInputTranscript? transcript,
  }) {
    lineEditor = ProjectionTextInputSessionAdapter(
      output: _ProjectionMaskedNestedEditorOutput(() => _notices),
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
      decoding: const PromptInputDecoding(preserveBackspaceDelete: true),
      showRichGuidance: false,
      linearLiveEditing:
          interaction != PromptSurfaceInteraction.rich &&
          profile.supportsRichInteraction,
      replacesComponentRepaint: true,
    );
    _notices = _WrappedNotices(
      output,
      () => _textInputWidth(runtime.profile ?? profile),
      structure: structure,
      ascii: _structureAscii(profile),
      colors: colors,
    );
  }

  /// The composed line-editor interpreter. It shares this adapter's runtime
  /// and is never opened as a labelled standalone prompt.
  late final ProjectionTextInputSessionAdapter lineEditor;

  @override
  final PromptSurfaceInteraction interaction;

  late _WrappedNotices _notices;

  ProjectionSessionRuntime get runtime => lineEditor.runtime;
  ColorTheme get colors => lineEditor.colors;
  PromptStructure get structure => lineEditor.structure;
  TextInputTranscript? get transcript => lineEditor.transcript;

  void start() => runtime.startRendering();

  @override
  Future<PromptInputEvent> nextEvent() => lineEditor.nextEvent();

  String? _currentOpeningTitle;
  String? _currentOpeningBody;
  MaskedInputDraftView? _currentDraft;
  String? _currentDraftHint;
  bool _opened = false;

  int _pieceCells(MaskedInputDraftPiece piece) => _maskCells(piece.text);

  /// Writes the width-dependent draft rows exactly as the legacy component's
  /// mask draft renderer did. The immutable pieces carry no width facts; this
  /// renderer owns measurement, clipping and stacked fallback.
  void _writeDraft(MaskedInputDraftView draft) {
    final width = _textInputWidth(runtime.profile!);
    final caretAtEnd = draft.caretAtEnd;
    final pieces = draft.pieces;
    final inline = pieces.map((piece) => piece.text).join();
    final inlineCells =
        pieces.fold<int>(0, (total, piece) => total + _pieceCells(piece)) +
        (caretAtEnd ? 1 : 0);
    if (width == null || inlineCells <= width) {
      _notices.writeln('> $inline${caretAtEnd ? '|' : ''}');
      return;
    }
    var focusedIndex = pieces.indexWhere((piece) => piece.focused);
    if (focusedIndex < 0) {
      focusedIndex = pieces.isEmpty ? 0 : pieces.length - 1;
    }
    final budget = width - 2;
    final focusedCells = pieces.isEmpty ? 0 : _pieceCells(pieces[focusedIndex]);
    if (budget < focusedCells + (caretAtEnd ? 1 : 0)) {
      for (final piece in pieces) {
        if (piece.isLiteral) {
          _notices.writeln('  literal "${piece.text}"');
        } else {
          final index = piece.slotIndex!;
          final value = piece.slotValue!;
          _notices.writeln(
            'Slot ${index + 1}: ${value.isEmpty ? 'empty' : value} (${piece.slotDescription})${piece.focused ? ' [focused]' : ''}.',
          );
        }
      }
      return;
    }
    var start = focusedIndex;
    var end = focusedIndex + 1;
    var used = focusedCells;
    var grew = true;
    while (grew) {
      grew = false;
      if (start > 0 && used + _pieceCells(pieces[start - 1]) <= budget) {
        start--;
        used += _pieceCells(pieces[start]);
        grew = true;
      }
      if (end < pieces.length && used + _pieceCells(pieces[end]) <= budget) {
        used += _pieceCells(pieces[end]);
        end++;
        grew = true;
      }
    }
    final window = pieces.sublist(start, end).map((piece) => piece.text).join();
    _notices.writeln(
      '> ${start > 0 ? '<' : ''}$window${caretAtEnd ? '|' : ''}${end < pieces.length ? '>' : ''}',
    );
  }

  void _writeFixedOpening(MaskedInputProjection projection) {
    final hint = projection.text?.value ?? '';
    // This ordering is intentionally structure-dependent and is preserved
    // from the legacy component: non-heading compact guidance precedes the
    // first draft state, while heading structures place it after that state.
    if (!_notices.heads) _notices.hint(hint);
    _notices.opening(
      projection.title?.value ?? '',
      projection.body?.value ?? '',
    );
    final draft = projection.draft;
    if (draft != null) {
      for (final piece in draft.pieces) {
        if (piece.isLiteral) continue;
        final index = piece.slotIndex!;
        final value = piece.slotValue!;
        _notices.writeln(
          'Slot ${index + 1}: ${value.isEmpty ? 'empty' : value} (${piece.slotDescription}).',
        );
      }
    }
    if (_notices.heads) _notices.hint(hint);
  }

  void _writeMaskedProjection(MaskedInputProjection projection) {
    switch (projection.kind) {
      case MaskedInputProjectionKind.opening:
        _currentOpeningTitle = projection.title?.value;
        _currentOpeningBody = projection.body?.value;
        if (!_opened) {
          _opened = true;
          transcript?._event(
            TextInputPresentationEventKind.opened,
            text: projection.label.value,
          );
        }
        _notices.opening(
          projection.title?.value ?? '',
          projection.body?.value ?? '',
        );
      case MaskedInputProjectionKind.heading:
        if (!_opened) {
          _opened = true;
          transcript?._event(
            TextInputPresentationEventKind.opened,
            text: projection.label.value,
          );
        }
        _notices.heading(projection.text?.value ?? '');
      case MaskedInputProjectionKind.hint:
        _currentDraftHint = projection.text?.value;
        _notices.hint(projection.text?.value ?? '');
      case MaskedInputProjectionKind.warning:
        final text = projection.text?.value ?? '';
        if (text == 'Required slots are incomplete.') {
          transcript?._event(
            TextInputPresentationEventKind.validation,
            text: text,
          );
        }
        _notices.warning(text);
      case MaskedInputProjectionKind.line:
        final text = projection.text?.value ?? '';
        if (text.startsWith('Help:')) {
          transcript?._event(TextInputPresentationEventKind.help);
        }
        _notices.writeln(text);
      case MaskedInputProjectionKind.draft:
        final draft = projection.draft;
        if (draft == null) return;
        _currentDraft = draft;
        transcript?._view(
          TextInputCurrentView(
            text: draft.pieces
                .map((piece) => piece.slotValue ?? piece.text)
                .join(),
            caret: draft.focus,
            containsPaste: draft.containsPaste,
          ),
        );
        if (interaction == PromptSurfaceInteraction.rich) {
          runtime.registerPromptRepaint(_repaintDraft);
        }
        _writeDraft(draft);
      case MaskedInputProjectionKind.fixedOpening:
        if (!_opened) {
          _opened = true;
          transcript?._event(
            TextInputPresentationEventKind.opened,
            text: projection.label.value,
          );
        }
        _writeFixedOpening(projection);
    }
  }

  /// Repaints the current rich masked draft after a resize. Unlike TextInput's
  /// editable row this component's repaint is a complete stage representation,
  /// exactly as the pre-migration mask renderer rewrote opening, draft and
  /// guidance rows for its repaint callback.
  void _repaintDraft() {
    final title = _currentOpeningTitle;
    final body = _currentOpeningBody;
    final draft = _currentDraft;
    final hint = _currentDraftHint;
    if (title == null || body == null || draft == null || hint == null) return;
    _notices.opening(title, body);
    _writeDraft(draft);
    _notices.hint(hint);
  }

  @override
  void present(PresentationProjection projection) {
    if (projection is TextInputProjection) {
      lineEditor.present(projection);
      return;
    }
    if (projection is! MaskedInputProjection) {
      throw ArgumentError.value(
        projection,
        'projection',
        'Masked input behavior submitted an unknown projection.',
      );
    }
    runtime.write(() => _writeMaskedProjection(projection));
  }

  void finish() => lineEditor.finish();
}

/// Runs the projection-based masked-input behavior through the owned session.
Future<PromptResult<MaskedValue>> promptProjectionMaskedInputWithSession(
  TerminalSession session, {
  required String label,
  required List<MaskTemplate> templates,
  MaskedValue? initialValue,
  MaskInterpretation interpretation = MaskInterpretation.automatic,
  InstructionDisplay instructions = InstructionDisplay.themeDefault,
  List<String> supplementaryHelp = const [],
  required ColorTheme colors,
  required PromptStructure structure,
}) => session._promptRunner<MaskedValue>((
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
    return Unavailable<MaskedValue>(resolution.unavailableReason!);
  }
  final adapter = ProjectionMaskedInputSessionAdapter(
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
  final PromptResult<MaskedValue> result;
  try {
    result = await ProjectionMaskedInput(
      label,
      templates: templates,
      initialValue: initialValue,
      interpretation: interpretation,
      supplementaryHelp: supplementaryHelp,
    ).prompt(adapter);
    final transcript = scripted.transcript;
    if (transcript != null) {
      if (result is Cancelled<MaskedValue>) {
        transcript._event(TextInputPresentationEventKind.cancelled);
      } else if (result is Interrupted<MaskedValue>) {
        transcript._event(TextInputPresentationEventKind.interrupted);
      } else if (result is InputEnded<MaskedValue>) {
        transcript._event(TextInputPresentationEventKind.inputEnded);
      }
    }
  } finally {
    adapter.finish();
  }
  return result;
});
