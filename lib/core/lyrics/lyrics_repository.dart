import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';
import 'package:path/path.dart' as p;

/// Coordinates an ordered chain of [LyricsSource]s with an in-memory LRU cache.
///
/// Prefers higher sync granularity (`word > line > plain`). Returns immediately on the first
/// word-synced or instrumental document; otherwise holds the highest-ranked fallback while
/// checking remaining sources.
final class LyricsRepository({
  required final List<LyricsSource> sources,
  final int maxCacheEntries = 24,
}) {
  final Map<String, LyricsDocument?> _cache = {};

  /// Loads lyrics for [track], checking the LRU cache before querying [sources].
  Future<LyricsDocument?> load(AudioTrack track) async {
    final key = p.normalize(track.uri);
    if (_cache.containsKey(key)) {
      final cached = _cache.remove(key);
      _cache[key] = cached;
      return cached;
    }

    LyricsDocument? bestFallback;
    for (final source in sources) {
      LyricsDocument? doc;
      try {
        doc = await source.fetch(track);
      } on Object {
        continue;
      }
      if (doc == null || doc.isEmpty) continue;
      if (doc.syncType == LyricsSyncType.word || doc.isInstrumental) {
        _putCache(key, doc);
        return doc;
      }
      if (bestFallback == null || doc.syncType.index > bestFallback.syncType.index) {
        bestFallback = doc;
      }
    }

    _putCache(key, bestFallback);
    return bestFallback;
  }

  /// Evicts cached lyrics (including cached misses) for [uri].
  void invalidate(String uri) => _cache.remove(p.normalize(uri));

  /// Clears all cached lyrics entries.
  void clearCache() => _cache.clear();

  void _putCache(String key, LyricsDocument? value) {
    if (maxCacheEntries <= 0) return;
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }
}
