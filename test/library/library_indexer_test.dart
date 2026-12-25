import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';
import 'package:nordplayer/database/database.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

final class _FakeTagReader implements TagReader {
  final Map<String, ParsedTrackTags?> tagsByPath = {};
  final List<String> readPaths = [];
  int activeReads = 0;
  int maxConcurrentReads = 0;
  Duration delay = Duration.zero;

  @override
  Future<ParsedTrackTags?> readTags(String filePath) async {
    activeReads++;
    if (activeReads > maxConcurrentReads) maxConcurrentReads = activeReads;
    readPaths.add(canonicalPathKey(filePath));
    try {
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      return tagsByPath[canonicalPathKey(filePath)];
    } finally {
      activeReads--;
    }
  }
}

File _writeFile(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

void main() {
  late Directory tempDir;
  late Directory musicDir;
  late Directory artCacheDir;
  late AppConfig appConfig;
  late AppDatabase db;
  late _FakeTagReader tagReader;
  late LibraryIndexer indexer;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('nordplayer_indexer_test_');
    musicDir = Directory(p.join(tempDir.path, 'music'))..createSync();
    artCacheDir = Directory(p.join(tempDir.path, 'art_cache'));
    appConfig = TypedConfig.inMemory(
      create: AppConfig.new,
      saveDefaultValues: false,
      schemaVersion: AppConfig.schemaVersion,
    );
    appConfig.library.directories.value = [musicDir.path];
    db = await AppDatabase.open(path: p.join(tempDir.path, 'app.db'));
    tagReader = _FakeTagReader();
    indexer = LibraryIndexer(
      db: db,
      config: appConfig.library,
      tagReader: tagReader,
      getArtworkCacheDir: () async => artCacheDir,
    );
  });

  tearDown(() async {
    await db.close();
    appConfig.dispose();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('indexes new tracks, deduplicates shared artwork, and skips unchanged rescans', () async {
    final sharedArt = Uint8List.fromList([10, 20, 30, 40]);
    final track1 = _writeFile(p.join(musicDir.path, 'track1.flac'), [1, 2, 3, 4]);
    final track2 = _writeFile(p.join(musicDir.path, 'fallback_name.mp3'), [5, 6, 7, 8]);

    tagReader.tagsByPath[canonicalPathKey(track1.path)] = ParsedTrackTags(
      title: 'Instant Crush',
      artist: 'Daft Punk feat. Julian Casablancas',
      album: 'Random Access Memories',
      albumArtist: 'Daft Punk',
      durationMs: 337000,
      artworkBytes: sharedArt,
      artworkMimeType: 'image/png',
    );
    tagReader.tagsByPath[canonicalPathKey(track2.path)] = ParsedTrackTags(
      title: '   ',
      artist: 'Kavinsky',
      album: 'Drive OST',
      albumArtist: 'Various Artists',
      artworkBytes: sharedArt,
      artworkMimeType: 'image/png',
    );

    final firstSummary = await indexer.scanLibrary();
    expect(firstSummary.added, 2);
    expect(tagReader.readPaths, hasLength(2));
    expect(artCacheDir.listSync(), hasLength(1));

    final tracks = await db.watchTracks().first;
    expect(tracks, hasLength(2));
    final crush = tracks.firstWhere((t) => t.title == 'Instant Crush');
    expect(crush.artistNames, ['Daft Punk', 'Julian Casablancas']);
    expect(tracks.any((t) => t.title == 'fallback_name'), isTrue);

    final albums = await db.watchAlbums().first;
    expect(albums.firstWhere((a) => a.title == 'Drive OST').albumArtistId, isNull);
    expect(albums.firstWhere((a) => a.title == 'Random Access Memories').albumArtistId, isNotNull);

    // Unchanged rescan must not re-read any tags.
    tagReader.readPaths.clear();
    final secondSummary = await indexer.scanLibrary();
    expect(secondSummary.added, 0);
    expect(secondSummary.modified, 0);
    expect(tagReader.readPaths, isEmpty);
  });

  test('handles move without tag read, modify in place, and missing', () async {
    final originalBytes = List<int>.generate(128, (i) => i);
    final file = _writeFile(p.join(musicDir.path, 'song.mp3'), originalBytes);
    tagReader.tagsByPath[canonicalPathKey(file.path)] = const ParsedTrackTags(
      title: 'Original Title',
      artist: 'Artist A',
      album: 'Album A',
      albumArtist: 'Artist A',
    );

    await indexer.scanLibrary();
    tagReader.readPaths.clear();

    // Move file with identical bytes -> reconnected without re-reading tags.
    final movedPath = p.join(musicDir.path, 'sub', 'song_moved.mp3');
    Directory(p.dirname(movedPath)).createSync(recursive: true);
    final movedFile = file.renameSync(movedPath);
    final moveSummary = await indexer.scanLibrary();
    expect(moveSummary.moved, 1);
    expect(tagReader.readPaths, isEmpty);

    // Modify file contents -> re-reads tags in place and prunes old artist/album.
    movedFile.writeAsBytesSync([...originalBytes, 99, 100], flush: true);
    tagReader.tagsByPath[canonicalPathKey(movedFile.path)] = const ParsedTrackTags(
      title: 'Updated Title',
      artist: 'Artist B',
      album: 'Album B',
      albumArtist: 'Artist B',
    );
    final modSummary = await indexer.scanLibrary();
    expect(modSummary.modified, 1);
    expect(tagReader.readPaths, [canonicalPathKey(movedFile.path)]);
    expect((await db.watchTracks().first).single.title, 'Updated Title');
    expect((await db.watchArtists().first).map((a) => a.name), ['Artist B']);

    // Delete -> soft-deleted (missing).
    movedFile.deleteSync();
    final delSummary = await indexer.scanLibrary();
    expect(delSummary.missing, 1);
    expect(await db.watchTracks().first, isEmpty);
  });

  test('serializes concurrent scanLibrary calls without overlapping', () async {
    _writeFile(p.join(musicDir.path, 'a.mp3'), [1, 2, 3]);
    tagReader.delay = const Duration(milliseconds: 25);

    final results = await Future.wait([indexer.scanLibrary(), indexer.scanLibrary()]);
    expect(results[0].added + results[1].added, 1);
    expect(tagReader.maxConcurrentReads, 1);
  });

  test('reindexAll re-applies updated artist delimiters and prunes orphans', () async {
    final file = _writeFile(p.join(musicDir.path, 'collab.mp3'), [11, 22, 33]);
    tagReader.tagsByPath[canonicalPathKey(file.path)] = const ParsedTrackTags(
      title: 'Collab',
      artist: 'Alpha / Beta',
      album: 'Split Album',
      albumArtist: 'Alpha / Beta',
    );

    await indexer.scanLibrary();
    expect((await db.watchArtists().first).map((a) => a.name), ['Alpha', 'Beta']);

    // Treat 'Alpha / Beta' as a single excluded band name and reindex.
    appConfig.library.artistDelimiterExclusions.value = const ['Alpha / Beta'];
    final reindexedCount = await indexer.reindexAll();
    expect(reindexedCount, 1);
    expect((await db.watchArtists().first).map((a) => a.name), ['Alpha / Beta']);
  });

  test('reports scan summaries and failures to BackgroundTasksNotifier', () async {
    final container = ProviderContainer();
    final tasks = container.read(backgroundTasksProvider.notifier);
    final trackedIndexer = LibraryIndexer(
      db: db,
      config: appConfig.library,
      tagReader: tagReader,
      getArtworkCacheDir: () async => artCacheDir,
      tasks: tasks,
    );
    addTearDown(container.dispose);

    final addedSummary = await trackedIndexer.scanLibrary();
    expect(addedSummary.added, 0);
    final idleTask = container.read(backgroundTasksProvider).single;
    expect(idleTask.status, BackgroundTaskStatus.completed);
    expect(idleTask.message, 'Up to date');

    _writeFile(p.join(musicDir.path, 'new.mp3'), [7, 8, 9]);
    await trackedIndexer.scanLibrary();
    final addedTask = container.read(backgroundTasksProvider).single;
    expect(addedTask.status, BackgroundTaskStatus.completed);
    expect(addedTask.message, '1 added');

    await db.close();
    await expectLater(trackedIndexer.scanLibrary(), throwsA(anything));
    final failedTask = container.read(backgroundTasksProvider).single;
    expect(failedTask.status, BackgroundTaskStatus.failed);
    expect(failedTask.message, isNotEmpty);

    // Reopen so tearDown's db.close() runs on a valid handle.
    db = await AppDatabase.open(path: p.join(tempDir.path, 'app.db'));
  });
}
