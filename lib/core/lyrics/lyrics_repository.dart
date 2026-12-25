import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lrclib_lyrics_source.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';

/// Coordinates offline [LyricsSource]s and an optional [LrclibLyricsSource] with an in-memory LRU
/// cache.
///
/// Always checks offline sources first (`word > line > plain`). When offline lyrics are missing or
/// not word-synced, delegates to [onlineSource] to look up cached or fresh online lyrics.
final class LyricsRepository({
  required final List<LyricsSource> sources,
  final LrclibLyricsSource? onlineSource,
  final int maxCacheEntries = 24,
}) {
  final Map<String, LyricsDocument?> _cache = {};

  /// Loads lyrics for [track], checking the LRU cache, offline sources, then [onlineSource].
  Future<LyricsDocument?> load(AudioTrack track) async {
    final key = track.uri;
    if (_cache.containsKey(key)) {
      final cached = _cache.remove(key);
      _cache[key] = cached;
      return cached;
    }

    final local = await _fetchOffline(track);
    final isFinalLocal =
        local != null && (local.syncType == LyricsSyncType.word || local.isInstrumental);
    final result = isFinalLocal || onlineSource == null
        ? local
        : await onlineSource!.resolve(track, local: local);

    _putCache(key, result);
    return result;
  }

  /// Bypasses both the cache and the online-fetch toggle to query [onlineSource] directly for
  /// [track].
  Future<LyricsDocument?> fetchOnline(AudioTrack track) async {
    final local = await _fetchOffline(track);
    final result = onlineSource == null
        ? local
        : await onlineSource!.resolve(track, local: local, forceNetwork: true);
    _putCache(track.uri, result);
    return result;
  }

  Future<LyricsDocument?> _fetchOffline(AudioTrack track) async {
    LyricsDocument? bestFallback;
    for (final source in sources) {
      LyricsDocument? doc;
      try {
        doc = await source.fetch(track);
      } on Object {
        continue;
      }
      if (doc == null || doc.isEmpty) continue;
      if (doc.syncType == LyricsSyncType.word || (doc.isInstrumental && bestFallback == null)) {
        return doc;
      }
      if (bestFallback == null || doc.syncType.index > bestFallback.syncType.index) {
        bestFallback = doc;
      }
    }
    return bestFallback;
  }

  /// Evicts cached lyrics (including cached misses) for [uri].
  void invalidate(String uri) => _cache.remove(uri);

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
