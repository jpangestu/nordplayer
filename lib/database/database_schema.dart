import 'package:sqlite_async/sqlite_async.dart';

/// Versioned schema migrations for the Nordplayer SQLite database.
final SqliteMigrations appMigrations = SqliteMigrations()
  ..add(
    SqliteMigration(1, (tx) async {
      await tx.execute('''
        CREATE TABLE artists (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE COLLATE NOCASE
        );
      ''');

      await tx.execute('''
        CREATE TABLE albums (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          album_artist TEXT NOT NULL,
          album_artist_id INTEGER REFERENCES artists(id) ON DELETE SET NULL,
          year INTEGER,
          artwork_hash TEXT,
          UNIQUE(title, album_artist)
        );
      ''');
      await tx.execute('CREATE INDEX idx_albums_artist_id ON albums(album_artist_id);');

      await tx.execute('''
        CREATE TABLE tracks (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          path_key TEXT NOT NULL UNIQUE,
          file_path TEXT NOT NULL,
          file_size INTEGER NOT NULL,
          last_modified_ms INTEGER NOT NULL,
          content_hash TEXT NOT NULL,
          is_missing INTEGER NOT NULL DEFAULT 0,
          title TEXT NOT NULL,
          track_number INTEGER,
          track_total INTEGER,
          disc_number INTEGER,
          disc_total INTEGER,
          duration_ms INTEGER NOT NULL DEFAULT 0,
          genre TEXT,
          year INTEGER,
          artist_id INTEGER NOT NULL REFERENCES artists(id),
          album_id INTEGER NOT NULL REFERENCES albums(id),
          artwork_hash TEXT,
          date_added INTEGER NOT NULL
        );
      ''');
      await tx.execute('CREATE INDEX idx_tracks_content_hash ON tracks(content_hash);');
      await tx.execute('CREATE INDEX idx_tracks_album_id ON tracks(album_id);');
      await tx.execute('CREATE INDEX idx_tracks_artist_id ON tracks(artist_id);');
      await tx.execute('CREATE INDEX idx_tracks_is_missing ON tracks(is_missing);');

      await tx.execute('''
        CREATE TABLE track_artists (
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          artist_id INTEGER NOT NULL REFERENCES artists(id) ON DELETE CASCADE,
          position INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY (track_id, artist_id)
        );
      ''');
      await tx.execute('CREATE INDEX idx_track_artists_artist_id ON track_artists(artist_id);');

      await tx.execute('''
        CREATE VIRTUAL TABLE tracks_fts USING fts5(
          track_id UNINDEXED,
          title,
          artists,
          album
        );
      ''');

      await tx.execute('''
        CREATE TABLE lyrics_cache (
          track_id INTEGER PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
          status TEXT NOT NULL,
          sync_type TEXT NOT NULL,
          cache_file TEXT,
          source TEXT,
          fetched_at_ms INTEGER NOT NULL
        );
      ''');
      await tx.execute('CREATE INDEX idx_lyrics_cache_file ON lyrics_cache(cache_file);');

      await tx.execute('''
        CREATE TABLE lyrics_offsets (
          track_id INTEGER PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
          offset_ms INTEGER NOT NULL
        );
      ''');
    }),
  );
