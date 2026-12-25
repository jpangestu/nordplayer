import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nordplayer/core/audio/audio_models.dart';
import 'package:nordplayer/core/audio/play_queue.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

/// Coordinates [PlayQueue], [AudioBackend], and persisted [AudioConfig] independently of any
/// specific audio engine implementation.
final class PlaybackController({required final AudioBackend backend, required AudioConfig config}) {
  static const Duration _previousRestartThreshold = Duration(seconds: 3);
  static const Duration _uncachedMetadataHoldTimeout = Duration(milliseconds: 140);
  static const Duration _partialMetadataSettleDelay = Duration(milliseconds: 45);
  static const Duration _preloadNextDelay = Duration(milliseconds: 500);
  static const int _maxMetadataCacheEntries = 64;
  static const int _maxCachedArtworkEntries = 6;

  static double _initialLastNonZeroVolume(double initial) {
    final clamped = initial.clamp(0.0, 100.0);
    return clamped > 0 ? clamped : 50.0;
  }

  final AudioConfig _config = config;
  final PlayQueue _queue = PlayQueue(
    initialShuffle: config.isShuffle.value,
    initialRepeatMode: config.repeatMode.value,
  );

  final List<StreamSubscription<Object?>> _subscriptions = [];
  final Set<String> _favoriteTrackIds = {};
  final Map<String, TrackMetadataSnapshot> _metadataCache = {};

  double _lastNonZeroVolume = _initialLastNonZeroVolume(config.volume.value);
  TrackMetadataSnapshot _latestMetadata = TrackMetadataSnapshot.empty;

  Future<void>? _initFuture;
  Future<void>? _disposeFuture;
  Timer? _pendingTrackCommitTimer;
  Timer? _preloadNextTimer;
  bool _hasPendingTrackCommit = false;
  bool _disposed = false;
  bool _isTrackLoaded = false;
  int _loadGeneration = 0;

  // ====== High-Frequency Reactive State (ProgressBar) ============================================

  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> buffered = ValueNotifier<Duration>(Duration.zero);

  // ====== Low-Frequency Reactive State ===========================================================

  final ValueNotifier<AudioTrack?> currentTrack = ValueNotifier<AudioTrack?>(null);
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<PlaybackStatus> status = ValueNotifier<PlaybackStatus>(PlaybackStatus.idle);
  final ValueNotifier<bool> isShuffle = ValueNotifier<bool>(config.isShuffle.value);
  final ValueNotifier<PlaybackRepeatMode> repeatMode = ValueNotifier<PlaybackRepeatMode>(
    config.repeatMode.value,
  );
  final ValueNotifier<double> volume = ValueNotifier<double>(config.volume.value.clamp(0.0, 100.0));
  final ValueNotifier<bool> isMuted = ValueNotifier<bool>(config.isMuted.value);
  final ValueNotifier<bool> isCurrentTrackFavorite = ValueNotifier<bool>(false);
  final ValueNotifier<PlaybackQueueSnapshot> queue = ValueNotifier<PlaybackQueueSnapshot>(
    PlaybackQueueSnapshot.empty,
  );
  final ValueNotifier<List<AudioDeviceInfo>> audioDevices = ValueNotifier<List<AudioDeviceInfo>>(
    const [AudioDeviceInfo.auto],
  );
  final ValueNotifier<PlaybackError?> lastError = ValueNotifier<PlaybackError?>(null);

  /// Completes once the backend and persisted preferences have finished initializing.
  Future<void> get ready => initialize();

  Future<void> initialize() {
    if (_disposed) return Future.value();
    return _initFuture ??= _performInitialize();
  }

