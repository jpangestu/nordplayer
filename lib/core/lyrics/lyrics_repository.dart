import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lrclib_lyrics_source.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart';

/// Coordinates offline [LyricsSource]s and [LrclibLyricsSource] with an in-memory LRU cache and
/// per-session manual source overrides.
///
/// Always checks offline sources first (`word > line > plain`). When offline lyrics are missing or
/// not word-synced, delegates to [onlineSource] to look up cached or fresh online lyrics.
final class LyricsRepository({
  required final List<LyricsSource> sources,
  required final LrclibLyricsSource onlineSource,
  final int maxCacheEntries = 24,
}) {
  final Map<String, LyricsDocument?> _cache = {};
  final Map<String, String> _sourceOverrides = {};

  /// Loads lyrics for [track], checking the LRU cache, any manual source override, offline
  /// sources, then [onlineSource].
  Future<LyricsDocument?> load(AudioTrack track) async {
    final key = track.uri;
    if (_cache.containsKey(key)) {
      final cached = _cache.remove(key);
      _cache[key] = cached;
      return cached;
    }

    if (_sourceOverrides[key] case final preferred?) {
      for (final doc in await loadAllCandidates(track)) {
        if (doc.source == preferred) {
          _putCache(key, doc);
          return doc;
        }
      }
    }

    final local = await _fetchOffline(track);
    final isFinalLocal =
        local != null && (local.syncType == LyricsSyncType.word || local.isInstrumental);
    final result = isFinalLocal ? local : await onlineSource.resolve(track, local: local);

    _putCache(key, result);
    return result;
  }

  /// Bypasses both the cache and the online-fetch toggle to query [onlineSource] directly for
  /// [track].
  Future<LyricsDocument?> fetchOnline(AudioTrack track) async {
    final local = await _fetchOffline(track);
    final result = await onlineSource.resolve(track, local: local, forceNetwork: true);
    _sourceOverrides.remove(track.uri);
    _putCache(track.uri, result);
    return result;
  }

  /// Records a manual source selection for [uri] and updates the in-memory cache immediately.
  void selectSource(String uri, LyricsDocument doc) {
    if (doc.source case final source?) {
      _sourceOverrides[uri] = source;
    }
    _putCache(uri, doc);
  }

  /// Queries [onlineSource] with a freeform [query] string.
  Future<({List<LrclibSearchResult> results, String? error})> searchOnline(String query) =>
      onlineSource.search(query);

  /// Applies a user-selected [LrclibSearchResult] to [track] and caches it as the active source.
  Future<LyricsDocument?> applySearchResult(AudioTrack track, LrclibSearchResult result) async {
    final doc = await onlineSource.applySearchResult(track, result);
    if (doc != null) selectSource(track.uri, doc);
    return doc;
  }

  /// Inspects the sidecar path where cached online lyrics for [track] would be saved.
  Future<({String targetPath, bool alreadyExists})?> inspectSaveTarget(AudioTrack track) =>
      onlineSource.inspectSaveTarget(track);

  /// Copies cached online lyrics alongside [track] and clears overrides/cache so the local file
  /// takes over on reload.
  Future<bool> saveToTrackFolder(AudioTrack track) async {
    final saved = await onlineSource.saveToTrackFolder(track);
    if (!saved) return false;
    _sourceOverrides.remove(track.uri);
    _cache.remove(track.uri);
    return true;
  }

  /// Clears persistent and in-memory cache state (including any source override) for [track].
  Future<void> reloadTrack(AudioTrack track) async {
    if (int.tryParse(track.id) case final dbId?) {
      await onlineSource.clearTrackCache(dbId);
    }
    _sourceOverrides.remove(track.uri);
    _cache.remove(track.uri);
  }

  /// Clears all persistent online lyrics cache entries, source overrides, and the LRU cache.
  Future<void> clearAllCache() async {
    await onlineSource.clearAllCache();
    _sourceOverrides.clear();
    _cache.clear();
  }

  /// Clears only the in-memory LRU cache, keeping source overrides and persistent cache intact.
  void clearMemoryCache() => _cache.clear();

  /// Returns all available non-empty lyrics documents for [track] across offline sources and
  /// cached online lyrics (without touching the network).
  Future<List<LyricsDocument>> loadAllCandidates(AudioTrack track) async {
    final results = <LyricsDocument>[];
    for (final source in sources) {
      try {
        if (source is LocalFileLyricsSource) {
          for (final doc in await source.fetchAll(track)) {
            if (doc.isNotEmpty) results.add(doc);
          }
        } else {
          final doc = await source.fetch(track);
          if (doc != null && doc.isNotEmpty) results.add(doc);
        }
      } on Object {
        continue;
      }
    }

    try {
      final cached = await onlineSource.loadCached(track);
      if (cached != null && cached.isNotEmpty) results.add(cached);
    } on Object {
      // Ignore cache read failures when listing available sources.
    }
    return results;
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

  void _putCache(String key, LyricsDocument? value) {
    if (maxCacheEntries <= 0) return;
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }
}
