import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:path/path.dart' as p;

void main() {
  final separator = buildArtistSeparatorRegex(defaultArtistDelimiters);
  final exclusions = {for (final name in defaultArtistDelimiterExclusions) name.toLowerCase()};

  group('splitArtists', () {
    test('respects exclusions and word boundaries while deduplicating in billing order', () {
      expect(splitArtists('  ', separator: separator, exclusions: exclusions), ['Unknown Artist']);
      expect(splitArtists(null, separator: separator, exclusions: exclusions), ['Unknown Artist']);
      expect(splitArtists('AC/DC', separator: separator, exclusions: exclusions), ['AC/DC']);
      expect(splitArtists('earth, wind & fire', separator: separator, exclusions: exclusions), [
        'earth, wind & fire',
      ]);
      expect(splitArtists('Shift After Dawn', separator: separator, exclusions: exclusions), [
        'Shift After Dawn',
      ]);
      expect(
        splitArtists(
          'Daft Punk feat. Pharrell Williams, daft punk & Nile Rodgers',
          separator: separator,
          exclusions: exclusions,
        ),
        ['Daft Punk', 'Pharrell Williams', 'Nile Rodgers'],
      );
    });
  });

  group('isCompilationAlbumArtist', () {
    test('detects compilations and multi-artist strings without flagging excluded bands', () {
      expect(
        isCompilationAlbumArtist('Various Artists', separator: separator, exclusions: exclusions),
        isTrue,
      );
      expect(
        isCompilationAlbumArtist('Soundtrack', separator: separator, exclusions: exclusions),
        isTrue,
      );
      expect(
        isCompilationAlbumArtist(
          'Artist A & Artist B',
          separator: separator,
          exclusions: exclusions,
        ),
        isTrue,
      );
      expect(
        isCompilationAlbumArtist('Simon & Garfunkel', separator: separator, exclusions: exclusions),
        isFalse,
      );
      expect(
        isCompilationAlbumArtist('Pink Floyd', separator: separator, exclusions: exclusions),
        isFalse,
      );
    });
  });

  group('saveArtworkToCache', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('nordplayer_art_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('hashes bytes deterministically, maps mime types, and skips empty input', () async {
      expect(await saveArtworkToCache(tempDir, Uint8List(0)), isNull);

      final bytesA = Uint8List.fromList([1, 2, 3, 4]);
      final bytesB = Uint8List.fromList([5, 6, 7, 8]);

      final pngName1 = await saveArtworkToCache(tempDir, bytesA, mimeType: 'image/png');
      final pngName2 = await saveArtworkToCache(tempDir, bytesA, mimeType: 'image/png');
      final webpName = await saveArtworkToCache(tempDir, bytesB, mimeType: 'image/webp');
      final jpgName = await saveArtworkToCache(tempDir, bytesB);

      expect(pngName1, isNotNull);
      expect(pngName1, endsWith('.png'));
      expect(pngName2, pngName1);
      expect(webpName, endsWith('.webp'));
      expect(jpgName, endsWith('.jpg'));
      expect(File(p.join(tempDir.path, pngName1!)).readAsBytesSync(), bytesA);
      expect(tempDir.listSync(), hasLength(3));
    });
  });
}