  Future<void> _performInitialize() async {
    await backend.initialize();
    if (_disposed) return;

    final persistedDevice = _config.audioDevice.value;

    await Future.wait([
      backend.setVolume(_config.volume.value.clamp(0.0, 100.0)),
      backend.setMuted(_config.isMuted.value),
      backend.setLoopSingle(_config.repeatMode.value == PlaybackRepeatMode.one),
      backend.setGapless(_config.gapless.value),
      backend.setReplayGain(_config.replayGain.value),
      if (persistedDevice.isNotEmpty && persistedDevice != 'auto')
        backend.setAudioDevice(persistedDevice),
    ]);
    if (_disposed) return;

    _subscriptions.addAll([
      // High-frequency playback streams
      backend.positionStream.listen((v) {
        if (!_disposed) position.value = v;
      }),
      backend.durationStream.listen((v) {
        if (!_disposed) duration.value = v;
      }),
      backend.bufferedStream.listen((v) {
        if (!_disposed) buffered.value = v;
      }),

      // Low-frequency playback streams
      backend.playingStream.listen((v) {
        if (!_disposed) isPlaying.value = v;
      }),
      backend.statusStream.listen((s) {
        if (!_disposed) status.value = s;
      }),
      backend.volumeStream.listen(_handleBackendVolumeChanged),
      backend.mutedStream.listen((muted) {
        if (_disposed) return;
        isMuted.value = muted;
        _syncConfig(_config.isMuted, muted);
      }),
      backend.autoAdvancedStream.listen((_) => _handleAutoAdvanced()),
      backend.trackMetadataStream.listen(_handleTrackMetadata),
      backend.audioDevicesStream.listen((devices) {
        if (!_disposed) audioDevices.value = devices;
      }),
      backend.errorStream.listen((error) {
        if (_disposed) return;
        lastError.value = error;
        if (error.isFatal && _hasPendingTrackCommit) {
          _cancelPendingTrackCommit();
          _resolveCurrentTrack();
        }
      }),
      backend.mediaCommandStream.listen(_handleMediaCommand),

      // External config file / Settings changes → controller/backend
      _config.volume.changes.listen((next) {
        final clamped = next.clamp(0.0, 100.0);
        if (!_disposed && volume.value != clamped) unawaited(setVolume(clamped));
      }),
      _config.isMuted.changes.listen((next) {
        if (!_disposed && isMuted.value != next) unawaited(setMuted(next));
      }),
      _config.repeatMode.changes.listen((next) {
        if (!_disposed && repeatMode.value != next) unawaited(setRepeatMode(next));
      }),
      _config.isShuffle.changes.listen((next) {
        if (!_disposed && isShuffle.value != next) unawaited(setShuffle(next));
      }),
      _config.gapless.changes.listen((next) {
        if (!_disposed) unawaited(backend.setGapless(next));
      }),
      _config.replayGain.changes.listen((next) {
        if (!_disposed) unawaited(backend.setReplayGain(next));
      }),
      _config.audioDevice.changes.listen((next) {
        if (!_disposed) unawaited(backend.setAudioDevice(next));
      }),
    ]);
  }

  // ====== Queue & Loading Actions ================================================================

  Future<void> openTrack(AudioTrack track, {bool play = true}) =>
      openTracks([track], initialIndex: 0, play: play);

  Future<void> openTracks(List<AudioTrack> tracks, {int initialIndex = 0, bool play = true}) =>
      _whenReady(() async {
        lastError.value = null;
        final active = _queue.openTracks(tracks, initialIndex: initialIndex);
        if (active == null) {
          await _resetToEmpty();
          return;
        }
        await _loadActiveTrack(active, play: play);
      });

  Future<void> addTrack(AudioTrack track) => addTracks([track]);

  Future<void> addTracks(List<AudioTrack> tracks) => _whenReady(() async {
    if (tracks.isEmpty) return;
    final wasEmpty = _queue.addTracks(tracks);
    if (wasEmpty) {
      await _loadActiveTrack(tracks.first, play: true);
    } else {
      queue.value = _queue.snapshot;
      await _preloadNextNow(_queue.peekNext());
    }
  });

  Future<void> playNextInQueue(AudioTrack track) => _whenReady(() async {
    final wasEmpty = _queue.insertNext(track);
    if (wasEmpty) {
      await _loadActiveTrack(track, play: true);
    } else {
      queue.value = _queue.snapshot;
      await _preloadNextNow(_queue.peekNext());
    }
  });

  Future<void> jumpToQueueIndex(int index) => _whenReady(() async {
    final target = _queue.jumpTo(index);
    if (target == null) return;
    await _loadActiveTrack(target, play: true);
  });

