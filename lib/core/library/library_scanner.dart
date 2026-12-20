import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:nordplayer/core/library/library_directories.dart';
import 'package:path/path.dart' as p;

/// Audio file extensions recognized during library scanning.
const Set<String> supportedAudioExtensions = {
  '.mp3',
  '.flac',
  '.m4a',
  '.mp4',
  '.ogg',
  '.oga',
  '.opus',
  '.wav',
  '.aiff',
  '.aif',
  '.ape',
  '.wv',
  '.aac',
  '.wma',
  '.mka',
};

const int _fnvOffsetBasis64 = (0xcbf29ce4 << 32) | 0x84222325;
const int _fnvPrime64 = 0x00000100000001B3;
const int _partialHashChunkBytes = 16 * 1024;
const int _progressReportInterval = 25;

// ====== Hashing ==================================================================================

/// Computes a 64-bit FNV-1a hash over [bytes], continuing from [seed].
int hashBytes64(List<int> bytes, [int seed = _fnvOffsetBasis64]) {
  var hash = seed;
  for (final byte in bytes) {
    hash ^= byte;
    hash *= _fnvPrime64;
  }
  return hash;
}

/// Computes a 16-character lowercase hex 64-bit FNV-1a hash over [bytes].
String hashBytesHex64(List<int> bytes) => _formatHex64(hashBytes64(bytes));

