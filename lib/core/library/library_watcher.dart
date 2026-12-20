import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/library/library_directories.dart';
import 'package:nordplayer/core/library/library_indexer.dart';
import 'package:nordplayer/core/library/library_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:watcher/watcher.dart';

/// Provides the singleton [LibraryWatcher] that triggers debounced scans on filesystem changes.
final Provider<LibraryWatcher> libraryWatcherProvider = Provider<LibraryWatcher>((ref) {
  final indexer = ref.watch(libraryIndexerProvider);
  final watcher = LibraryWatcher(
    config: ref.read(appConfigProvider).library,
    onScanRequested: indexer.scanLibrary,
  );
  ref.onDispose(watcher.dispose);
  return watcher;
});

Stream<WatchEvent> _defaultWatchDirectory(String path) => DirectoryWatcher(path).events;
bool _defaultDirectoryExists(String path) => Directory(path).existsSync();

/// Watches tracked music directories and coalesces filesystem event bursts into debounced scans.
final class LibraryWatcher({
  required final LibraryConfig _config,
  required final Future<void> Function() _onScanRequested,
  final Duration _debounceDuration = const Duration(milliseconds: 1200),
  final Stream<WatchEvent> Function(String directoryPath) _watchDirectory = _defaultWatchDirectory,
  final bool Function(String directoryPath) _directoryExists = _defaultDirectoryExists,
  p.Context? pathContext,
}) {
  final p.Context _path = pathContext ?? p.context;
  final Map<String, StreamSubscription<WatchEvent>> _subscriptions = {};
  final List<StreamSubscription<Object?>> _configSubscriptions = [];

  Timer? _debounceTimer;
  bool _started = false;
  bool _isDisposed = false;
  bool _scanInFlight = false;
  bool _rescanPending = false;

  /// Canonical path keys of directories currently being watched.
  Set<String> get watchedDirectoryKeys => Set<String>.unmodifiable(_subscriptions.keys);

  /// Begins listening to config changes and starts watchers for currently tracked directories.
  void start() {
    if (_started || _isDisposed) return;
    _started = true;
    _configSubscriptions.add(_config.watchDirectories.changes.listen((_) => syncWatchers()));
    _configSubscriptions.add(_config.directories.changes.listen((_) => syncWatchers()));
    syncWatchers();
  }

  /// Reconciles active directory watchers with the current [LibraryConfig].
  void syncWatchers() {
    if (_isDisposed) return;

    if (!_config.watchDirectories.value) {
      _debounceTimer?.cancel();
      _debounceTimer = null;
      _rescanPending = false;
      _cancelAllWatchers();
      return;
    }

    final desired = <String, String>{};
    for (final dir in _config.directories.value) {
      final key = canonicalPathKey(dir, pathContext: _path);
      if (key.isNotEmpty) {
        desired[key] = dir;
      }
    }

    _subscriptions.removeWhere((key, sub) {
      if (desired.containsKey(key)) return false;
      unawaited(sub.cancel());
      return true;
    });

    for (final entry in desired.entries) {
      if (_subscriptions.containsKey(entry.key)) continue;
      if (!_directoryExists(entry.value)) continue;
      try {
        _subscriptions[entry.key] = _watchDirectory(entry.value).listen(
          (event) => _handleEvent(event, entry.value),
          onError: (Object _, StackTrace _) {},
        );
      } on Object {
        continue;
      }
    }
  }

  /// Stops all config listeners, directory watchers, and pending debounced scans.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _rescanPending = false;
    for (final sub in _configSubscriptions) {
      unawaited(sub.cancel());
    }
    _configSubscriptions.clear();
    _cancelAllWatchers();
  }

  void _cancelAllWatchers() {
    for (final sub in _subscriptions.values) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
  }

  void _handleEvent(WatchEvent event, String rootDir) {
    if (_isDisposed || !_config.watchDirectories.value) return;

    final eventPath = _path.isAbsolute(event.path) ? event.path : _path.join(rootDir, event.path);
    final normalized = normalizeDirectoryPath(eventPath, pathContext: _path);
    if (normalized.isEmpty) return;

    for (final ignored in _config.ignoredDirectories.value) {
      if (_path.equals(ignored, normalized) || _path.isWithin(ignored, normalized)) return;
    }

    // Allow all REMOVE events through so deleted/moved folders (even with dots in their names)
    // still trigger a reconciliation scan.
    final ext = _path.extension(normalized).toLowerCase();
    if (event.type != ChangeType.REMOVE && !supportedAudioExtensions.contains(ext)) return;

    _scheduleScan();
  }

  void _scheduleScan() {
    if (_isDisposed || !_config.watchDirectories.value) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDuration, _triggerScan);
  }

  void _triggerScan() {
    _debounceTimer = null;
    if (_isDisposed || !_config.watchDirectories.value) return;
    if (_scanInFlight) {
      _rescanPending = true;
      return;
    }
    _scanInFlight = true;
    unawaited(_runScan());
  }

  Future<void> _runScan() async {
    try {
      await _onScanRequested();
    } on Object {
      // LibraryIndexer records lastError on its progress notifier.
    } finally {
      _scanInFlight = false;
      if (_rescanPending && !_isDisposed && _config.watchDirectories.value) {
        _rescanPending = false;
        _scheduleScan();
      }
    }
  }
}
