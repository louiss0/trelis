import 'dart:io';

import 'package:image/image.dart' as img;

const frameDurationCentiseconds = 50;
const frameIds = <int>[
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  31,
  32,
  33,
  34,
  35,
  36,
  37,
  38,
  39,
  40,
  41,
  42,
  43,
  44,
  45,
  46,
  47,
  48,
  49,
  50,
];

void main() {
  final brandDirectory = Directory('assets/brand');
  final encoder = img.GifEncoder(
    delay: frameDurationCentiseconds,
    repeat: 0,
    numColors: 256,
    quantizerType: img.QuantizerType.neural,
    samplingFactor: 1,
    dither: img.DitherKernel.none,
  );

  for (final index in frameIds) {
    final stem = 'trelis-${index.toString().padLeft(2, '0')}';
    final file = File('${brandDirectory.path}/$stem.png');
    final frame = img.decodePng(file.readAsBytesSync());
    if (frame == null) {
      throw StateError('Could not decode ${file.path}');
    }
    encoder.addFrame(frame, duration: frameDurationCentiseconds);
  }

  final gif = encoder.finish();
  if (gif == null) {
    throw StateError('GIF encoder did not produce output');
  }
  final output = File('${brandDirectory.path}/trelis-brand.gif');
  output.writeAsBytesSync(gif);
  stdout.writeln(
    'Generated ${output.path} with ${frameIds.length} single-theme frames',
  );
}
