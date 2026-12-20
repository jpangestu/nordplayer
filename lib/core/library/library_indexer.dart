import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/library/library_scanner.dart';
import 'package:nordplayer/core/library/metadata_reader.dart';
import 'package:nordplayer/core/utils/directory_helper.dart';
import 'package:nordplayer/database/database.dart';
import 'package:path/path.dart' as p;

/// Provides the singleton [LibraryIndexer] coordinating scans, tag reads, and DB writes.
final Provider<LibraryIndexer> libraryIndexerProvider = Provider<LibraryIndexer>((ref) {
  final indexer = LibraryIndexer(
    db: ref.watch(appDatabaseProvider),
    config: ref.read(appConfigProvider).library,
  );
  ref.onDispose(indexer.dispose);
  return indexer;
});

/// Coordinates serialized library scanning, metadata extraction, artwork caching, and DB upserts.
final class LibraryIndexer({
  required final AppDatabase _db,
  required final LibraryConfig _config,
  final TagReader _tagReader = const HaudiotaggerTagReader(),
  final Future<Directory> Function() _getArtworkCacheDir = getAlbumArtCacheDirectory,
}) {
  static const int _batchSize = 50;
  static const int _maxConcurrentTagReads = 6;

  final ValueNotifier<LibraryIndexProgress> _progress = ValueNotifier(LibraryIndexProgress.idle);
  Future<void> _queue = Future<void>.value();

  /// Reactive progress snapshot for scan and reindex runs.
  ValueListenable<LibraryIndexProgress> get progress => _progress;

  void dispose() {
    _progress.dispose();
  }

  /// Scans tracked directories, reconciles moves/missing/restored rows, and indexes changes.
  Future<LibraryScanSummary> scanLibrary() {
    return _enqueue(LibraryIndexPhase.scanning, () async {
      final existingTracks = await _db.loadScanSnapshots();
      final diff = await scanLibraryDirectories(
        trackedDirectories: _config.directories.value,
        ignoredDirectories: _config.ignoredDirectories.value,
        existingTracks: existingTracks,
        onProgress: (processed, total) {
          _progress.value = LibraryIndexProgress(
            phase: LibraryIndexPhase.scanning,
            processed: processed,
            total: total,
          );
        },
      );

      if (!diff.hasChanges) return const LibraryScanSummary();

      await _db.applyScanStatusChanges(
        movedTracks: diff.movedTracks,
        missingTrackIds: diff.missingTrackIds,
        restoredTrackIds: diff.restoredTrackIds,
      );

      final workItems = <({int? trackId, ScannedAudioFile file})>[
        for (final file in diff.newFiles) (trackId: null, file: file),
        for (final match in diff.modifiedTracks) (trackId: match.trackId, file: match.file),
      ];

      if (workItems.isNotEmpty) {
        await _indexFileBatch(workItems);
      }

      if (diff.modifiedTracks.isNotEmpty || diff.missingTrackIds.isNotEmpty) {
        await _db.deleteOrphanedMetadata();
      }

      return LibraryScanSummary(
        added: diff.newFiles.length,
        modified: diff.modifiedTracks.length,
        moved: diff.movedTracks.length,
        missing: diff.missingTrackIds.length,
        restored: diff.restoredTrackIds.length,
      );
    });
  }

  /// Re-reads metadata tags for all non-missing tracks and prunes orphaned artists/albums.
  Future<int> reindexAll() {
    return _enqueue(LibraryIndexPhase.indexing, () async {
      final tracks = await _db.loadTracksForReindex();
      final workItems = <({int? trackId, ScannedAudioFile file})>[
        for (final track in tracks)
          if (await File(track.file.filePath).exists()) (trackId: track.trackId, file: track.file),
      ];

      if (workItems.isNotEmpty) {
        await _indexFileBatch(workItems);
      }
      await _db.deleteOrphanedMetadata();

      return workItems.length;
    });
  }

  /// Runs [work] strictly after any previously queued scan or reindex finishes,
  /// updating [_progress] to [initialPhase], `idle` on success, or `lastError` on failure.
  Future<T> _enqueue<T>(LibraryIndexPhase initialPhase, Future<T> Function() work) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      _progress.value = LibraryIndexProgress(phase: initialPhase);
      try {
        final result = await work();
        _progress.value = LibraryIndexProgress.idle;
        completer.complete(result);
      } catch (error, stackTrace) {
        _progress.value = LibraryIndexProgress(lastError: error.toString());
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> _indexFileBatch(List<({int? trackId, ScannedAudioFile file})> items) async {
    final separator = buildArtistSeparatorRegex(_config.artistDelimiters.value);
    final exclusions = {
      for (final name in _config.artistDelimiterExclusions.value)
        if (name.trim().isNotEmpty) name.trim().toLowerCase(),
    };
    final artCacheDir = await _getArtworkCacheDir();
    final total = items.length;
    var processed = 0;

    _progress.value = LibraryIndexProgress(
      phase: LibraryIndexPhase.indexing,
      processed: 0,
      total: total,
    );

    for (var start = 0; start < total; start += _batchSize) {
      final end = (start + _batchSize < total) ? start + _batchSize : total;
      final chunk = items.sublist(start, end);
      final upserts = <TrackUpsert>[];

      var nextIndex = 0;
      Future<void> worker() async {
        while (true) {
          final index = nextIndex++;
          if (index >= chunk.length) return;

          final item = chunk[index];
          final tags = await _tagReader.readTags(item.file.filePath);
          final artworkBytes = tags?.artworkBytes;
          final artworkHash = artworkBytes != null && artworkBytes.isNotEmpty
              ? await saveArtworkToCache(artCacheDir, artworkBytes, mimeType: tags?.artworkMimeType)
              : null;

          final title =
              _trimmedOrNull(tags?.title) ??
              _trimmedOrNull(p.basenameWithoutExtension(item.file.filePath)) ??
              item.file.filePath;
          final artistNames = splitArtists(
            tags?.artist,
            separator: separator,
            exclusions: exclusions,
          );
          final albumTitle = _trimmedOrNull(tags?.album) ?? 'Unknown Album';
          final albumArtist = _trimmedOrNull(tags?.albumArtist) ?? artistNames.first;
          final isCompilation = isCompilationAlbumArtist(
            albumArtist,
            separator: separator,
            exclusions: exclusions,
          );

          upserts.add(
            TrackUpsert(
              trackId: item.trackId,
              file: item.file,
              title: title,
              artistNames: artistNames,
              albumTitle: albumTitle,
              albumArtist: albumArtist,
              isCompilation: isCompilation,
              trackNumber: tags?.trackNumber,
              trackTotal: tags?.trackTotal,
              discNumber: tags?.discNumber,
              discTotal: tags?.discTotal,
              durationMs: tags?.durationMs ?? 0,
              genre: _trimmedOrNull(tags?.genre),
              year: tags?.year,
              artworkHash: artworkHash,
            ),
          );
        }
      }

      final workerCount = chunk.length < _maxConcurrentTagReads
          ? chunk.length
          : _maxConcurrentTagReads;
      await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);

      await _db.upsertTracksBatch(upserts);

      processed += chunk.length;
      _progress.value = LibraryIndexProgress(
        phase: LibraryIndexPhase.indexing,
        processed: processed,
        total: total,
      );
    }
  }

  String? _trimmedOrNull(String? value) {
    final trimmed = value?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }
}

/// Active phase of [LibraryIndexer].
enum LibraryIndexPhase { idle, scanning, indexing }

/// Snapshot of [LibraryIndexer]'s current execution state and progress.
@immutable
final class const LibraryIndexProgress({
  final LibraryIndexPhase phase = LibraryIndexPhase.idle,
  final int processed = 0,
  final int total = 0,
  final String? lastError,
}) {
  static const LibraryIndexProgress idle = LibraryIndexProgress();

  bool get isBusy => phase != LibraryIndexPhase.idle;
}

/// Counts of database changes applied by a completed [LibraryIndexer.scanLibrary] run.
@immutable
final class const LibraryScanSummary({
  final int added = 0,
  final int modified = 0,
  final int moved = 0,
  final int missing = 0,
  final int restored = 0,
});
