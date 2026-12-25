import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/database/database.dart';
import 'package:path/path.dart' as p;

ScannedAudioFile _fakeFile(
  String path, {
  int lastModifiedMs = 1000,
  int fileSize = 4096,
  String? contentHash,
}) {
  return ScannedAudioFile(
    filePath: path,
    pathKey: canonicalPathKey(path),
    lastModifiedMs: lastModifiedMs,
    fileSize: fileSize,
    contentHash: contentHash ?? 'hash_${path.hashCode}_$fileSize',
  );
}

void main() {
  late Directory tempDir;
  late String dbPath;
  late AppDatabase db;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('nordplayer_db_test_');
    dbPath = p.join(tempDir.path, 'library.db');
    db = await AppDatabase.open(path: dbPath);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('enables foreign_keys and runs migrations idempotently on reopen', () async {
    expect(await db.foreignKeysEnabled(), isTrue);

    await db.close();
    db = await AppDatabase.open(path: dbPath);
    expect(await db.foreignKeysEnabled(), isTrue);
    expect(await db.loadScanSnapshots(), isEmpty);
  });

  test(
    'upsertTracksBatch preserves artist order, dedupes case-insensitively, handles compilations',
    () async {
      await db.upsertTracksBatch([
        TrackUpsert(
          file: _fakeFile(p.join(tempDir.path, 'solo.flac'), contentHash: 'h1'),
          title: "Don't Stop",
          artistNames: const ['Daft Punk', 'Pharrell Williams', 'daft punk'],
          albumTitle: 'Random Access Memories',
          albumArtist: 'Daft Punk',
          trackNumber: 1,
          durationMs: 240000,
          year: 2013,
          artworkHash: 'art_ram',
        ),
        TrackUpsert(
          file: _fakeFile(p.join(tempDir.path, 'comp.mp3'), contentHash: 'h2'),
          title: 'Nightcall',
          artistNames: const ['daft punk', 'Kavinsky'],
          albumTitle: 'Drive OST',
          albumArtist: 'Various Artists',
          isCompilation: true,
          durationMs: 258000,
        ),
      ]);

      final tracks = await db.watchTracks().first;
      expect(tracks, hasLength(2));

      final solo = tracks.firstWhere((t) => t.title == "Don't Stop");
      expect(solo.artistNames, ['Daft Punk', 'Pharrell Williams']);
      expect(solo.artworkHash, 'art_ram');

      final comp = tracks.firstWhere((t) => t.title == 'Nightcall');
      expect(comp.artistNames, ['Daft Punk', 'Kavinsky']);

      final albums = await db.watchAlbums().first;
      expect(albums, hasLength(2));
      final ramAlbum = albums.firstWhere((a) => a.title == 'Random Access Memories');
      final driveAlbum = albums.firstWhere((a) => a.title == 'Drive OST');
      expect(ramAlbum.albumArtistId, isNotNull);
      expect(driveAlbum.albumArtistId, isNull);

      // Update in place by trackId without duplicating artists or albums, and replace album art.
      await db.upsertTracksBatch([
        TrackUpsert(
          trackId: solo.id,
          file: _fakeFile(
            p.join(tempDir.path, 'solo.flac'),
            lastModifiedMs: 2000,
            contentHash: 'h1_new',
          ),
          title: 'Get Lucky',
          artistNames: const ['Daft Punk', 'Pharrell Williams'],
          albumTitle: 'Random Access Memories',
          albumArtist: 'Daft Punk',
          durationMs: 248000,
          artworkHash: 'art_ram_v2',
        ),
      ]);

      final updatedTracks = await db.watchTracks().first;
      expect(updatedTracks, hasLength(2));
      expect(updatedTracks.firstWhere((t) => t.id == solo.id).title, 'Get Lucky');
      final updatedAlbums = await db.watchAlbums().first;
      expect(updatedAlbums, hasLength(2));
      expect(
        updatedAlbums.firstWhere((a) => a.title == 'Random Access Memories').artworkHash,
        'art_ram_v2',
      );
      final artists = await db.watchArtists().first;
      expect(artists.map((a) => a.name), ['Daft Punk', 'Kavinsky', 'Pharrell Williams']);
      expect((await db.loadTracksByAlbum(ramAlbum.id)).map((t) => t.title), ['Get Lucky']);
      expect((await db.loadTracksByArtist(artists.first.id)).map((t) => t.title), [
        'Nightcall',
        'Get Lucky',
      ]);
    },
  );

  test('loadScanSnapshots and applyScanStatusChanges handle moved, missing, restored', () async {
    await db.upsertTracksBatch([
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 'a.mp3'), contentHash: 'ha'),
        title: 'Alpha',
        artistNames: const ['Artist A'],
        albumTitle: 'Album A',
        albumArtist: 'Artist A',
      ),
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 'b.mp3'), contentHash: 'hb'),
        title: 'Beta',
        artistNames: const ['Artist B'],
        albumTitle: 'Album B',
        albumArtist: 'Artist B',
      ),
    ]);

    final snapshots = await db.loadScanSnapshots();
    final aSnap = snapshots.firstWhere((s) => s.contentHash == 'ha');
    final bSnap = snapshots.firstWhere((s) => s.contentHash == 'hb');
    final movedFile = _fakeFile(
      p.join(tempDir.path, 'renamed', 'a_moved.mp3'),
      lastModifiedMs: 5000,
      contentHash: 'ha',
    );

    await db.applyScanStatusChanges(
      movedTracks: [TrackFileMatch(trackId: aSnap.id, file: movedFile)],
      missingTrackIds: [bSnap.id],
    );

    final visible = await db.watchTracks().first;
    expect(visible.map((t) => t.id), [aSnap.id]);
    expect(visible.single.filePath, movedFile.filePath);

    final afterChanges = await db.loadScanSnapshots();
    expect(afterChanges.firstWhere((s) => s.id == bSnap.id).isMissing, isTrue);

    await db.applyScanStatusChanges(restoredTrackIds: [bSnap.id]);
    expect(await db.watchTracks().first, hasLength(2));
  });

  test('deleteOrphanedMetadata removes only unreferenced albums and artists', () async {
    await db.upsertTracksBatch([
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 'track.mp3'), contentHash: 'ht'),
        title: 'Original',
        artistNames: const ['Old Artist'],
        albumTitle: 'Old Album',
        albumArtist: 'Old Album Artist',
      ),
    ]);

    final original = (await db.watchTracks().first).single;

    // Re-tag the single track to completely different artist/album.
    await db.upsertTracksBatch([
      TrackUpsert(
        trackId: original.id,
        file: _fakeFile(p.join(tempDir.path, 'track.mp3'), contentHash: 'ht2'),
        title: 'Retagged',
        artistNames: const ['New Artist', 'Featured Guest'],
        albumTitle: 'New Album',
        albumArtist: 'New Album Artist',
      ),
    ]);

    await db.deleteOrphanedMetadata();

    final albums = await db.watchAlbums().first;
    expect(albums.map((a) => a.title), ['New Album']);

    final artists = await db.watchArtists().first;
    expect(artists.map((a) => a.name), ['Featured Guest', 'New Artist']);

    // Album-artist-only row must still be kept by deleteOrphanedMetadata.
    final track = (await db.watchTracks().first).single;
    expect(track.albumTitle, 'New Album');
    expect(albums.single.albumArtistId, isNotNull);
  });

  test('watch streams emit on writes and searchTracks handles FTS5 prefix & punctuation', () async {
    final watchExpectation = expectLater(db.watchTracks(), emitsInOrder([isEmpty, hasLength(2)]));

    await db.upsertTracksBatch([
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 's1.mp3'), contentHash: 's1'),
        title: "Don't Look Back (feat. Guest)",
        artistNames: const ['Oasis'],
        albumTitle: 'Morning Glory',
        albumArtist: 'Oasis',
      ),
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 's2.mp3'), contentHash: 's2'),
        title: 'Time',
        artistNames: const ['Pink Floyd'],
        albumTitle: 'Dark Side',
        albumArtist: 'Pink Floyd',
      ),
    ]);

    await watchExpectation;

    expect(await db.searchTracks('   '), isEmpty);
    expect((await db.searchTracks("don't")).single.title, "Don't Look Back (feat. Guest)");
    expect((await db.searchTracks('feat.')).single.title, "Don't Look Back (feat. Guest)");
    expect((await db.searchTracks('oas')).single.title, "Don't Look Back (feat. Guest)");
    expect((await db.searchTracks('dark')).single.title, 'Time');
    expect(await db.searchTracks('nonexistent'), isEmpty);
  });

  test('persists lyrics_cache and lyrics_offsets across reopen', () async {
    await db.upsertTracksBatch([
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 'track_a.flac'), contentHash: 'la'),
        title: 'Track A',
        artistNames: const ['Artist A'],
        albumTitle: 'Album A',
        albumArtist: 'Artist A',
      ),
      TrackUpsert(
        file: _fakeFile(p.join(tempDir.path, 'track_b.flac'), contentHash: 'lb'),
        title: 'Track B',
        artistNames: const ['Artist B'],
        albumTitle: 'Album B',
        albumArtist: 'Artist B',
      ),
    ]);
    final tracks = await db.watchTracks().first;
    final idA = tracks.firstWhere((t) => t.title == 'Track A').id;
    final idB = tracks.firstWhere((t) => t.title == 'Track B').id;

    await db.upsertLyricsCache(
      CachedLyricsEntry(
        trackId: idA,
        status: LyricsCacheStatus.found,
        syncType: 'word',
        cacheFile: 'abc_123.lyricsfile.yaml',
        source: 'LRCLIB',
        fetchedAtMs: 1000,
      ),
    );
    await db.upsertLyricsCache(
      CachedLyricsEntry(
        trackId: idB,
        status: LyricsCacheStatus.noUpgrade,
        syncType: 'line',
        source: 'LRCLIB',
        fetchedAtMs: 2000,
      ),
    );
    await db.setLyricsOffset(idA, 500);
    await db.setLyricsOffset(idB, -300);
    await db.setLyricsOffset(idB, 0);

    await db.close();
    db = await AppDatabase.open(path: dbPath);

    final cachedA = await db.loadLyricsCache(idA);
    expect(cachedA?.status, LyricsCacheStatus.found);
    expect(cachedA?.syncType, 'word');
    expect(cachedA?.cacheFile, 'abc_123.lyricsfile.yaml');
    expect(cachedA?.source, 'LRCLIB');
    expect(cachedA?.fetchedAtMs, 1000);
    expect(await db.isLyricsCacheFileReferenced('abc_123.lyricsfile.yaml'), isTrue);
    expect(await db.isLyricsCacheFileReferenced('other.lrc'), isFalse);

    final cachedB = await db.loadLyricsCache(idB);
    expect(cachedB?.status, LyricsCacheStatus.noUpgrade);
    expect(cachedB?.syncType, 'line');
    expect(cachedB?.cacheFile, isNull);

    expect(await db.loadAllLyricsOffsets(), {idA: 500});

    await db.deleteLyricsCache(idA);
    expect(await db.loadLyricsCache(idA), isNull);
    expect(await db.isLyricsCacheFileReferenced('abc_123.lyricsfile.yaml'), isFalse);
    expect(await db.loadLyricsCache(idB), isNotNull);

    await db.clearLyricsCache();
    expect(await db.loadLyricsCache(idB), isNull);
    expect(await db.loadAllLyricsOffsets(), {idA: 500});
  });
}
