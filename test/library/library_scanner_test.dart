import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:path/path.dart' as p;

File _writeBytes(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

ExistingTrackSnapshot _snapshotFromFile(
  int id,
  File file, {
  bool isMissing = false,
  String? contentHash,
  int? lastModifiedMs,
  int? fileSize,
}) {
  final stat = file.statSync();
  return ExistingTrackSnapshot(
    id: id,
    pathKey: canonicalPathKey(file.path),
    lastModifiedMs: lastModifiedMs ?? stat.modified.millisecondsSinceEpoch,
    fileSize: fileSize ?? stat.size,
    contentHash: contentHash ?? computePartialFileHash(file, fileSize: stat.size),
    isMissing: isMissing,
  );
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('nordplayer_scanner_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('computePartialFileHash', () {
    test('returns deterministic hex64_size for small files and reacts to size changes', () {
      final file = _writeBytes(
        p.join(tempDir.path, 'small.mp3'),
        List.generate(1024, (i) => i % 251),
      );
      final hash1 = computePartialFileHash(file);
      final hash2 = computePartialFileHash(file);

      expect(hash1, hash2);
      expect(hash1, matches(RegExp(r'^[0-9a-f]{16}_1024$')));

      file.writeAsBytesSync(List.generate(1025, (i) => i % 251), flush: true);
      expect(computePartialFileHash(file), isNot(hash1));
    });

    test('detects changes in start, middle, and end chunks of large files', () {
      final base = List<int>.generate(80 * 1024, (i) => (i * 31) & 0xFF);
      final file = _writeBytes(p.join(tempDir.path, 'large.flac'), base);
      final baseHash = computePartialFileHash(file);

      for (final offset in [10, 40 * 1024, base.length - 10]) {
        final modified = List<int>.of(base);
        modified[offset] ^= 0xFF;
        file.writeAsBytesSync(modified, flush: true);
        expect(computePartialFileHash(file), isNot(baseHash), reason: 'offset $offset');
      }
    });
  });

  group('scanLibraryDirectories', () {
    test(
      'discovers supported audio files, filters non-audio, and prunes ignored subtrees',
      () async {
        final root = p.join(tempDir.path, 'music');
        final ignored = p.join(root, 'podcasts');

        final mp3 = _writeBytes(p.join(root, 'artist', 'song.mp3'), [1, 2, 3]);
        final flac = _writeBytes(p.join(root, 'ALBUM', 'track.FLAC'), [4, 5, 6]);
        _writeBytes(p.join(root, 'notes.txt'), [7, 8, 9]);
        _writeBytes(p.join(root, 'v1.0', 'readme'), [10, 11, 12]);
        _writeBytes(p.join(ignored, 'ep1.mp3'), [13, 14, 15]);
        _writeBytes(p.join(ignored, 'nested', 'ep2.ogg'), [16, 17, 18]);

        final diff = await scanLibraryDirectories(
          trackedDirectories: [root],
          ignoredDirectories: [ignored],
        );

        expect(diff.hasChanges, isTrue);
        expect(diff.newFiles.map((f) => f.pathKey).toSet(), {
          canonicalPathKey(mp3.path),
          canonicalPathKey(flac.path),
        });
        expect(diff.modifiedTracks, isEmpty);
        expect(diff.movedTracks, isEmpty);
        expect(diff.missingTrackIds, isEmpty);
        expect(diff.restoredTrackIds, isEmpty);
      },
    );

    test('fast-skips unchanged files, restores missing ones, and flags modified files', () async {
      final unchanged = _writeBytes(p.join(tempDir.path, 'a.mp3'), [1, 2, 3, 4]);
      final restored = _writeBytes(p.join(tempDir.path, 'b.mp3'), [5, 6, 7, 8]);
      final modified = _writeBytes(p.join(tempDir.path, 'c.mp3'), [9, 10, 11, 12]);

      final existing = [
        _snapshotFromFile(1, unchanged),
        _snapshotFromFile(2, restored, isMissing: true),
        _snapshotFromFile(3, modified, lastModifiedMs: 1000, fileSize: 4),
      ];

      final diff = await scanLibraryDirectories(
        trackedDirectories: [tempDir.path],
        existingTracks: existing,
      );

      expect(diff.newFiles, isEmpty);
      expect(diff.movedTracks, isEmpty);
      expect(diff.missingTrackIds, isEmpty);
      expect(diff.restoredTrackIds, [2]);
      expect(diff.modifiedTracks.map((m) => m.trackId), [3]);
    });

    test('returns hasChanges false when all tracks match on disk', () async {
      final file = _writeBytes(p.join(tempDir.path, 'same.mp3'), [42, 43, 44]);
      final diff = await scanLibraryDirectories(
        trackedDirectories: [tempDir.path],
        existingTracks: [_snapshotFromFile(1, file)],
      );

      expect(diff.hasChanges, isFalse);
    });

    test('reconnects moved files once per missing hash and skips already-missing tracks', () async {
      final sharedBytes = List<int>.generate(2048, (i) => i % 199);
      final movedFile = _writeBytes(p.join(tempDir.path, 'renamed.mp3'), sharedBytes);
      final sharedHash = computePartialFileHash(movedFile);

      final existing = [
        ExistingTrackSnapshot(
          id: 10,
          pathKey: canonicalPathKey(p.join(tempDir.path, 'old_a.mp3')),
          lastModifiedMs: 1,
          fileSize: sharedBytes.length,
          contentHash: sharedHash,
          isMissing: false,
        ),
        ExistingTrackSnapshot(
          id: 11,
          pathKey: canonicalPathKey(p.join(tempDir.path, 'old_b.mp3')),
          lastModifiedMs: 1,
          fileSize: sharedBytes.length,
          contentHash: sharedHash,
          isMissing: false,
        ),
        ExistingTrackSnapshot(
          id: 12,
          pathKey: canonicalPathKey(p.join(tempDir.path, 'already_gone.mp3')),
          lastModifiedMs: 1,
          fileSize: 10,
          contentHash: '0000000000000001_10',
          isMissing: true,
        ),
      ];

      final diff = await scanLibraryDirectories(
        trackedDirectories: [tempDir.path],
        existingTracks: existing,
      );

      expect(diff.newFiles, isEmpty);
      expect(diff.movedTracks, hasLength(1));
      expect(diff.movedTracks.single.trackId, 10);
      expect(diff.movedTracks.single.file.pathKey, canonicalPathKey(movedFile.path));
      expect(diff.missingTrackIds, [11]);
    });

    test(
      'handles missing root directories and reports progress with unsendable callback',
      () async {
        final missingRoot = p.join(tempDir.path, 'does_not_exist');
        final unsendable = ReceivePort();
        addTearDown(unsendable.close);
        final progress = <(int, int)>[];

        void recordProgress(int processed, int total) {
          // Reference an unsendable object so this callback cannot cross an isolate boundary.
          unsendable.hashCode;
          progress.add((processed, total));
        }

        final emptyDiff = await scanLibraryDirectories(
          trackedDirectories: [missingRoot],
          existingTracks: [
            ExistingTrackSnapshot(
              id: 99,
              pathKey: canonicalPathKey(p.join(missingRoot, 'gone.mp3')),
              lastModifiedMs: 1,
              fileSize: 1,
              contentHash: '0000000000000002_1',
              isMissing: false,
            ),
          ],
          onProgress: recordProgress,
        );

        expect(emptyDiff.missingTrackIds, [99]);
        expect(progress, [(0, 0)]);

        progress.clear();
        _writeBytes(p.join(tempDir.path, 'one.mp3'), [1]);
        _writeBytes(p.join(tempDir.path, 'two.mp3'), [2]);

        await scanLibraryDirectories(
          trackedDirectories: [tempDir.path],
          onProgress: recordProgress,
        );

        expect(progress.last, (2, 2));
      },
    );
  });
}
