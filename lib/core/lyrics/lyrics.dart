import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_repository.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';

export 'lrc_parser.dart';
export 'lyrics_models.dart';
export 'lyrics_repository.dart';
export 'lyrics_sources.dart';

/// Ordered lyrics sources checked when resolving lyrics for a track.
final Provider<List<LyricsSource>> lyricsSourcesProvider = Provider<List<LyricsSource>>(
  (ref) => const [LocalFileLyricsSource(), EmbeddedTagLyricsSource()],
);

/// Shared [LyricsRepository] backed by [lyricsSourcesProvider].
final Provider<LyricsRepository> lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) => LyricsRepository(sources: ref.watch(lyricsSourcesProvider)),
);

/// Lazily loads lyrics for the active track, reloading only when the track URI changes.
final FutureProvider<LyricsDocument?> currentLyricsProvider = FutureProvider<LyricsDocument?>((
  ref,
) async {
  final uri = ref.watch(currentTrackProvider.select((track) => track?.uri));
  if (uri == null) return null;

  final track = ref.read(currentTrackProvider);
  if (track == null) return null;

  return ref.watch(lyricsRepositoryProvider).load(track);
});
