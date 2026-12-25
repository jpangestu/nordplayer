import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/database/database_models.dart';
import 'package:nordplayer/database/database_schema.dart';
import 'package:sqlite_async/native.dart';
import 'package:sqlite_async/sqlite_async.dart';

/// Native open factory enabling `PRAGMA foreign_keys = ON` on every pooled connection.
final class _NordplayerSqliteOpenFactory extends NativeSqliteOpenFactory {
  _NordplayerSqliteOpenFactory({required super.path});

  @override
  List<String> pragmaStatements(SqliteOpenOptions options) {
    return [...super.pragmaStatements(options), 'PRAGMA foreign_keys = ON'];
  }
}

final class AppDatabase {
  AppDatabase._(this._db);

  final SqliteDatabase _db;

  /// Opens the database at [path] and applies pending schema migrations.
  static Future<AppDatabase> open({required String path}) async {
    final db = SqliteDatabase.withFactory(_NordplayerSqliteOpenFactory(path: path));
    try {
      await appMigrations.migrate(db);
      return AppDatabase._(db);
    } on Object {
      await db.close();
      rethrow;
    }
  }

  /// Closes the underlying SQLite connection pool.
  Future<void> close() => _db.close();

  @visibleForTesting
  Future<bool> foreignKeysEnabled() async {
    final row = await _db.get('PRAGMA foreign_keys');
    return row.values.first == 1;
  }

  // ====== Scanner & Indexer Writes ===============================================================

  /// Loads lightweight track rows required by [scanLibraryDirectories].
  Future<List<ExistingTrackSnapshot>> loadScanSnapshots() async {
    final rows = await _db.getAll(
      'SELECT id, path_key, last_modified_ms, file_size, content_hash, is_missing FROM tracks',
    );
    return [
      for (final row in rows)
        ExistingTrackSnapshot(
          id: row['id'] as int,
          pathKey: row['path_key'] as String,
          lastModifiedMs: row['last_modified_ms'] as int,
          fileSize: row['file_size'] as int,
          contentHash: row['content_hash'] as String,
          isMissing: (row['is_missing'] as int) != 0,
        ),
    ];
  }

  /// Loads all non-missing tracks for forced metadata re-indexing.
  Future<List<TrackFileMatch>> loadTracksForReindex() async {
    final rows = await _db.getAll(
      'SELECT id, file_path, path_key, last_modified_ms, file_size, content_hash '
      'FROM tracks WHERE is_missing = 0',
    );
    return [
      for (final row in rows)
        TrackFileMatch(
          trackId: row['id'] as int,
          file: ScannedAudioFile(
            filePath: row['file_path'] as String,
            pathKey: row['path_key'] as String,
            lastModifiedMs: row['last_modified_ms'] as int,
            fileSize: row['file_size'] as int,
            contentHash: row['content_hash'] as String,
          ),
        ),
    ];
  }

  /// Applies moved, missing, and restored track status changes from a scan in one transaction.
  Future<void> applyScanStatusChanges({
    List<TrackFileMatch> movedTracks = const [],
    List<int> missingTrackIds = const [],
    List<int> restoredTrackIds = const [],
  }) async {
    if (movedTracks.isEmpty && missingTrackIds.isEmpty && restoredTrackIds.isEmpty) {
      return;
    }

    await _db.writeTransaction((tx) async {
      if (movedTracks.isNotEmpty) {
        await tx.executeBatch(_updateMovedTrackSql, [
          for (final match in movedTracks)
            [
              match.file.pathKey,
              match.file.filePath,
              match.file.lastModifiedMs,
              match.file.fileSize,
              match.file.contentHash,
              match.trackId,
            ],
        ]);
      }

      if (missingTrackIds.isNotEmpty) {
        await tx.executeBatch('UPDATE tracks SET is_missing = 1 WHERE id = ?', [
          for (final id in missingTrackIds) [id],
        ]);
      }

      if (restoredTrackIds.isNotEmpty) {
        await tx.executeBatch('UPDATE tracks SET is_missing = 0 WHERE id = ?', [
          for (final id in restoredTrackIds) [id],
        ]);
      }
    });
  }