  Future<void> removeFromQueue(int index) => _whenReady(() async {
    final result = _queue.removeAt(index);
    if (result.activeTrackChanged) {
      final next = result.nextCurrent;
      if (next == null) {
        await _resetToEmpty();
      } else {
        await _loadActiveTrack(next, play: isPlaying.value);
      }
      return;
    }
    queue.value = _queue.snapshot;
    await _preloadNextNow(_queue.peekNext());
  });

  Future<void> moveQueueItem(int from, int to) => _whenReady(() async {
    _queue.move(from, to);
    queue.value = _queue.snapshot;
    await _preloadNextNow(_queue.peekNext());
  });

  Future<void> clearQueue({bool keepCurrent = false}) => _whenReady(() async {
    _queue.clear(keepCurrent: keepCurrent);
    if (_queue.isEmpty) {
      await _resetToEmpty();
      return;
    }
    queue.value = _queue.snapshot;
    await _preloadNextNow(null);
  });

  // ====== Transport Actions ======================================================================

  Future<void> play() => _whenReady(() async {
    final active = _queue.currentTrack;
    if (active == null) return;
    if (!_isTrackLoaded || status.value == PlaybackStatus.idle) {
      await _loadActiveTrack(active, play: true);
      return;
    }
    await backend.play();
  });

  Future<void> pause() => _whenReady(() async {
    if (_queue.currentTrack == null) return;
    await backend.pause();
  });

  Future<void> togglePlayPause() => _whenReady(() async {
    final active = _queue.currentTrack;
    if (active == null) return;
    if (isPlaying.value) {
      await backend.pause();
    } else if (!_isTrackLoaded || status.value == PlaybackStatus.idle) {
      await _loadActiveTrack(active, play: true);
    } else {
      await backend.play();
    }
  });

  Future<void> stop({bool keepQueue = false}) => _whenReady(() async {
    if (!keepQueue) {
      _queue.clear();
      await _resetToEmpty();
      return;
    }
    ++_loadGeneration;
    _cancelScheduledPreload();
    _isTrackLoaded = false;
    await backend.stop();
    if (_disposed) return;
    position.value = Duration.zero;
    buffered.value = Duration.zero;
  });

  Future<void> seek(Duration target) => _whenReady(() async {
    if (_queue.currentTrack == null || !_isTrackLoaded) return;
    final maxDuration = duration.value;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (maxDuration > Duration.zero && target > maxDuration ? maxDuration : target);
    position.value = clamped;
    await backend.seek(clamped);
  });

  Future<void> skipNext() => _whenReady(() async {
    if (_queue.currentTrack == null) return;
    final next = _queue.stepNext();
    if (next == null) return;
    await _loadActiveTrack(next, play: true);
  });

  Future<void> skipPrevious() => _whenReady(() async {
    if (_queue.currentTrack == null) return;
    if (position.value > _previousRestartThreshold) {
      await seek(Duration.zero);
      return;
    }
    final previous = _queue.stepPrevious();
    if (previous == null) {
      await seek(Duration.zero);
      return;
    }
    await _loadActiveTrack(previous, play: true);
  });

  // ====== Mode & Volume Actions ==================================================================

  Future<void> toggleShuffle() => setShuffle(!isShuffle.value);

  Future<void> setShuffle(bool enabled) => _whenReady(() async {
    _queue.setShuffle(enabled);
    isShuffle.value = enabled;
    _syncConfig(_config.isShuffle, enabled);
    queue.value = _queue.snapshot;
    await _preloadNextNow(_queue.peekNext());
  });

  Future<void> cycleRepeatMode() {
    final next = switch (repeatMode.value) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
    return setRepeatMode(next);
  }

  Future<void> setRepeatMode(PlaybackRepeatMode mode) => _whenReady(() async {
    _queue.setRepeatMode(mode);
    repeatMode.value = mode;
    _syncConfig(_config.repeatMode, mode);
    await backend.setLoopSingle(mode == PlaybackRepeatMode.one);
    if (_disposed) return;
    await _preloadNextNow(_queue.peekNext());
  });

