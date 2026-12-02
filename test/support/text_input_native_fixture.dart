import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Shared support for the native TextInput fixture routes.
///
/// This library is test-only fixture infrastructure. It is not exported by
/// the package and must not become production API.
const nativeTriggerLimit = Duration(seconds: 60);

Future<bool> fileAppearedWithin(File trigger, Duration limit) async {
  final deadline = DateTime.now().add(limit);
  while (!trigger.existsSync()) {
    if (DateTime.now().isAfter(deadline)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return true;
}

Future<bool> paintedTextWithin(
  NativeFixtureFailingStdout output,
  String text,
  Duration limit,
) async {
  final deadline = DateTime.now().add(limit);
  while (!output.text.contains(text)) {
    if (DateTime.now().isAfter(deadline)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return true;
}

Future<bool> recordedPaintedTextWithin(
  NativeFixtureRecordingStdout output,
  String text,
  Duration limit,
) async {
  final deadline = DateTime.now().add(limit);
  while (!output.text.contains(text)) {
    if (DateTime.now().isAfter(deadline)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return true;
}

/// A real selected output that records painted text while delegating writes.
final class NativeFixtureRecordingStdout implements Stdout {
  NativeFixtureRecordingStdout(this._delegate);

  final Stdout _delegate;
  final StringBuffer _recording = StringBuffer();

  String get text => _recording.toString();

  @override
  bool get hasTerminal => _delegate.hasTerminal;

  @override
  bool get supportsAnsiEscapes => _delegate.supportsAnsiEscapes;

  @override
  int get terminalColumns => _delegate.terminalColumns;

  @override
  int get terminalLines => _delegate.terminalLines;

  @override
  Encoding get encoding => _delegate.encoding;

  @override
  set encoding(Encoding value) => _delegate.encoding = value;

  @override
  Future<void> get done => _delegate.done;

  @override
  void add(List<int> data) => _delegate.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _delegate.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      _delegate.addStream(stream);

  @override
  Future<void> close() => _delegate.close();

  @override
  Future<void> flush() => _delegate.flush();

  void _write(Object? value) {
    _recording.write(value);
    _delegate.write(value);
  }

  @override
  void write(Object? object) => _write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => _write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => _write('$object\n');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class NativeFixtureFailingStdout implements Stdout {
  Object? failure;
  final StringBuffer _recording = StringBuffer();

  String get text => _recording.toString();

  @override
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;

  void _write(Object? value) {
    final armed = failure;
    if (armed != null) throw armed;
    _recording.write(value);
  }

  @override
  void write(Object? object) => _write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => _write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => _write('$object\n');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