  /// Inserts or updates a batch of indexed tracks, syncing artists, albums, relations, and FTS5.
  Future<void> upsertTracksBatch(List<TrackUpsert> batch) async {
    if (batch.isEmpty) return;

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _db.writeTransaction((tx) async {
      final artistCache = <String, int>{};
      final albumCache = <(String, String), int>{};

      for (final item in batch) {
        final artistNames = _normalizeArtistNames(item.artistNames);
        final artistIds = <int>[
          for (final name in artistNames) await _resolveArtistId(tx, name, artistCache),
        ];

        // Resolve or update album metadata.
        final albumTitle = item.albumTitle.trim().isEmpty
            ? 'Unknown Album'
            : item.albumTitle.trim();
        final albumArtist = item.albumArtist.trim().isEmpty
            ? artistNames.first
            : item.albumArtist.trim();
        final albumId = await _resolveAlbumId(
          tx,
          title: albumTitle,
          albumArtist: albumArtist,
          isCompilation: item.isCompilation,
          year: item.year,
          artworkHash: item.artworkHash,
          artistCache: artistCache,
          albumCache: albumCache,
        );

        // Upsert the track row.
        final trackId = await _upsertTrackRow(
          tx,
          item,
          primaryArtistId: artistIds.first,
          albumId: albumId,
          nowMs: nowMs,
        );

        // Replace ordered track_artists relations.
        await tx.execute('DELETE FROM track_artists WHERE track_id = ?', [trackId]);
        await tx.executeBatch(
          'INSERT INTO track_artists(track_id, artist_id, position) VALUES (?, ?, ?)',
          [
            for (var i = 0; i < artistIds.length; i++) [trackId, artistIds[i], i],
          ],
        );

        // Sync full-text search row.
        await tx.execute('DELETE FROM tracks_fts WHERE track_id = ?', [trackId]);
        await tx.execute(
          'INSERT INTO tracks_fts(track_id, title, artists, album) VALUES (?, ?, ?, ?)',
          [trackId, item.title, artistNames.join(' '), albumTitle],
        );
      }
    });
  }

  /// Removes albums and artists no longer referenced by any track.
  Future<void> deleteOrphanedMetadata() async {
    await _db.writeTransaction((tx) async {
      await tx.execute('''
        DELETE FROM albums
        WHERE id NOT IN (SELECT DISTINCT album_id FROM tracks);
      ''');

      await tx.execute('''
        DELETE FROM artists
        WHERE id NOT IN (SELECT DISTINCT artist_id FROM tracks)
          AND id NOT IN (SELECT DISTINCT album_artist_id FROM albums WHERE album_artist_id IS NOT NULL)
          AND id NOT IN (SELECT DISTINCT artist_id FROM track_artists);
      ''');
    });
  }

  // ====== Reactive Queries & Search ==============================================================

  /// Streams library tracks ordered by title, updating automatically when library tables change.
  Stream<List<Track>> watchTracks({bool includeMissing = false}) {
    final whereClause = includeMissing ? '' : 'WHERE t.is_missing = 0';
    return _db
        .watch(
          '$_selectTracksSql $whereClause ORDER BY t.title COLLATE NOCASE, t.id',
          triggerOnTables: const ['tracks', 'albums', 'artists', 'track_artists'],
        )
        .map((rows) => [for (final row in rows) Track.fromRow(row)]);
  }

  /// Streams albums containing at least one non-missing track, ordered by title.
  Stream<List<Album>> watchAlbums() {
    return _db
        .watch(_selectAlbumsSql, triggerOnTables: const ['albums', 'tracks'])
        .map((rows) => [for (final row in rows) Album.fromRow(row)]);
  }

  /// Streams artists with at least one non-missing track, ordered by name.
  Stream<List<Artist>> watchArtists() {
    return _db
        .watch(_selectArtistsSql, triggerOnTables: const ['artists', 'tracks', 'track_artists'])
        .map((rows) => [for (final row in rows) Artist.fromRow(row)]);
  }