  Future<void> setVolume(double value) => _whenReady(() async {
    final clamped = value.clamp(0.0, 100.0);
    volume.value = clamped;
    _syncConfig(_config.volume, clamped);
    await backend.setVolume(clamped);
    if (_disposed) return;

    if (clamped > 0) {
      _lastNonZeroVolume = clamped;
      if (isMuted.value) {
        await setMuted(false);
      }
    } else if (!isMuted.value) {
      await setMuted(true);
    }
  });

  Future<void> setMuted(bool muted) => _whenReady(() async {
    isMuted.value = muted;
    _syncConfig(_config.isMuted, muted);
    await backend.setMuted(muted);
  });

  Future<void> toggleMute() async {
    if (_disposed) return;
    if (isMuted.value) {
      if (volume.value <= 0) {
        final restored = _lastNonZeroVolume > 0 ? _lastNonZeroVolume : 50.0;
        await setVolume(restored);
      } else {
        await setMuted(false);
      }
    } else {
      if (volume.value > 0) {
        _lastNonZeroVolume = volume.value;
      }
      await setMuted(true);
    }
  }

  Future<void> toggleFavorite() => _whenReady(() async {
    final track = _queue.currentTrack;
    if (track == null) return;

    final isNowFavorite = _favoriteTrackIds.add(track.id);
    if (!isNowFavorite) {
      _favoriteTrackIds.remove(track.id);
    }
    isCurrentTrackFavorite.value = isNowFavorite;
    await backend.setMediaSessionFavorite(isNowFavorite);
  });

  bool isTrackFavorite(String trackId) => _favoriteTrackIds.contains(trackId);

  Future<void> setAudioDevice(String deviceName) => _whenReady(() async {
    _syncConfig(_config.audioDevice, deviceName);
    await backend.setAudioDevice(deviceName);
  });

  Future<void> setGapless(AudioGaplessMode mode) => _whenReady(() async {
    _syncConfig(_config.gapless, mode);
    await backend.setGapless(mode);
  });

  Future<void> setReplayGain(AudioReplayGainMode mode) => _whenReady(() async {
    _syncConfig(_config.replayGain, mode);
    await backend.setReplayGain(mode);
  });

  // ====== Lifecycle ==============================================================================

  Future<void> dispose() {
    if (_disposeFuture != null) return _disposeFuture!;
    _disposed = true;
    _disposeFuture = _performDispose();
    return _disposeFuture!;
  }

  Future<void> _performDispose() async {
    _cancelPendingTrackCommit();
    _cancelScheduledPreload();
    _metadataCache.clear();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await backend.dispose();

    position.dispose();
    duration.dispose();
    buffered.dispose();
    currentTrack.dispose();
    isPlaying.dispose();
    status.dispose();
    isShuffle.dispose();
    repeatMode.dispose();
    volume.dispose();
    isMuted.dispose();
    isCurrentTrackFavorite.dispose();
    queue.dispose();
    audioDevices.dispose();
    lastError.dispose();
  }

  // ====== Internal Helpers =======================================================================

  Future<void> _whenReady(Future<void> Function() action) async {
    if (_disposed) return;
    await ready;
    if (_disposed) return;
    await action();
  }

  void _syncConfig<T>(ConfigEntry<T> entry, T value) {
    if (entry.value != value) {
      entry.value = value;
    }
  }

  Future<void> _loadActiveTrack(AudioTrack track, {required bool play}) async {
    final generation = ++_loadGeneration;
    _cancelPendingTrackCommit();
    _cancelScheduledPreload();

    final cached = _metadataCache[_normalizeUri(track.uri)];
    _latestMetadata = cached ?? TrackMetadataSnapshot.empty;
    position.value = Duration.zero;
    duration.value = track.duration ?? Duration.zero;
    buffered.value = Duration.zero;
    queue.value = _queue.snapshot;

    final favorite = _favoriteTrackIds.contains(track.id);
    isCurrentTrackFavorite.value = favorite;

    final hasImmediateMetadata =
        cached?.artwork != null || (track.title != null && track.artwork != null);
    if (hasImmediateMetadata) {
      _resolveCurrentTrack();
    } else {
      _schedulePendingTrackCommit(_uncachedMetadataHoldTimeout, generation);
    }

    await backend.load(track, play: play);
    if (_disposed || generation != _loadGeneration) return;
    _isTrackLoaded = true;
    await backend.setMediaSessionFavorite(favorite);
    if (_disposed || generation != _loadGeneration) return;
    _schedulePreloadNext(generation);
  }

