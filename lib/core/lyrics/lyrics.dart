import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/lyrics/lrclib_lyrics_source.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_repository.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';
import 'package:nordplayer/database/database.dart';

export 'lrclib_lyrics_source.dart';
export 'lyrics_models.dart';
export 'lyrics_repository.dart';
export 'lyrics_sources.dart';
export 'parser/lrc_parser.dart';
export 'parser/lyricsfile_parser.dart';
export 'parser/ttml_parser.dart';

/// Ordered offline lyrics sources checked before querying online lyrics.
final lyricsSourcesProvider = Provider<List<LyricsSource>>(
  (ref) => const [LocalFileLyricsSource(), EmbeddedTagLyricsSource()],
);

/// Shared [LrclibLyricsSource] backed by SQLite metadata, the lyrics cache folder, and a shared
/// `http.Client`.
final lrclibLyricsSourceProvider = Provider((ref) {
  final db = ref.watch(appDatabaseProvider);
  final allowNetwork = ref.watch(ref.read(appConfigProvider).nowPlaying.fetchOnlineLyrics.provider);
  final client = http.Client();
  ref.onDispose(client.close);
  return LrclibLyricsSource(database: db, client: client, allowNetwork: allowNetwork);
});

/// Shared [LyricsRepository] backed by [lyricsSourcesProvider] and [lrclibLyricsSourceProvider].
final lyricsRepositoryProvider = Provider(
  (ref) => LyricsRepository(
    sources: ref.watch(lyricsSourcesProvider),
    onlineSource: ref.watch(lrclibLyricsSourceProvider),
  ),
);

/// Lazily loads lyrics for the active track, reloading only when the track URI changes.
final currentLyricsProvider = FutureProvider<LyricsDocument?>((ref) async {
  final uri = ref.watch(currentTrackProvider.select((track) => track?.uri));
  if (uri == null) return null;

  final track = ref.read(currentTrackProvider);
  if (track == null) return null;

  return ref.watch(lyricsRepositoryProvider).load(track);
});

/// Manual sync offset (in milliseconds) for the active track.
final currentLyricsOffsetProvider = Provider((ref) {
  final trackId = ref.watch(currentTrackProvider.select((track) => track?.id));
  if (trackId == null) return 0;
  return ref.watch(lyricsOffsetsProvider.select((offsets) => offsets[trackId] ?? 0));
});

/// Per-track manual lyrics sync offset (in milliseconds), keyed by [AudioTrack.id].
///
/// Positive values delay lyrics (appear later); negative values advance lyrics (appear earlier).
final lyricsOffsetsProvider = NotifierProvider<LyricsOffsetsNotifier, Map<String, int>>(
  LyricsOffsetsNotifier.new,
);

// ====== Notifiers ================================================================================

class LyricsOffsetsNotifier extends Notifier<Map<String, int>> {
  static const int maxOffsetMs = 30000;

  @override
  Map<String, int> build() {
    final db = ref.watch(appDatabaseProvider);
    unawaited(_hydrate(db));
    return const {};
  }

  Future<void> _hydrate(AppDatabase db) async {
    try {
      final loaded = await db.loadAllLyricsOffsets();
      if (!ref.mounted || loaded.isEmpty) return;
      state = {for (final entry in loaded.entries) '${entry.key}': entry.value, ...state};
    } on Object {
      // Leave in-memory offsets intact if hydration fails.
    }
  }

  void adjust(String trackId, int deltaMs) {
    final next = ((state[trackId] ?? 0) + deltaMs).clamp(-maxOffsetMs, maxOffsetMs);
    if (next == 0) {
      reset(trackId);
      return;
    }
    state = {...state, trackId: next};
    if (int.tryParse(trackId) case final dbId?) {
      unawaited(ref.read(appDatabaseProvider).setLyricsOffset(dbId, next));
    }
  }

  void reset(String trackId) {
    if (!state.containsKey(trackId)) return;
    state = {...state}..remove(trackId);
    if (int.tryParse(trackId) case final dbId?) {
      unawaited(ref.read(appDatabaseProvider).setLyricsOffset(dbId, 0));
    }
  }
}