  /// Loads non-missing tracks for [albumId] ordered by disc, track number, and title.
  Future<List<Track>> loadTracksByAlbum(int albumId) async {
    final rows = await _db.getAll(
      '$_selectTracksSql WHERE t.is_missing = 0 AND t.album_id = ? '
      'ORDER BY t.disc_number, t.track_number, t.title COLLATE NOCASE, t.id',
      [albumId],
    );
    return [for (final row in rows) Track.fromRow(row)];
  }

  /// Loads non-missing tracks credited to [artistId] ordered by album, disc, track number, and title.
  Future<List<Track>> loadTracksByArtist(int artistId) async {
    final rows = await _db.getAll(
      '$_selectTracksSql '
      'JOIN track_artists ta ON ta.track_id = t.id '
      'WHERE t.is_missing = 0 AND ta.artist_id = ? '
      'ORDER BY al.title COLLATE NOCASE, t.disc_number, t.track_number, t.title COLLATE NOCASE, t.id',
      [artistId],
    );
    return [for (final row in rows) Track.fromRow(row)];
  }

  /// Performs an FTS5 prefix search across non-missing track titles, artists, and albums.
  Future<List<Track>> searchTracks(String query, {int limit = 50}) async {
    final matchQuery = _buildFtsPrefixQuery(query);
    if (matchQuery == null) return const [];

    final rows = await _db.getAll(
      '''
      $_selectTracksSql
      JOIN tracks_fts ON tracks_fts.track_id = t.id
      WHERE t.is_missing = 0 AND tracks_fts MATCH ?
      ORDER BY bm25(tracks_fts), t.title COLLATE NOCASE
      LIMIT ?
      ''',
      [matchQuery, limit],
    );
    return [for (final row in rows) Track.fromRow(row)];
  }

  // ====== Lyrics =================================================================================

  /// Loads the cached lyrics entry for [trackId], or `null` if none exists.
  Future<CachedLyricsEntry?> loadLyricsCache(int trackId) async {
    final row = await _db.getOptional(
      'SELECT track_id, status, sync_type, cache_file, source, fetched_at_ms '
      'FROM lyrics_cache WHERE track_id = ?',
      [trackId],
    );
    return row == null ? null : CachedLyricsEntry.fromRow(row);
  }

  /// Inserts or replaces a cached lyrics entry keyed by [CachedLyricsEntry.trackId].
  Future<void> upsertLyricsCache(CachedLyricsEntry entry) async {
    await _db.execute(
      '''
      INSERT INTO lyrics_cache(track_id, status, sync_type, cache_file, source, fetched_at_ms)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET
        status = excluded.status,
        sync_type = excluded.sync_type,
        cache_file = excluded.cache_file,
        source = excluded.source,
        fetched_at_ms = excluded.fetched_at_ms
      ''',
      [
        entry.trackId,
        entry.status.dbValue,
        entry.syncType,
        entry.cacheFile,
        entry.source,
        entry.fetchedAtMs,
      ],
    );
  }

  /// Removes any cached lyrics entry for [trackId].
  Future<void> deleteLyricsCache(int trackId) async {
    await _db.execute('DELETE FROM lyrics_cache WHERE track_id = ?', [trackId]);
  }

  /// Clears all rows from `lyrics_cache`.
  Future<void> clearLyricsCache() async {
    await _db.execute('DELETE FROM lyrics_cache');
  }

  /// Returns `true` if any `lyrics_cache` row still references [cacheFile].
  Future<bool> isLyricsCacheFileReferenced(String cacheFile) async {
    final row = await _db.getOptional('SELECT 1 FROM lyrics_cache WHERE cache_file = ? LIMIT 1', [
      cacheFile,
    ]);
    return row != null;
  }

  /// Loads all persisted manual lyrics sync offsets keyed by `track_id`.
  Future<Map<int, int>> loadAllLyricsOffsets() async {
    final rows = await _db.getAll('SELECT track_id, offset_ms FROM lyrics_offsets');
    return {for (final row in rows) row['track_id'] as int: row['offset_ms'] as int};
  }

