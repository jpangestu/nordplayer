import 'dart:io';

import 'package:flutter/painting.dart' show FileImage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/library/library_indexer.dart';
import 'package:nordplayer/core/utils/directory_helper.dart';
import 'package:nordplayer/database/database.dart';
import 'package:path/path.dart' as p;

/// Reactive stream of non-missing library tracks ordered by title.
final StreamProvider<List<Track>> tracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(appDatabaseProvider).watchTracks();
});

/// Reactive stream of albums containing at least one non-missing track.
final StreamProvider<List<Album>> albumsProvider = StreamProvider<List<Album>>((ref) {
  return ref.watch(appDatabaseProvider).watchAlbums();
});

/// Reactive stream of artists with at least one non-missing track.
final StreamProvider<List<Artist>> artistsProvider = StreamProvider<List<Artist>>((ref) {
  return ref.watch(appDatabaseProvider).watchArtists();
});

/// Cached path to the platform album artwork directory.
final FutureProvider<Directory> albumArtCacheDirProvider = FutureProvider<Directory>((ref) {
  return getAlbumArtCacheDirectory();
});

/// Reactive progress snapshot from [LibraryIndexer].
final Provider<LibraryIndexProgress> libraryIndexProgressProvider = Provider<LibraryIndexProgress>((
  ref,
) {
  final indexer = ref.watch(libraryIndexerProvider);
  final listenable = indexer.progress;
  void listener() => ref.invalidateSelf();
  listenable.addListener(listener);
  ref.onDispose(() => listenable.removeListener(listener));
  return listenable.value;
});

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
