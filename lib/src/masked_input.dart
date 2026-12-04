part of 'text_input.dart';

/// The display cells of one mask fragment using the shared measurement policy.
int _maskCells(String text) =>
    TextDisplayMap(text).entries
        .fold(0, (total, entry) => total + entry.cellWidth);

/// Wraps transcript notices so each one stays inside the declared width.
///
/// Inline editor repaints use [write] and are unaffected: only whole notices
/// start a new line, so wrapping them cannot overwrite an editable line. When
/// the component declares a rail or branch structure, each notice is also a
/// block inside that spine: [hint] closes the structural line for the compact
/// hint, and later notices continue it.
final class _WrappedNotices implements StringSink {
  _WrappedNotices(
    this._output,
    this._width, {
    PromptStructure structure = PromptStructure.plain,
    bool ascii = true,
    ColorTheme colors = ColorThemes.terminalDefault,
  }) : _spine = usesStructureFraming(structure)
           ? _StructureSpine(
               structure: structure,
               ascii: ascii,
               width: _width(),
               background: colors.background,
               border: colors.border,
               outputProfile: null,
             )
           : null,
       _colors = colors;

  final StringSink _output;
  final int? Function() _width;
  final _StructureSpine? _spine;
  final ColorTheme _colors;

  @override
  void write(Object? object) => _output.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _output.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _output.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _emit('$object');

  /// Writes one refusal or validation notice.
  ///
  /// The component's words are unchanged: a grammar that declares typed
  /// prefixes presents the line as a `warning:` row, and every other structure
  /// writes the block it always wrote, because only the diagnostic grammar
  /// spells a label for the event kind.
  void warning(Object? object) => _emit('$object', event: StageEvent.warning);

  /// Writes the compact hint that closes the current structural line.
  ///
  /// A heading structure keeps the hint under its body rows with its own marker,
  /// which is the declared hint placement. Every other structure keeps the block
  /// it always wrote, so the rail, branch and enclosing bytes are unchanged.
  void hint(Object? object) {
    final spine = _spine;
    if (spine != null && spine.heads) {
      spine.width = _width();
      spine.hint(_output, '$object', foreground: _colors.foreground);
      return;
    }
    _emit('$object', closes: true);
  }

  /// Whether a heading structure decorates this component's output.
  bool get heads => _spine?.heads ?? false;

  /// Writes one stage heading, decorated by a heading structure.
  ///
  /// A structure without a heading grammar keeps the single block it always
  /// wrote, so the reference, rail, branch and enclosing presentations keep
  /// their bytes.
  void heading(Object? object) {
    final spine = _spine;
    final text = '$object';
    if (spine == null) {
      _emit(text);
      return;
    }
    spine.width = _width();
    spine.heading(_output, text, foreground: _colors.foreground);
  }

  /// Writes one stage opening: a heading and the text that belongs under it.
  void opening(Object? title, Object? body) {
    final spine = _spine;
    if (spine == null) {
      _emit('$title $body');
      return;
    }
    spine.width = _width();
    spine.opening(
      _output,
      title: '$title',
      body: '$body',
      foreground: _colors.foreground,
      bodyForeground: _colors.foreground,
    );
  }

  void _emit(
    String text, {
    bool closes = false,
    StageEvent event = StageEvent.body,
  }) {
    final spine = _spine;
    if (spine == null) {
      final width = _width();
      if (width == null) {
        _output.writeln(text);
        return;
      }
      _writeWrappedText(_output, text, width);
      return;
    }
    spine.width = _width();
    spine.write(
      _output,
      text,
      foreground: _colors.foreground,
      closes: closes,
      event: event,
    );
  }
}
