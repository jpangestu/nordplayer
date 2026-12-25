import 'package:flutter/foundation.dart' show immutable;
import 'package:nordplayer/core/library/library.dart';
import 'package:sqlite3/common.dart' as sqlite;

/// ASCII Unit Separator used by SQL `GROUP_CONCAT(..., char(31))` for ordered artist lists.
const String _artistNameSeparator = '\x1f';

/// Immutable track record hydrated from the database for UI and playback.
@immutable
final class const Track({
  // Identity
  required final int id,
  required final String pathKey,
  required final String filePath,
  required final int artistId,
  required final int albumId,

  // Metadata
  required final String title,
  required final List<String> artistNames,
  required final String albumTitle,
  required final String albumArtist,
  final int? trackNumber,
  final int? trackTotal,
  final int? discNumber,
  final int? discTotal,
  required final int durationMs,
  final String? genre,
  final int? year,
  final String? artworkHash,

  // File & sync state
  required final int fileSize,
  required final int lastModifiedMs,
  required final bool isMissing,
  required final int dateAdded,
}) {
  factory fromRow(sqlite.Row row) {
    final rawArtists = row['artist_names'] as String;
    final artistNames = rawArtists.isEmpty
        ? const <String>[]
        : rawArtists.split(_artistNameSeparator);

    return Track(
      id: row['id'] as int,
      pathKey: row['path_key'] as String,
      filePath: row['file_path'] as String,
      artistId: row['artist_id'] as int,
      albumId: row['album_id'] as int,
      title: row['title'] as String,
      artistNames: artistNames,
      albumTitle: row['album_title'] as String,
      albumArtist: row['album_artist'] as String,
      trackNumber: row['track_number'] as int?,
      trackTotal: row['track_total'] as int?,
      discNumber: row['disc_number'] as int?,
      discTotal: row['disc_total'] as int?,
      durationMs: row['duration_ms'] as int,
      genre: row['genre'] as String?,
      year: row['year'] as int?,
      artworkHash: row['artwork_hash'] as String?,
      fileSize: row['file_size'] as int,
      lastModifiedMs: row['last_modified_ms'] as int,
      isMissing: (row['is_missing'] as int) != 0,
      dateAdded: row['date_added'] as int,
    );
  }

  String get displayArtists => artistNames.join(', ');
}

/// Immutable album summary aggregated from non-missing tracks in the database.
@immutable
final class const Album({
  required final int id,
  required final String title,
  required final String albumArtist,
  final int? albumArtistId,
  final int? year,
  final String? artworkHash,
  required final int trackCount,
  required final int totalDurationMs,
}) {
  factory fromRow(sqlite.Row row) {
    return Album(
      id: row['id'] as int,
      title: row['title'] as String,
      albumArtist: row['album_artist'] as String,
      albumArtistId: row['album_artist_id'] as int?,
      year: row['year'] as int?,
      artworkHash: row['artwork_hash'] as String?,
      trackCount: row['track_count'] as int,
      totalDurationMs: row['total_duration_ms'] as int,
    );
  }
}

/// Immutable artist summary aggregated from non-missing tracks in the database.
@immutable
final class const Artist({
  required final int id,
  required final String name,
  required final int trackCount,
  required final int albumCount,
}) {
  factory fromRow(sqlite.Row row) {
    return Artist(
      id: row['id'] as int,
      name: row['name'] as String,
      trackCount: row['track_count'] as int,
      albumCount: row['album_count'] as int,
    );
  }
}

/// Payload describing a track to insert or update during library indexing.
@immutable
final class const TrackUpsert({
  /// Existing database track ID when updating a modified track in place, or `null` for new files.
  final int? trackId,
  required final ScannedAudioFile file,
  required final String title,
  required final List<String> artistNames,
  required final String albumTitle,
  required final String albumArtist,
  final bool isCompilation = false,
  final int? trackNumber,
  final int? trackTotal,
  final int? discNumber,
  final int? discTotal,
  final int durationMs = 0,
  final String? genre,
  final int? year,
  final String? artworkHash,
});

/// Resolution status stored in `lyrics_cache.status`.
enum LyricsCacheStatus {
  found('found'),
  instrumental('instrumental'),
  noUpgrade('no_upgrade'),
  notFound('not_found');

  const LyricsCacheStatus(this.dbValue);

  final String dbValue;

  static LyricsCacheStatus fromDb(String raw) => switch (raw) {
    'found' => LyricsCacheStatus.found,
    'instrumental' => LyricsCacheStatus.instrumental,
    'no_upgrade' => LyricsCacheStatus.noUpgrade,
    _ => LyricsCacheStatus.notFound,
  };
}

/// Cached online lyrics lookup metadata persisted in `lyrics_cache`.
@immutable
final class const CachedLyricsEntry({
  required final int trackId,
  required final LyricsCacheStatus status,
  required final String syncType,
  final String? cacheFile,
  final String? source,
  required final int fetchedAtMs,
}) {
  factory fromRow(sqlite.Row row) {
    return CachedLyricsEntry(
      trackId: row['track_id'] as int,
      status: LyricsCacheStatus.fromDb(row['status'] as String),
      syncType: row['sync_type'] as String,
      cacheFile: row['cache_file'] as String?,
      source: row['source'] as String?,
      fetchedAtMs: row['fetched_at_ms'] as int,
    );
  }
}
