import 'dart:async';

import 'package:trelis/src/background_query.dart';

/// Records scripted output and completes when a background query is written.
final class BackgroundQuerySink implements StringSink {
  final _buffer = StringBuffer();
  final requested = Completer<void>();

  String get text => _buffer.toString();

  @override
  void write(Object? object) {
    _buffer.write(object);
    if (text.contains(osc11BackgroundRequest) && !requested.isCompleted) {
      requested.complete();
    }
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    for (final object in objects) {
      write(object);
      if (separator.isNotEmpty) write(separator);
    }
  }

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) {
    write(object);
    write('\n');
  }
}
