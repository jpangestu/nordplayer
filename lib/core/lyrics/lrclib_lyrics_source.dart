import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/library/library_scanner.dart' show hashBytesHex64;
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_sources.dart' show resolveLocalFilePath;
import 'package:nordplayer/core/lyrics/parser/lrc_parser.dart';
import 'package:nordplayer/core/lyrics/parser/lyricsfile_parser.dart';
import 'package:nordplayer/database/database.dart';
import 'package:nordplayer/utils/directory_helper.dart';
import 'package:path/path.dart' as p;

/// A single candidate returned by LRCLIB's `/api/search` endpoint.
@immutable
final class const LrclibSearchResult({
  required final int id,
  required final String trackName,
  required final String artistName,
  final String? albumName,
  final double? durationSec,
  required final bool instrumental,
  required final LyricsSyncType syncType,
  required final Map<String, dynamic> rawRecord,
});

bool _alwaysAllowNetwork() => true;

/// Fetches lyrics from the LRCLIB API, storing raw lyrics files in the app cache directory and
/// lightweight lookup metadata (`status`, `sync_type`, `cache_file`, `fetched_at_ms`) in SQLite.
///
/// Tracks linked to database IDs benefit from persistent caching, retry TTLs for `not_found` /
/// `no_upgrade` lookups, and automatic garbage collection of unreferenced cache files. Network
/// errors, timeouts, and non-404 HTTP errors are never cached.
final class const LrclibLyricsSource({
  required final AppDatabase database,
  required final http.Client client,
  final Future<Directory> Function() getCacheDir = getLyricsCacheDirectory,
  final bool Function() allowNetwork = _alwaysAllowNetwork,
  final String userAgent = 'Nordplayer v0.2.0 (https://github.com/jpangestu/nordplayer)',
  final Duration requestTimeout = const Duration(seconds: 8),
  final Duration upgradeTimeout = const Duration(seconds: 4),
  final Duration retryTtl = const Duration(days: 7),
}) {
  static const String _host = 'lrclib.net';
  static const int _searchDurationToleranceSec = 3;

  String get name => 'LRCLIB';

  /// Resolves online lyrics for [track], optionally upgrading a lower-granularity [local] result.
  ///
  /// When [forceNetwork] is `true`, bypasses `lyrics_cache`, `retryTtl`, and [allowNetwork].
  Future<LyricsDocument?> resolve(
    AudioTrack track, {
    LyricsDocument? local,
    bool forceNetwork = false,
  }) async {
    final trackId = int.tryParse(track.id);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final networkAllowed = allowNetwork();
    final existing = trackId != null ? await database.loadLyricsCache(trackId) : null;
    LyricsDocument? cachedFallback;

    if (existing != null && !forceNetwork) {
      final isFresh = nowMs - existing.fetchedAtMs < retryTtl.inMilliseconds;
      final skipNetwork = isFresh || !networkAllowed;
      final cachedSync =
          LyricsSyncType.values.asNameMap()[existing.syncType] ?? LyricsSyncType.none;

      switch (existing.status) {
        case LyricsCacheStatus.found when existing.cacheFile != null:
          if (local == null || cachedSync.index > local.syncType.index) {
            final doc = await _readCachedFile(existing.cacheFile!, source: existing.source ?? name);
            if (doc != null) {
              if (cachedSync == LyricsSyncType.word || skipNetwork) {
                return doc;
              }
              cachedFallback = doc;
            }
          } else if (skipNetwork) {
            return local;
          }
        case LyricsCacheStatus.found:
          break;
        case LyricsCacheStatus.instrumental:
          if (local == null) {
            return LyricsDocument(
              lines: const [],
              syncType: LyricsSyncType.none,
              isInstrumental: true,
              source: existing.source ?? name,
            );
          }
          if (skipNetwork) return local;
        case LyricsCacheStatus.noUpgrade:
          // Re-query if the local lyrics file that produced noUpgrade was later removed.
          if (local != null && skipNetwork) return local;
        case LyricsCacheStatus.notFound:
          if (skipNetwork) return local;
      }
    }

    if (!networkAllowed && !forceNetwork) return cachedFallback ?? local;

    final title = track.title?.trim() ?? '';
    final artist = track.artist?.trim() ?? '';
    if (title.isEmpty || artist.isEmpty) return cachedFallback ?? local;

    final album = track.album?.trim() ?? '';
    final durationSec = (track.duration != null && track.duration!.inSeconds > 0)
        ? track.duration!.inSeconds
        : null;
    final timeout = (local != null && !forceNetwork) ? upgradeTimeout : requestTimeout;
    final oldCacheFile = existing?.cacheFile;

    try {
      final exact = await _getJson(
        Uri.https(_host, '/api/get', {
          'track_name': title,
          'artist_name': artist,
          if (album.isNotEmpty) 'album_name': album,
          if (durationSec != null) 'duration': '$durationSec',
        }),
        timeout: timeout,
      );
      if (exact.body case final Map<String, dynamic> record) {
        return await _persistRecord(
          trackId: trackId,
          oldCacheFile: oldCacheFile,
          record: record,
          local: local,
          nowMs: nowMs,
        );
      }
      if (exact.statusCode != HttpStatus.notFound) return cachedFallback ?? local;

      final search = await _searchBestMatch(
        title: title,
        artist: artist,
        durationSec: durationSec,
        timeout: timeout,
      );
      if (!search.ok) return cachedFallback ?? local;
      if (search.match case final match?) {
        return await _persistRecord(
          trackId: trackId,
          oldCacheFile: oldCacheFile,
          record: match,
          local: local,
          nowMs: nowMs,
        );
      }

      await _saveCacheEntry(
        trackId: trackId,
        oldCacheFile: oldCacheFile,
        status: LyricsCacheStatus.notFound,
        syncType: LyricsSyncType.none,
        nowMs: nowMs,
      );
      return local;
    } on Object {
      // Guard against unexpected cache/DB failures so playback never throws.
      return cachedFallback ?? local;
    }
  }

  /// Removes a single track's `lyrics_cache` row and deletes its cached file if unreferenced.
  Future<void> clearTrackCache(int trackId) async {
    final existing = await database.loadLyricsCache(trackId);
    await database.deleteLyricsCache(trackId);
    await _deleteIfUnreferenced(existing?.cacheFile);
  }

  /// Clears all `lyrics_cache` rows and removes cached lyrics files from disk.
  Future<void> clearAllCache() async {
    await database.clearLyricsCache();
    try {
      final cacheDir = await getCacheDir();
      if (!await cacheDir.exists()) return;
      await for (final entity in cacheDir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } on FileSystemException {
            // Skip files that vanished or are locked.
          }
        }
      }
    } on FileSystemException {
      // Cache directory is optional and safe to leave behind on IO failure.
    }
  }

  /// Loads cached LRCLIB lyrics for [track] without touching the network.
  Future<LyricsDocument?> loadCached(AudioTrack track) async {
    final trackId = int.tryParse(track.id);
    if (trackId == null) return null;
    final existing = await database.loadLyricsCache(trackId);
    if (existing == null) return null;
    if (existing.status == LyricsCacheStatus.found && existing.cacheFile != null) {
      return _readCachedFile(existing.cacheFile!, source: existing.source ?? name);
    }
    if (existing.status == LyricsCacheStatus.instrumental) {
      return LyricsDocument(
        lines: const [],
        syncType: LyricsSyncType.none,
        isInstrumental: true,
        source: existing.source ?? name,
      );
    }
    return null;
  }

  /// Queries LRCLIB `/api/search` with a single freeform [query] string.
  Future<({List<LrclibSearchResult> results, String? error})> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return (results: const <LrclibSearchResult>[], error: null);

    final response = await _getJson(
      Uri.https(_host, '/api/search', {'q': trimmed}),
      timeout: requestTimeout,
    );
    if (response.statusCode != HttpStatus.ok || response.body is! List<dynamic>) {
      return (results: const <LrclibSearchResult>[], error: 'Could not reach LRCLIB');
    }

    final results = <LrclibSearchResult>[];
    for (final item in response.body as List<dynamic>) {
      if (item is! Map<String, dynamic> || _recordRank(item) < 0) continue;
      final albumRaw = (item['albumName'] as String?)?.trim();
      final syncType = (item['hasWordSync'] == true && _hasText(item['lyricsfile']))
          ? LyricsSyncType.word
          : (_hasText(item['syncedLyrics']) ? LyricsSyncType.line : LyricsSyncType.none);
      results.add(
        LrclibSearchResult(
          id: (item['id'] as num?)?.toInt() ?? 0,
          trackName: (item['trackName'] as String?)?.trim() ?? '',
          artistName: (item['artistName'] as String?)?.trim() ?? '',
          albumName: (albumRaw != null && albumRaw.isNotEmpty) ? albumRaw : null,
          durationSec: (item['duration'] as num?)?.toDouble(),
          instrumental: item['instrumental'] == true,
          syncType: syncType,
          rawRecord: item,
        ),
      );
    }
    return (results: results, error: null);
  }

  /// Persists a user-selected [LrclibSearchResult] as the cached LRCLIB lyrics for [track].
  Future<LyricsDocument?> applySearchResult(AudioTrack track, LrclibSearchResult result) async {
    final trackId = int.tryParse(track.id);
    try {
      final existing = trackId != null ? await database.loadLyricsCache(trackId) : null;
      return await _persistRecord(
        trackId: trackId,
        oldCacheFile: existing?.cacheFile,
        record: result.rawRecord,
        local: null,
        nowMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      );
    } on Object {
      return null;
    }
  }

  /// Inspects the sidecar path where cached LRCLIB lyrics for [track] would be saved.
  Future<({String targetPath, bool alreadyExists})?> inspectSaveTarget(AudioTrack track) async {
    final paths = await _resolveSavePaths(track);
    if (paths == null) return null;
    return (targetPath: paths.targetPath, alreadyExists: await File(paths.targetPath).exists());
  }

  /// Copies cached LRCLIB lyrics for [track] alongside the local audio file, returning `true` on
  /// success.
  Future<bool> saveToTrackFolder(AudioTrack track) async {
    final paths = await _resolveSavePaths(track);
    if (paths == null) return false;
    try {
      final bytes = await paths.cacheFile.readAsBytes();
      if (bytes.isEmpty) return false;
      await File(paths.targetPath).writeAsBytes(bytes, flush: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<({bool ok, Map<String, dynamic>? match})> _searchBestMatch({
    required String title,
    required String artist,
    required int? durationSec,
    required Duration timeout,
  }) async {
    // Retry with only the primary artist when collaborations are joined with ", ".
    final primaryArtist = artist.split(', ').first.trim();
    final queries = [
      artist,
      if (primaryArtist.isNotEmpty && primaryArtist != artist) primaryArtist,
    ];

    for (final queryArtist in queries) {
      final response = await _getJson(
        Uri.https(_host, '/api/search', {'track_name': title, 'artist_name': queryArtist}),
        timeout: timeout,
      );
      if (response.statusCode != HttpStatus.ok || response.body is! List<dynamic>) {
        return (ok: false, match: null);
      }
      final match = _pickBestMatch(response.body as List<dynamic>, durationSec);
      if (match != null) return (ok: true, match: match);
    }
    return (ok: true, match: null);
  }

  Future<({int? statusCode, Object? body})> _getJson(Uri uri, {required Duration timeout}) async {
    try {
      final response = await client
          .get(
            uri,
            headers: {
              HttpHeaders.userAgentHeader: userAgent,
              HttpHeaders.acceptHeader: 'application/json',
            },
          )
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        return (statusCode: response.statusCode, body: null);
      }
      final raw = utf8.decode(response.bodyBytes, allowMalformed: true);
      return (statusCode: response.statusCode, body: jsonDecode(raw));
    } on Object {
      return (statusCode: null, body: null);
    }
  }

  Map<String, dynamic>? _pickBestMatch(List<dynamic> candidates, int? targetDurationSec) {
    Map<String, dynamic>? best;
    var bestRank = -1;
    var bestDelta = double.infinity;

    for (final item in candidates) {
      if (item is! Map<String, dynamic>) continue;
      final candidateDuration = (item['duration'] as num?)?.toDouble();
      final delta = (targetDurationSec != null && candidateDuration != null)
          ? (candidateDuration - targetDurationSec).abs()
          : 0.0;
      if (delta > _searchDurationToleranceSec) continue;

      final rank = _recordRank(item);
      if (rank < 0) continue;
      if (rank > bestRank || (rank == bestRank && delta < bestDelta)) {
        best = item;
        bestRank = rank;
        bestDelta = delta;
      }
    }
    return best;
  }

  int _recordRank(Map<String, dynamic> record) {
    if (record['hasWordSync'] == true && _hasText(record['lyricsfile'])) return 4;
    if (_hasText(record['syncedLyrics'])) return 3;
    if (record['instrumental'] == true) return 2;
    if (_hasText(record['plainLyrics']) || _hasText(record['lyricsfile'])) return 1;
    return -1;
  }

  Future<LyricsDocument?> _persistRecord({
    required int? trackId,
    required String? oldCacheFile,
    required Map<String, dynamic> record,
    required LyricsDocument? local,
    required int nowMs,
  }) async {
    if (record['instrumental'] == true) {
      await _saveCacheEntry(
        trackId: trackId,
        oldCacheFile: oldCacheFile,
        status: local != null ? LyricsCacheStatus.noUpgrade : LyricsCacheStatus.instrumental,
        syncType: LyricsSyncType.none,
        source: name,
        nowMs: nowMs,
      );
      return local ??
          LyricsDocument(
            lines: const [],
            syncType: LyricsSyncType.none,
            isInstrumental: true,
            source: name,
          );
    }

    final (ext, content, doc) = _parseRecord(record);
    if (ext == null || content == null || doc == null || doc.isEmpty) {
      return local;
    }

    if (local != null && doc.syncType.index <= local.syncType.index) {
      await _saveCacheEntry(
        trackId: trackId,
        oldCacheFile: oldCacheFile,
        status: LyricsCacheStatus.noUpgrade,
        syncType: doc.syncType,
        source: name,
        nowMs: nowMs,
      );
      return local;
    }

    final fileName = trackId != null ? await _writeCacheFile(content, ext: ext) : null;
    if (fileName != null) {
      await _saveCacheEntry(
        trackId: trackId,
        oldCacheFile: oldCacheFile,
        status: LyricsCacheStatus.found,
        syncType: doc.syncType,
        cacheFile: fileName,
        source: name,
        nowMs: nowMs,
      );
    }
    return doc;
  }

  Future<void> _saveCacheEntry({
    required int? trackId,
    required String? oldCacheFile,
    required LyricsCacheStatus status,
    required LyricsSyncType syncType,
    String? cacheFile,
    String? source,
    required int nowMs,
  }) async {
    if (trackId == null) return;
    await database.upsertLyricsCache(
      CachedLyricsEntry(
        trackId: trackId,
        status: status,
        syncType: syncType.name,
        cacheFile: cacheFile,
        source: source,
        fetchedAtMs: nowMs,
      ),
    );
    if (oldCacheFile != cacheFile) {
      await _deleteIfUnreferenced(oldCacheFile);
    }
  }

  (String?, String?, LyricsDocument?) _parseRecord(Map<String, dynamic> record) {
    final lyricsfile = record['lyricsfile'];
    if (lyricsfile is String && lyricsfile.trim().isNotEmpty) {
      final doc = parseLyricsfile(lyricsfile, source: name);
      if (doc.isNotEmpty) return ('.lyricsfile.yaml', lyricsfile, doc);
    }

    final synced = record['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      final doc = parseLyrics(synced, source: name);
      if (doc.isNotEmpty) return ('.lrc', synced, doc);
    }

    final plain = record['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) {
      final doc = parseLyrics(plain, source: name);
      if (doc.isNotEmpty) return ('.txt', plain, doc);
    }

    return (null, null, null);
  }

  Future<({File cacheFile, String targetPath})?> _resolveSavePaths(AudioTrack track) async {
    final audioPath = resolveLocalFilePath(track.uri);
    final trackId = int.tryParse(track.id);
    if (audioPath == null || trackId == null) return null;

    final existing = await database.loadLyricsCache(trackId);
    if (existing == null ||
        existing.status != LyricsCacheStatus.found ||
        existing.cacheFile == null) {
      return null;
    }

    final cacheDir = await getCacheDir();
    final cacheFile = File(p.join(cacheDir.path, existing.cacheFile!));
    if (!await cacheFile.exists()) return null;

    // Plain `.txt` saves as `.lrc` so LocalFileLyricsSource picks it up automatically.
    final ext = existing.cacheFile!.endsWith('.lyricsfile.yaml') ? '.lyricsfile.yaml' : '.lrc';
    return (cacheFile: cacheFile, targetPath: p.setExtension(audioPath, ext));
  }

  Future<LyricsDocument?> _readCachedFile(String fileName, {required String source}) async {
    try {
      final cacheDir = await getCacheDir();
      final file = File(p.join(cacheDir.path, fileName));
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final raw = utf8.decode(bytes, allowMalformed: true);
      final doc = fileName.endsWith('.lyricsfile.yaml')
          ? parseLyricsfile(raw, source: source)
          : parseLyrics(raw, source: source);
      return doc.isEmpty ? null : doc;
    } on Object {
      return null;
    }
  }

  Future<String?> _writeCacheFile(String content, {required String ext}) async {
    final bytes = utf8.encode(content);
    if (bytes.isEmpty) return null;
    final fileName = '${hashBytesHex64(bytes)}_${bytes.length}$ext';
    try {
      final cacheDir = await getCacheDir();
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final file = File(p.join(cacheDir.path, fileName));
      if (!await file.exists()) {
        await file.writeAsBytes(bytes, flush: true);
      }
      return fileName;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _deleteIfUnreferenced(String? fileName) async {
    if (fileName == null || fileName.isEmpty) return;
    if (await database.isLyricsCacheFileReferenced(fileName)) return;
    try {
      final cacheDir = await getCacheDir();
      final file = File(p.join(cacheDir.path, fileName));
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException {
      // Orphaned cache files are safe to ignore.
    }
  }

  static bool _hasText(Object? value) => value is String && value.trim().isNotEmpty;
}