  Future<void> _resetToEmpty() async {
    final generation = ++_loadGeneration;
    _cancelPendingTrackCommit();
    _cancelScheduledPreload();
    _isTrackLoaded = false;
    _latestMetadata = TrackMetadataSnapshot.empty;
    queue.value = PlaybackQueueSnapshot.empty;
    currentTrack.value = null;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    buffered.value = Duration.zero;
    isCurrentTrackFavorite.value = false;
    await backend.stop();
    if (_disposed || generation != _loadGeneration) return;
    await backend.setMediaSessionFavorite(false);
  }

  void _handleAutoAdvanced() {
    if (_disposed) return;
    final generation = ++_loadGeneration;
    _cancelPendingTrackCommit();
    _cancelScheduledPreload();
    final promoted = _queue.commitAutoAdvance();
    queue.value = _queue.snapshot;

    if (promoted == null) {
      _isTrackLoaded = false;
      currentTrack.value = null;
      isCurrentTrackFavorite.value = false;
      return;
    }

    final favorite = _favoriteTrackIds.contains(promoted.id);
    isCurrentTrackFavorite.value = favorite;

    final cached = _metadataCache[_normalizeUri(promoted.uri)];
    final matchesLive = _sourceMatchesTrack(_latestMetadata.sourceUri, promoted);
    if (!matchesLive) {
      _latestMetadata = cached ?? TrackMetadataSnapshot.empty;
    }

    final hasImmediateMetadata =
        matchesLive ||
        cached?.artwork != null ||
        (promoted.title != null && promoted.artwork != null);
    if (hasImmediateMetadata) {
      _resolveCurrentTrack();
    } else {
      _schedulePendingTrackCommit(_uncachedMetadataHoldTimeout, generation);
    }

    unawaited(backend.setMediaSessionFavorite(favorite));
    unawaited(backend.preloadNext(_queue.peekNext()));
  }

  void _handleTrackMetadata(TrackMetadataSnapshot meta) {
    if (_disposed) return;
    final active = _queue.currentTrack;
    if (active == null) {
      _latestMetadata = meta;
      return;
    }
    if (!_sourceMatchesTrack(meta.sourceUri, active)) {
      _latestMetadata = meta;
      return;
    }

    final key = _normalizeUri(active.uri);
    final existing = _metadataCache[key];
    final effective = existing == null
        ? meta
        : TrackMetadataSnapshot(
            sourceUri: meta.sourceUri,
            title: meta.title ?? existing.title,
            artist: meta.artist ?? existing.artist,
            album: meta.album ?? existing.album,
            artwork: meta.artwork ?? existing.artwork,
            fallbackTitle: meta.fallbackTitle.isNotEmpty
                ? meta.fallbackTitle
                : existing.fallbackTitle,
          );

    _latestMetadata = effective;
    _cacheMetadata(key, effective);

    if (_hasPendingTrackCommit) {
      final hasTags = effective.title != null || effective.artist != null;
      if (effective.artwork != null && hasTags) {
        _cancelPendingTrackCommit();
        _resolveCurrentTrack();
      } else {
        _schedulePendingTrackCommit(_partialMetadataSettleDelay, _loadGeneration);
      }
      return;
    }

    _resolveCurrentTrack();
  }

  void _cacheMetadata(String key, TrackMetadataSnapshot snapshot) {
    _metadataCache.remove(key);
    _metadataCache[key] = snapshot;
    if (_metadataCache.length > _maxMetadataCacheEntries) {
      _metadataCache.remove(_metadataCache.keys.first);
    }
    if (snapshot.artwork != null) {
      _evictExcessCachedArtwork();
    }
  }

