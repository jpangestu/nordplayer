import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_repository.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';
import 'package:path/path.dart' as p;

export 'lyrics_models.dart';
export 'lyrics_repository.dart';
export 'lyrics_sources.dart';
export 'parser/lrc_parser.dart';
export 'parser/lyricsfile_parser.dart';
export 'parser/ttml_parser.dart';

/// Ordered lyrics sources checked when resolving lyrics for a track.
final lyricsSourcesProvider = Provider<List<LyricsSource>>(
  (ref) => const [LocalFileLyricsSource(), EmbeddedTagLyricsSource()],
);

/// Shared [LyricsRepository] backed by [lyricsSourcesProvider].
final lyricsRepositoryProvider = Provider(
  (ref) => LyricsRepository(sources: ref.watch(lyricsSourcesProvider)),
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
  final uri = ref.watch(currentTrackProvider.select((track) => track?.uri));
  if (uri == null) return 0;
  return ref.watch(lyricsOffsetsProvider.select((offsets) => offsets[p.normalize(uri)] ?? 0));
});

/// Per-track manual lyrics sync offset (in milliseconds), keyed by normalized track URI.
///
/// Positive values delay lyrics (appear later); negative values advance lyrics (appear earlier).
final lyricsOffsetsProvider = NotifierProvider<LyricsOffsetsNotifier, Map<String, int>>(
  LyricsOffsetsNotifier.new,
);

// ====== Notifiers ================================================================================

class LyricsOffsetsNotifier extends Notifier<Map<String, int>> {
  static const int maxOffsetMs = 30000;

  @override
  Map<String, int> build() => const {};

  void adjust(String uri, int deltaMs) {
    final key = p.normalize(uri);
    final next = ((state[key] ?? 0) + deltaMs).clamp(-maxOffsetMs, maxOffsetMs);
    if (next == 0) {
      reset(uri);
      return;
    }
    state = {...state, key: next};
  }

  void reset(String uri) {
    final key = p.normalize(uri);
    if (!state.containsKey(key)) return;
    state = {...state}..remove(key);
  }
}
