import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:test/test.dart';

void main() {
  const brandDirectory = 'assets/brand';
  const candidateCount = 50;

  test('brand candidates are fifty 640x640 SVG and PNG pairs', () {
    for (var index = 1; index <= candidateCount; index++) {
      final stem = 'trelis-${index.toString().padLeft(2, '0')}';
      final svgFile = File('$brandDirectory/$stem.svg');
      final pngFile = File('$brandDirectory/$stem.png');

      expect(svgFile.existsSync(), isTrue, reason: '${svgFile.path} missing');
      expect(pngFile.existsSync(), isTrue, reason: '${pngFile.path} missing');

      final svg = svgFile.readAsStringSync();
      expect(svg, contains('width="640"'), reason: stem);
      expect(svg, contains('height="640"'), reason: stem);
      expect(svg, contains('Trelis'), reason: stem);
      expect(svg, contains('terminal'), reason: stem);
      expect(svg, contains('theme'), reason: stem);
      expect(svg, contains('structural theme'), reason: stem);
      expect(svg, contains('Dart prompting library'), reason: stem);

      final bytes = pngFile.readAsBytesSync();
      expect(bytes.length, greaterThan(24), reason: stem);
      expect(
        bytes.sublist(0, 8),
        equals(const [137, 80, 78, 71, 13, 10, 26, 10]),
        reason: stem,
      );
      final width = ByteData.sublistView(bytes, 16, 20).getUint32(0);
      final height = ByteData.sublistView(bytes, 20, 24).getUint32(0);
      expect(width, 640, reason: stem);
      expect(height, 640, reason: stem);
    }
  });

  test('brand manifest describes fifty candidates and two recommendations', () {
    final manifestFile = File('$brandDirectory/manifest.json');
    expect(manifestFile.existsSync(), isTrue);

    final decoded = jsonDecode(manifestFile.readAsStringSync());
    expect(decoded, isA<Map<String, Object?>>());
    final manifest = decoded as Map<String, Object?>;
    expect(manifest['width'], 640);
    expect(manifest['height'], 640);

    final candidates = manifest['candidates'];
    expect(candidates, isA<List<Object?>>());
    final entries = candidates! as List<Object?>;
    expect(entries, hasLength(candidateCount));

    final ids = <String>{};
    var recommended = 0;
    for (final entry in entries) {
      expect(entry, isA<Map<String, Object?>>());
      final candidate = entry as Map<String, Object?>;
      ids.add(candidate['id']! as String);
      expect(candidate['svg'], endsWith('.svg'));
      expect(candidate['png'], endsWith('.png'));
      expect(candidate['colourTheme'], isA<String>());
      expect(candidate['structuralTheme'], isA<String>());
      expect(candidate['layout'], isA<String>());
      if (candidate['recommended'] == true) {
        recommended++;
      }
    }

    expect(ids, hasLength(candidateCount));
    expect(recommended, 2);
    expect(
      manifest['recommendedIds'],
      unorderedEquals(<String>['trelis-26', 'trelis-30']),
    );

    final recommendedExports = manifest['recommendedExports'];
    expect(recommendedExports, isA<List<Object?>>());
    final exportEntries = recommendedExports! as List<Object?>;
    expect(exportEntries, hasLength(2));
    final exportsByTone = <String, Map<String, Object?>>{};
    for (final entry in exportEntries) {
      expect(entry, isA<Map<String, Object?>>());
      final export = entry as Map<String, Object?>;
      exportsByTone[export['tone']! as String] = export;
    }
    for (final tone in <String>['dark', 'light']) {
      final export = exportsByTone[tone];
      expect(export, isNotNull, reason: tone);
      final fileName = export!['file']! as String;
      final sourceId = export['sourceId']! as String;
      expect(fileName, endsWith('.png'));
      expect(
        File('$brandDirectory/$fileName').readAsBytesSync(),
        equals(File('$brandDirectory/$sourceId.png').readAsBytesSync()),
        reason: tone,
      );
    }

    final indexFile = File('$brandDirectory/index.html');
    expect(indexFile.existsSync(), isTrue);
    expect(indexFile.readAsStringSync(), contains('slideshow.html'));
  });

  test('brand gif animates the thirty single-theme candidates', () {
    final gifFile = File('$brandDirectory/trelis-brand.gif');
    expect(gifFile.existsSync(), isTrue);

    final gif = img.decodeGif(gifFile.readAsBytesSync());
    expect(gif, isNotNull);
    expect(gif!.width, 640);
    expect(gif.height, 640);
    expect(gif.numFrames, 30);
    expect(gif.loopCount, 0);
    expect(gif.frameDuration, 500);
  });

  test('slideshow presents all fifty candidates with playback controls', () {
    final slideshowFile = File('$brandDirectory/slideshow.html');
    expect(slideshowFile.existsSync(), isTrue);

    final slideshow = slideshowFile.readAsStringSync();
    expect(slideshow, contains('trelis-01.png'));
    expect(slideshow, contains('trelis-50.png'));
    expect(slideshow, contains('data-slide-container'));
    expect(
      RegExp(r'"id":\s*"trelis-\d{2}"').allMatches(slideshow),
      hasLength(candidateCount),
    );
    expect(slideshow, contains('ArrowRight'));
    expect(slideshow, contains('ArrowLeft'));
    expect(slideshow, contains('autoplay'));
    expect(slideshow, contains("closest('button')"));
    expect(slideshow, contains('Trelis brand slideshow'));
  });

  test('atlas candidates keep terminal panels clear of feature chips', () {
    for (var index = 11; index <= 20; index++) {
      final stem = 'trelis-${index.toString().padLeft(2, '0')}';
      final svg = File('$brandDirectory/$stem.svg').readAsStringSync();
      final framePattern = RegExp(
        r'<rect x="48" y="([0-9.]+)" width="544" height="([0-9.]+)"',
      );
      final chipPattern = RegExp(
        r'<rect x="48" y="([0-9.]+)" width="[0-9.]+" height="26"',
      );
      final frames = framePattern.allMatches(svg).toList();
      final chips = chipPattern.allMatches(svg).toList();

      expect(frames, hasLength(3), reason: stem);
      expect(chips, isNotEmpty, reason: stem);
      final frameBottom = frames
          .map(
            (match) =>
                double.parse(match.group(1)!) + double.parse(match.group(2)!),
          )
          .reduce((a, b) => a > b ? a : b);
      final chipTop = chips
          .map((match) => double.parse(match.group(1)!))
          .reduce((a, b) => a < b ? a : b);
      expect(frameBottom, lessThanOrEqualTo(chipTop), reason: stem);
    }
  });
}