/// Formats a 64-bit integer as a zero-padded 16-character lowercase hex string.
String _formatHex64(int hash) {
  final high = (hash >>> 32).toRadixString(16).padLeft(8, '0');
  final low = (hash & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return '$high$low';
}

/// Computes a format-agnostic partial hash (`<hex64>_<size>`) for move/rename detection.
///
/// Hashes the entire file when `size <= 48 KB`; otherwise hashes the first, middle, and last
/// 16 KB chunks so large lossless files do not need to be read in full.
String computePartialFileHash(File file, {int? fileSize}) {
  final raf = file.openSync(mode: FileMode.read);
  try {
    final size = fileSize ?? raf.lengthSync();
    var hash = _fnvOffsetBasis64;

    if (size <= _partialHashChunkBytes * 3) {
      hash = hashBytes64(raf.readSync(size), hash);
    } else {
      final middleOffset = (size - _partialHashChunkBytes) ~/ 2;
      final endOffset = size - _partialHashChunkBytes;

      hash = hashBytes64(raf.readSync(_partialHashChunkBytes), hash);

      raf.setPositionSync(middleOffset);
      hash = hashBytes64(raf.readSync(_partialHashChunkBytes), hash);

      raf.setPositionSync(endOffset);
      hash = hashBytes64(raf.readSync(_partialHashChunkBytes), hash);
    }

    return '${_formatHex64(hash)}_$size';
  } finally {
    raf.closeSync();
  }
}

// ====== Models ===================================================================================

/// Minimal existing-track state passed into the scanner isolate for diffing.
final class const ExistingTrackSnapshot({
  required final int id,
  required final String pathKey,
  required final int lastModifiedMs,
  required final int fileSize,
  required final String contentHash,
  required final bool isMissing,
});

/// Metadata collected for a new, modified, or moved audio file on disk.
final class const ScannedAudioFile({
  required final String filePath,
  required final String pathKey,
  required final int lastModifiedMs,
  required final int fileSize,
  required final String contentHash,
});

/// Links an existing database track ID to a modified or moved [ScannedAudioFile] on disk.
final class const TrackFileMatch({
  required final int trackId,
  required final ScannedAudioFile file,
});

/// Result of comparing tracked directories on disk against existing database tracks.
final class const LibraryScanDiff({
  required final List<ScannedAudioFile> newFiles,
  required final List<TrackFileMatch> modifiedTracks,
  required final List<TrackFileMatch> movedTracks,
  required final List<int> missingTrackIds,
  required final List<int> restoredTrackIds,
}) {
  bool get hasChanges =>
      newFiles.isNotEmpty ||
      modifiedTracks.isNotEmpty ||
      movedTracks.isNotEmpty ||
      missingTrackIds.isNotEmpty ||
      restoredTrackIds.isNotEmpty;
}

// ====== Scanner ==================================================================================

/// Walks [trackedDirectories] in a background isolate and computes a [LibraryScanDiff] against
/// [existingTracks], skipping [ignoredDirectories] subtrees and unchanged files.
Future<LibraryScanDiff> scanLibraryDirectories({
  required List<String> trackedDirectories,
  List<String> ignoredDirectories = const [],
  List<ExistingTrackSnapshot> existingTracks = const [],
  Set<String> supportedExtensions = supportedAudioExtensions,
  void Function(int processed, int total)? onProgress,
}) async {
  final tracked = List<String>.of(trackedDirectories, growable: false);
  final ignored = List<String>.of(ignoredDirectories, growable: false);
  final existing = List<ExistingTrackSnapshot>.of(existingTracks, growable: false);
  final extensions = Set<String>.of(supportedExtensions);

  final receivePort = onProgress != null ? ReceivePort() : null;
  final subscription = receivePort?.listen((message) {
    if (message is (int, int)) {
      onProgress!(message.$1, message.$2);
    }
  });

  try {
    return await Isolate.run(
      _buildScanClosure(
        trackedDirectories: tracked,
        ignoredDirectories: ignored,
        existingTracks: existing,
        supportedExtensions: extensions,
        sendPort: receivePort?.sendPort,
      ),
    );
  } finally {
    await subscription?.cancel();
    receivePort?.close();
  }
}

/// Builds an isolate closure in a top-level scope so unsendable locals from [scanLibraryDirectories]
/// (`onProgress`, `ReceivePort`, `StreamSubscription`) are never captured.
FutureOr<LibraryScanDiff> Function() _buildScanClosure({
  required List<String> trackedDirectories,
  required List<String> ignoredDirectories,
  required List<ExistingTrackSnapshot> existingTracks,
  required Set<String> supportedExtensions,
  SendPort? sendPort,
}) {
  return () => _scanDirectories(
    trackedDirectories: trackedDirectories,
    ignoredDirectories: ignoredDirectories,
    existingTracks: existingTracks,
    supportedExtensions: supportedExtensions,
    sendPort: sendPort,
  );
}

typedef _FoundFileStat = ({String filePath, String pathKey, int lastModifiedMs, int fileSize});

LibraryScanDiff _scanDirectories({
  required List<String> trackedDirectories,
  required List<String> ignoredDirectories,
  required List<ExistingTrackSnapshot> existingTracks,
  required Set<String> supportedExtensions,
  SendPort? sendPort,
}) {
  final ignoredKeys = <String>{
    for (final dir in ignoredDirectories)
      if (canonicalPathKey(dir) case final key when key.isNotEmpty) key,
  };

  final stack = <Directory>[];
  for (final rawRoot in trackedDirectories) {
    final normalized = normalizeDirectoryPath(rawRoot);
    if (normalized.isEmpty) continue;
    final dir = Directory(normalized);
    if (dir.existsSync()) {
      stack.add(dir);
    }
  }

  // Iterative walk so ignored subtrees are skipped before listing their contents.
  final visitedDirKeys = <String>{};
  final foundFiles = <String, _FoundFileStat>{};

  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    final dirKey = canonicalPathKey(dir.path);
    if (dirKey.isEmpty || ignoredKeys.contains(dirKey) || !visitedDirKeys.add(dirKey)) {
      continue;
    }

    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(recursive: false, followLinks: false);
    } on FileSystemException {
      continue;
    }

    for (final entity in entries) {
      if (entity is Directory) {
        stack.add(entity);
        continue;
      }
      if (entity is! File) continue;

      final ext = p.extension(entity.path).toLowerCase();
      if (!supportedExtensions.contains(ext)) continue;

      final FileStat stat;
      try {
        stat = entity.statSync();
      } on FileSystemException {
        continue;
      }
      if (stat.type != FileSystemEntityType.file) continue;

      final normalizedPath = p.normalize(entity.path);
      final pathKey = p.canonicalize(normalizedPath);
      if (pathKey.isEmpty) continue;

      foundFiles[pathKey] = (
        filePath: normalizedPath,
        pathKey: pathKey,
        lastModifiedMs: stat.modified.millisecondsSinceEpoch,
        fileSize: stat.size,
      );
    }
  }

  final existingByPathKey = <String, ExistingTrackSnapshot>{
    for (final track in existingTracks) track.pathKey: track,
  };

  final restoredTrackIds = <int>[];
  final modifiedTracks = <TrackFileMatch>[];
  final unmatchedNewFiles = <ScannedAudioFile>[];

  final total = foundFiles.length;
  var processed = 0;
  if (total == 0) {
    sendPort?.send((0, 0));
  }

  for (final found in foundFiles.values) {
    final existing = existingByPathKey[found.pathKey];
    if (existing != null &&
        existing.lastModifiedMs == found.lastModifiedMs &&
        existing.fileSize == found.fileSize) {
      if (existing.isMissing) {
        restoredTrackIds.add(existing.id);
      }
    } else {
      try {
        final contentHash = computePartialFileHash(File(found.filePath), fileSize: found.fileSize);
        final scanned = ScannedAudioFile(
          filePath: found.filePath,
          pathKey: found.pathKey,
          lastModifiedMs: found.lastModifiedMs,
          fileSize: found.fileSize,
          contentHash: contentHash,
        );
        if (existing != null) {
          modifiedTracks.add(TrackFileMatch(trackId: existing.id, file: scanned));
        } else {
          unmatchedNewFiles.add(scanned);
        }
      } on FileSystemException {
        // File vanished or became unreadable mid-scan; skip it.
      }
    }

    processed++;
    if (processed % _progressReportInterval == 0 || processed == total) {
      sendPort?.send((processed, total));
    }
  }

  final absentTracks = [
    for (final track in existingTracks)
      if (!foundFiles.containsKey(track.pathKey)) track,
  ];
  final absentByHash = <String, List<ExistingTrackSnapshot>>{};
  for (final track in absentTracks) {
    (absentByHash[track.contentHash] ??= <ExistingTrackSnapshot>[]).add(track);
  }

  final reconnectedIds = <int>{};
  final movedTracks = <TrackFileMatch>[];
  final newFiles = <ScannedAudioFile>[];

  for (final file in unmatchedNewFiles) {
    final candidates = absentByHash[file.contentHash];
    if (candidates != null && candidates.isNotEmpty) {
      final matched = candidates.removeAt(0);
      reconnectedIds.add(matched.id);
      movedTracks.add(TrackFileMatch(trackId: matched.id, file: file));
    } else {
      newFiles.add(file);
    }
  }

  final missingTrackIds = [
    for (final track in absentTracks)
      if (!track.isMissing && !reconnectedIds.contains(track.id)) track.id,
  ];

  return LibraryScanDiff(
    newFiles: newFiles,
    modifiedTracks: modifiedTracks,
    movedTracks: movedTracks,
    missingTrackIds: missingTrackIds,
    restoredTrackIds: restoredTrackIds,
  );
}
