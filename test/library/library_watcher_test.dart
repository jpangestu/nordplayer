import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';
import 'package:watcher/watcher.dart';

void main() {
  const debounce = Duration(milliseconds: 30);
  final settle = debounce * 3;
  final ctx = p.Context(style: p.Style.posix);

  late AppConfig appConfig;
  late Map<String, StreamController<WatchEvent>> controllers;
  late Set<String> existingDirs;
  late int scanCount;
  late Future<void> Function() onScan;
  late LibraryWatcher watcher;

  StreamController<WatchEvent> controllerFor(String dir) {
    return controllers.putIfAbsent(dir, () => StreamController<WatchEvent>.broadcast());
  }

  setUp(() {
    appConfig = TypedConfig.inMemory(
      create: AppConfig.new,
      saveDefaultValues: false,
      schemaVersion: AppConfig.schemaVersion,
    );
    controllers = {};
    existingDirs = {'/music', '/music2'};
    scanCount = 0;
    onScan = () async {
      scanCount++;
    };
    watcher = LibraryWatcher(
      config: appConfig.library,
      onScanRequested: () => onScan(),
      debounceDuration: debounce,
      watchDirectory: (dir) => controllerFor(dir).stream,
      directoryExists: (dir) => existingDirs.contains(dir),
      pathContext: ctx,
    );
  });

  tearDown(() async {
    watcher.dispose();
    for (final controller in controllers.values) {
      await controller.close();
    }
    appConfig.dispose();
  });

  test(
    'syncs watchers with directory additions, removals, missing dirs, and watch toggle',
    () async {
      appConfig.library.directories.value = const ['/music', '/missing'];
      watcher.start();
      expect(watcher.watchedDirectoryKeys, {canonicalPathKey('/music', pathContext: ctx)});

      appConfig.library.directories.value = const ['/music', '/music2'];
      await pumpEventQueue();
      expect(watcher.watchedDirectoryKeys, {
        canonicalPathKey('/music', pathContext: ctx),
        canonicalPathKey('/music2', pathContext: ctx),
      });

      appConfig.library.directories.value = const ['/music2'];
      await pumpEventQueue();
      expect(watcher.watchedDirectoryKeys, {canonicalPathKey('/music2', pathContext: ctx)});
      expect(controllerFor('/music').hasListener, isFalse);

      // Disabling watch cancels active subscriptions and any pending debounced scan.
      controllerFor('/music2').add(WatchEvent(ChangeType.ADD, '/music2/track.flac'));
      await pumpEventQueue();
      appConfig.library.watchDirectories.value = false;
      await pumpEventQueue();
      expect(watcher.watchedDirectoryKeys, isEmpty);
      await Future<void>.delayed(settle);
      expect(scanCount, 0);

      // Re-enabling watch restores subscriptions.
      appConfig.library.watchDirectories.value = true;
      await pumpEventQueue();
      expect(watcher.watchedDirectoryKeys, {canonicalPathKey('/music2', pathContext: ctx)});
    },
  );

  test(
    'filters ignored paths and non-audio writes while coalescing bursts into one scan',
    () async {
      appConfig.library.directories.value = const ['/music'];
      appConfig.library.ignoredDirectories.value = const ['/music/ignored'];
      watcher.start();

      final events = controllerFor('/music');
      events.add(WatchEvent(ChangeType.ADD, '/music/cover.jpg'));
      events.add(WatchEvent(ChangeType.MODIFY, '/music/song.flac.tmp'));
      events.add(WatchEvent(ChangeType.ADD, '/music/ignored/track.mp3'));
      events.add(WatchEvent(ChangeType.REMOVE, '/music/ignored/old.mp3'));
      await Future<void>.delayed(settle);
      expect(scanCount, 0);

      // Burst of audio writes coalesces into a single scan.
      events.add(WatchEvent(ChangeType.ADD, '/music/a.flac'));
      events.add(WatchEvent(ChangeType.MODIFY, '/music/a.flac'));
      events.add(WatchEvent(ChangeType.ADD, 'sub/b.MP3'));
      await Future<void>.delayed(settle);
      expect(scanCount, 1);

      // REMOVE events pass through even for folders containing dots in their name.
      events.add(WatchEvent(ChangeType.REMOVE, '/music/Vol. 1'));
      await Future<void>.delayed(settle);
      expect(scanCount, 2);
    },
  );

  test('coalesces events arriving mid-scan into a single follow-up scan', () async {
    final firstScanGate = Completer<void>();
    onScan = () async {
      scanCount++;
      if (scanCount == 1) {
        await firstScanGate.future;
      }
    };
    appConfig.library.directories.value = const ['/music'];
    watcher.start();

    final events = controllerFor('/music');
    events.add(WatchEvent(ChangeType.ADD, '/music/first.mp3'));
    await Future<void>.delayed(settle);
    expect(scanCount, 1);

    events.add(WatchEvent(ChangeType.ADD, '/music/second.mp3'));
    events.add(WatchEvent(ChangeType.MODIFY, '/music/third.flac'));
    events.add(WatchEvent(ChangeType.REMOVE, '/music/old.wav'));
    await Future<void>.delayed(settle);
    expect(scanCount, 1);

    firstScanGate.complete();
    await Future<void>.delayed(settle);
    expect(scanCount, 2);
  });

  test('ignores watcher stream errors and handles idempotent dispose', () async {
    appConfig.library.directories.value = const ['/music'];
    watcher.start();

    final events = controllerFor('/music');
    events.addError(StateError('transient watcher error'));
    events.add(WatchEvent(ChangeType.ADD, '/music/after_error.mp3'));
    await Future<void>.delayed(settle);
    expect(scanCount, 1);

    events.add(WatchEvent(ChangeType.ADD, '/music/pending.mp3'));
    await pumpEventQueue();
    watcher.dispose();
    watcher.dispose();
    expect(events.hasListener, isFalse);
    await Future<void>.delayed(settle);
    expect(scanCount, 1);
  });
}