  /// Retains text tags for up to [_maxMetadataCacheEntries] tracks while stripping artwork
  /// references beyond the [_maxCachedArtworkEntries] most recent entries so older cover buffers
  /// can be garbage-collected promptly.
  void _evictExcessCachedArtwork() {
    final artworkKeys = [
      for (final entry in _metadataCache.entries)
        if (entry.value.artwork != null) entry.key,
    ];
    final excess = artworkKeys.length - _maxCachedArtworkEntries;
    for (var i = 0; i < excess; i++) {
      final evictKey = artworkKeys[i];
      final old = _metadataCache[evictKey]!;
      _metadataCache[evictKey] = TrackMetadataSnapshot(
        sourceUri: old.sourceUri,
        title: old.title,
        artist: old.artist,
        album: old.album,
        fallbackTitle: old.fallbackTitle,
      );
    }
  }

  void _schedulePendingTrackCommit(Duration delay, int generation) {
    _pendingTrackCommitTimer?.cancel();
    _hasPendingTrackCommit = true;
    _pendingTrackCommitTimer = Timer(delay, () {
      if (_disposed || generation != _loadGeneration) return;
      _hasPendingTrackCommit = false;
      _pendingTrackCommitTimer = null;
      _resolveCurrentTrack();
    });
  }

  void _cancelPendingTrackCommit() {
    _pendingTrackCommitTimer?.cancel();
    _pendingTrackCommitTimer = null;
    _hasPendingTrackCommit = false;
  }

  Future<void> _preloadNextNow(AudioTrack? track) {
    _cancelScheduledPreload();
    return backend.preloadNext(track);
  }

  void _schedulePreloadNext(int generation) {
    _preloadNextTimer?.cancel();
    _preloadNextTimer = Timer(_preloadNextDelay, () {
      _preloadNextTimer = null;
      if (_disposed || generation != _loadGeneration) return;
      unawaited(backend.preloadNext(_queue.peekNext()));
    });
  }

  void _cancelScheduledPreload() {
    _preloadNextTimer?.cancel();
    _preloadNextTimer = null;
  }

  void _handleBackendVolumeChanged(double next) {
    if (_disposed) return;
    final clamped = next.clamp(0.0, 100.0);
    if (clamped > 0) {
      _lastNonZeroVolume = clamped;
    }
    volume.value = clamped;
    _syncConfig(_config.volume, clamped);
  }

  void _handleMediaCommand(BackendMediaCommand command) {
    if (_disposed) return;
    switch (command) {
      case BackendMediaCommandNext():
        unawaited(skipNext());
      case BackendMediaCommandPrevious():
        unawaited(skipPrevious());
      case BackendMediaCommandStop():
        ++_loadGeneration;
        _isTrackLoaded = false;
        position.value = Duration.zero;
        buffered.value = Duration.zero;
      case BackendMediaCommandLike():
        unawaited(toggleFavorite());
    }
  }

  void _resolveCurrentTrack() {
    if (_disposed) return;
    final queueTrack = _queue.currentTrack;
    if (queueTrack == null) {
      currentTrack.value = null;
      return;
    }

    final meta = _sourceMatchesTrack(_latestMetadata.sourceUri, queueTrack)
        ? _latestMetadata
        : TrackMetadataSnapshot.empty;

    final resolvedTitle = _firstNonEmpty([queueTrack.title, meta.title, meta.fallbackTitle]);
    final resolvedArtist = _firstNonEmpty([queueTrack.artist, meta.artist]);
    final resolvedAlbum = _firstNonEmpty([queueTrack.album, meta.album]);
    final resolvedArtwork = queueTrack.artwork ?? meta.artwork;

    currentTrack.value = queueTrack.copyWith(
      title: resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      artwork: resolvedArtwork,
      clearArtwork: resolvedArtwork == null,
    );
  }

  static String _normalizeUri(String uri) => p.normalize(uri);

  static bool _sourceMatchesTrack(String? sourceUri, AudioTrack track) {
    if (sourceUri == null || sourceUri.isEmpty) return false;
    if (sourceUri == track.uri) return true;
    return _normalizeUri(sourceUri) == _normalizeUri(track.uri);
  }

  static String? _firstNonEmpty(List<String?> candidates) {
    for (final value in candidates) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }
}
