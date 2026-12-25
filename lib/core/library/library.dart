import 'dart:io';

import 'package:flutter/painting.dart' show FileImage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library_directories.dart';
import 'package:nordplayer/core/library/library_indexer.dart';
import 'package:nordplayer/core/library/library_watcher.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';
import 'package:nordplayer/database/database.dart';
import 'package:nordplayer/utils/directory_helper.dart';
import 'package:path/path.dart' as p;

export 'library_directories.dart';
export 'library_indexer.dart';
export 'library_scanner.dart';
export 'library_watcher.dart';
export 'metadata_reader.dart';

// ====== Controllers ==============================================================================

/// Provides the [LibraryDirectoriesController] bound to [AppConfig.library].
final libraryDirectoriesProvider = Provider(
  (ref) => LibraryDirectoriesController(ref.read(appConfigProvider).library),
);

/// Provides the singleton [LibraryIndexer] coordinating scans, tag reads, and DB writes.
final libraryIndexerProvider = Provider(
  (ref) => LibraryIndexer(
    db: ref.watch(appDatabaseProvider),
    config: ref.read(appConfigProvider).library,
    tasks: ref.read(backgroundTasksProvider.notifier),
  ),
);

/// Provides the singleton [LibraryWatcher] that triggers debounced scans on filesystem changes.
final libraryWatcherProvider = Provider((ref) {
  final indexer = ref.watch(libraryIndexerProvider);
  final watcher = LibraryWatcher(
    config: ref.read(appConfigProvider).library,
    onScanRequested: indexer.scanLibrary,
  );
  ref.onDispose(watcher.dispose);
  return watcher;
});

// ====== Streams & Cache ==========================================================================

/// Reactive stream of non-missing library tracks ordered by title.
final tracksProvider = StreamProvider((ref) => ref.watch(appDatabaseProvider).watchTracks());

/// Reactive stream of albums containing at least one non-missing track.
final albumsProvider = StreamProvider((ref) => ref.watch(appDatabaseProvider).watchAlbums());

/// Reactive stream of artists with at least one non-missing track.
final artistsProvider = StreamProvider((ref) => ref.watch(appDatabaseProvider).watchArtists());

/// Cached path to the platform album artwork directory.
final albumArtCacheDirProvider = FutureProvider((_) => getAlbumArtCacheDirectory());

// ====== Helpers ==================================================================================

/// Converts a database [Track] into a playback [AudioTrack], attaching cached cover art if present.
AudioTrack audioTrackFromTrack(Track track, {Directory? artworkCacheDir}) {
  final artworkHash = track.artworkHash;
  final artwork = artworkCacheDir != null && artworkHash != null && artworkHash.isNotEmpty
      ? FileImage(File(p.join(artworkCacheDir.path, artworkHash)))
      : null;

  return AudioTrack(
    id: '${track.id}',
    uri: track.filePath,
    title: track.title,
    artist: track.displayArtists,
    album: track.albumTitle,
    duration: track.durationMs > 0 ? Duration(milliseconds: track.durationMs) : null,
    artwork: artwork,
  );
}