  /// Persists the manual sync offset for [trackId], deleting the row when [offsetMs] is zero.
  Future<void> setLyricsOffset(int trackId, int offsetMs) async {
    if (offsetMs == 0) {
      await _db.execute('DELETE FROM lyrics_offsets WHERE track_id = ?', [trackId]);
      return;
    }
    await _db.execute(
      '''
      INSERT INTO lyrics_offsets(track_id, offset_ms)
      VALUES (?, ?)
      ON CONFLICT(track_id) DO UPDATE SET offset_ms = excluded.offset_ms
      ''',
      [trackId, offsetMs],
    );
  }

  // ====== Upsert Helpers =========================================================================

  Future<int> _resolveArtistId(
    SqliteWriteContext tx,
    String rawName,
    Map<String, int> cache,
  ) async {
    final name = rawName.trim();
    final key = name.toLowerCase();
    final cached = cache[key];
    if (cached != null) return cached;

    final row = await tx.get(
      '''
      INSERT INTO artists(name) VALUES (?)
      ON CONFLICT(name) DO UPDATE SET name = artists.name
      RETURNING id
      ''',
      [name],
    );
    final id = row['id'] as int;
    cache[key] = id;
    return id;
  }

  Future<int> _resolveAlbumId(
    SqliteWriteContext tx, {
    required String title,
    required String albumArtist,
    required bool isCompilation,
    required int? year,
    required String? artworkHash,
    required Map<String, int> artistCache,
    required Map<(String, String), int> albumCache,
  }) async {
    final cacheKey = (title, albumArtist);
    final cached = albumCache[cacheKey];
    if (cached != null) {
      if (artworkHash != null || year != null) {
        await tx.execute(
          '''
          UPDATE albums
          SET artwork_hash = COALESCE(?, artwork_hash),
              year = COALESCE(?, year)
          WHERE id = ?
          ''',
          [artworkHash, year, cached],
        );
      }
      return cached;
    }

    final albumArtistId = isCompilation
        ? null
        : await _resolveArtistId(tx, albumArtist, artistCache);
    final row = await tx.get(_upsertAlbumSql, [
      title,
      albumArtist,
      albumArtistId,
      year,
      artworkHash,
    ]);
    final id = row['id'] as int;
    albumCache[cacheKey] = id;
    return id;
  }

  Future<int> _upsertTrackRow(
    SqliteWriteContext tx,
    TrackUpsert item, {
    required int primaryArtistId,
    required int albumId,
    required int nowMs,
  }) async {
    final params = <Object?>[
      item.file.pathKey,
      item.file.filePath,
      item.file.fileSize,
      item.file.lastModifiedMs,
      item.file.contentHash,
      item.title,
      item.trackNumber,
      item.trackTotal,
      item.discNumber,
      item.discTotal,
      item.durationMs,
      item.genre,
      item.year,
      primaryArtistId,
      albumId,
      item.artworkHash,
    ];

    if (item.trackId != null) {
      await tx.execute(_updateTrackSql, [...params, item.trackId]);
      return item.trackId!;
    }

    final row = await tx.get(_insertTrackSql, [...params, nowMs]);
    return row['id'] as int;
  }
}

// ====== Helpers ==================================================================================

List<String> _normalizeArtistNames(List<String> rawNames) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in rawNames) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      result.add(trimmed);
    }
  }
  return result.isEmpty ? const ['Unknown Artist'] : result;
}

/// Converts user input into quoted FTS5 prefix tokens so punctuation never causes syntax errors.
String? _buildFtsPrefixQuery(String raw) {
  final tokens = raw.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
  final quoted = <String>[];
  for (final token in tokens) {
    final escaped = token.replaceAll('"', '""');
    quoted.add('"$escaped"*');
  }
  return quoted.isEmpty ? null : quoted.join(' ');
}

// ====== SQL ======================================================================================

