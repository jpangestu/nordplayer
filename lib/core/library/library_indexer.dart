import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/library/library_scanner.dart';
import 'package:nordplayer/core/library/metadata_reader.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';
import 'package:nordplayer/core/utils/directory_helper.dart';
import 'package:nordplayer/database/database.dart';
import 'package:path/path.dart' as p;

/// Provides the singleton [LibraryIndexer] coordinating scans, tag reads, and DB writes.
final Provider<LibraryIndexer> libraryIndexerProvider = Provider<LibraryIndexer>((ref) {
  return LibraryIndexer(
    db: ref.watch(appDatabaseProvider),
    config: ref.read(appConfigProvider).library,
    tasks: ref.read(backgroundTasksProvider.notifier),
  );
});

/// Coordinates serialized library scanning, metadata extraction, artwork caching, and DB upserts.
final class LibraryIndexer({
  required final AppDatabase _db,
  required final LibraryConfig _config,
  final TagReader _tagReader = const HaudiotaggerTagReader(),
  final Future<Directory> Function() _getArtworkCacheDir = getAlbumArtCacheDirectory,
  final BackgroundTasksNotifier? _tasks,
}) {
  static const int _batchSize = 50;
  static const int _maxConcurrentTagReads = 6;
  static const String _scanTaskId = 'library.scan';
  static const String _reindexTaskId = 'library.reindex';

  Future<void> _queue = Future<void>.value();

  /// Scans tracked directories, reconciles moves/missing/restored rows, and indexes changes.
  Future<LibraryScanSummary> scanLibrary() {
    return _enqueue(
      taskId: _scanTaskId,
      taskName: 'Scanning Library',
      initialMessage: 'Scanning folders…',
      formatCompletion: _formatScanSummary,
      work: () async {
        final existingTracks = await _db.loadScanSnapshots();
        final diff = await scanLibraryDirectories(
          trackedDirectories: _config.directories.value,
          ignoredDirectories: _config.ignoredDirectories.value,
          existingTracks: existingTracks,
          onProgress: (processed, total) {
            _tasks?.updateProgress(
              _scanTaskId,
              processed: processed,
              total: total,
              isIndeterminate: total <= 0,
              message: total > 0 ? 'Scanning folders ($processed / $total)' : 'Scanning folders…',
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
          await _indexFileBatch(workItems, taskId: _scanTaskId);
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
      },
    );
  }

  /// Re-reads metadata tags for all non-missing tracks and prunes orphaned artists/albums.
  Future<int> reindexAll() {
    return _enqueue(
      taskId: _reindexTaskId,
      taskName: 'Reindexing Metadata',
      initialMessage: 'Loading tracks…',
      formatCompletion: (count) => '$count ${count == 1 ? 'track' : 'tracks'} reindexed',
      work: () async {
        final tracks = await _db.loadTracksForReindex();
        final workItems = <({int? trackId, ScannedAudioFile file})>[
          for (final track in tracks)
            if (await File(track.file.filePath).exists())
              (trackId: track.trackId, file: track.file),
        ];

        if (workItems.isNotEmpty) {
          await _indexFileBatch(workItems, taskId: _reindexTaskId);
        }
        await _db.deleteOrphanedMetadata();

        return workItems.length;
      },
    );
  }

  /// Runs [work] strictly after any previously queued scan or reindex finishes,
  /// updating [_tasks] across its lifecycle.
  Future<T> _enqueue<T>({
    required String taskId,
    required String taskName,
    required String initialMessage,
    required String Function(T result) formatCompletion,
    required Future<T> Function() work,
  }) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      _tasks?.startTask(id: taskId, name: taskName, message: initialMessage, isIndeterminate: true);
      try {
        final result = await work();
        _tasks?.completeTask(taskId, message: formatCompletion(result));
        completer.complete(result);
      } catch (error, stackTrace) {
        _tasks?.failTask(taskId, error.toString());
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> _indexFileBatch(
    List<({int? trackId, ScannedAudioFile file})> items, {
    required String taskId,
  }) async {
    final separator = buildArtistSeparatorRegex(_config.artistDelimiters.value);
    final exclusions = {
      for (final name in _config.artistDelimiterExclusions.value)
        if (name.trim().isNotEmpty) name.trim().toLowerCase(),
    };
    final artCacheDir = await _getArtworkCacheDir();
    final total = items.length;
    var processed = 0;

    _tasks?.updateProgress(
      taskId,
      processed: 0,
      total: total,
      isIndeterminate: false,
      message: 'Indexing tracks (0 / $total)',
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
      _tasks?.updateProgress(
        taskId,
        processed: processed,
        total: total,
        isIndeterminate: false,
        message: 'Indexing tracks ($processed / $total)',
      );
    }
  }

  String _formatScanSummary(LibraryScanSummary summary) {
    final parts = <String>[
      if (summary.added > 0) '${summary.added} added',
      if (summary.modified > 0) '${summary.modified} updated',
      if (summary.moved > 0) '${summary.moved} moved',
      if (summary.restored > 0) '${summary.restored} restored',
      if (summary.missing > 0) '${summary.missing} missing',
    ];
    return parts.isEmpty ? 'Up to date' : parts.join(' · ');
  }

  String? _trimmedOrNull(String? value) {
    final trimmed = value?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }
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