const String _selectTracksSql = '''
  WITH ordered_artists AS (
    SELECT ta.track_id, ar.name
    FROM track_artists ta
    JOIN artists ar ON ar.id = ta.artist_id
    ORDER BY ta.track_id, ta.position
  ),
  track_artist_names AS (
    SELECT track_id, GROUP_CONCAT(name, char(31)) AS artist_names
    FROM ordered_artists
    GROUP BY track_id
  )
  SELECT
    t.id,
    t.file_path,
    t.path_key,
    t.title,
    COALESCE(tan.artist_names, '') AS artist_names,
    t.artist_id,
    t.album_id,
    al.title AS album_title,
    al.album_artist,
    t.track_number,
    t.track_total,
    t.disc_number,
    t.disc_total,
    t.duration_ms,
    t.genre,
    t.year,
    COALESCE(t.artwork_hash, al.artwork_hash) AS artwork_hash,
    t.file_size,
    t.last_modified_ms,
    t.is_missing,
    t.date_added
  FROM tracks t
  JOIN albums al ON al.id = t.album_id
  LEFT JOIN track_artist_names tan ON tan.track_id = t.id
''';

const String _selectAlbumsSql = '''
  SELECT
    a.id,
    a.title,
    a.album_artist,
    a.album_artist_id,
    a.year,
    a.artwork_hash,
    COUNT(t.id) AS track_count,
    COALESCE(SUM(t.duration_ms), 0) AS total_duration_ms
  FROM albums a
  JOIN tracks t ON t.album_id = a.id AND t.is_missing = 0
  GROUP BY a.id
  ORDER BY a.title COLLATE NOCASE, a.id
''';

const String _selectArtistsSql = '''
  SELECT
    a.id,
    a.name,
    COUNT(DISTINCT t.id) AS track_count,
    COUNT(DISTINCT t.album_id) AS album_count
  FROM artists a
  JOIN track_artists ta ON ta.artist_id = a.id
  JOIN tracks t ON t.id = ta.track_id AND t.is_missing = 0
  GROUP BY a.id
  ORDER BY a.name COLLATE NOCASE, a.id
''';

const String _upsertAlbumSql = '''
  INSERT INTO albums(title, album_artist, album_artist_id, year, artwork_hash)
  VALUES (?, ?, ?, ?, ?)
  ON CONFLICT(title, album_artist) DO UPDATE SET
    artwork_hash = COALESCE(excluded.artwork_hash, albums.artwork_hash),
    year = COALESCE(excluded.year, albums.year)
  RETURNING id
''';

const String _updateMovedTrackSql = '''
  UPDATE tracks
  SET path_key = ?, file_path = ?, last_modified_ms = ?, file_size = ?,
      content_hash = ?, is_missing = 0
  WHERE id = ?
''';

const String _updateTrackSql = '''
  UPDATE tracks
  SET path_key = ?, file_path = ?, file_size = ?, last_modified_ms = ?,
      content_hash = ?, is_missing = 0, title = ?, track_number = ?, track_total = ?,
      disc_number = ?, disc_total = ?, duration_ms = ?, genre = ?, year = ?,
      artist_id = ?, album_id = ?, artwork_hash = ?
  WHERE id = ?
''';

const String _insertTrackSql = '''
  INSERT INTO tracks (
    path_key, file_path, file_size, last_modified_ms, content_hash, is_missing,
    title, track_number, track_total, disc_number, disc_total, duration_ms,
    genre, year, artist_id, album_id, artwork_hash, date_added
  )
  VALUES (?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
  ON CONFLICT(path_key) DO UPDATE SET
    file_path = excluded.file_path,
    file_size = excluded.file_size,
    last_modified_ms = excluded.last_modified_ms,
    content_hash = excluded.content_hash,
    is_missing = 0,
    title = excluded.title,
    track_number = excluded.track_number,
    track_total = excluded.track_total,
    disc_number = excluded.disc_number,
    disc_total = excluded.disc_total,
    duration_ms = excluded.duration_ms,
    genre = excluded.genre,
    year = excluded.year,
    artist_id = excluded.artist_id,
    album_id = excluded.album_id,
    artwork_hash = excluded.artwork_hash
  RETURNING id
''';
