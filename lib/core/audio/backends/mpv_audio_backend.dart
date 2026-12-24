import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List, listEquals;
import 'package:flutter/painting.dart' show ImageProvider;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:nordplayer/core/audio/audio_models.dart';

/// Concrete [AudioBackend] backed by `mpv_audio_kit` (`libmpv`).
///
/// Keeps only a 1–2 item `[current, next]` playlist inside `libmpv` so Nordplayer owns all queue,
/// shuffle, and repeat-all semantics while still getting true native gapless transitions and OS
/// media-session integration (Windows SMTC / Linux MPRIS).
final class MpvAudioBackend({PlayerApi? player, double initialVolume = 75.0})
    implements AudioBackend {
  static const int _maxCoverArtCacheEntries = 6;
  static const int _maxCoverArtCacheBytes = 8 * 1024 * 1024;
  static const int _demuxerMaxBytes = 8 * 1024 * 1024;
  static const int _demuxerMaxBackBytes = 2 * 1024 * 1024;

  static const Set<MediaAction> _mediaSessionActions = {
    MediaAction.play,
    MediaAction.pause,
    MediaAction.playPause,
    MediaAction.next,
    MediaAction.previous,
    MediaAction.seek,
    MediaAction.like,
  };

  final PlayerApi _player =
      player ??
      Player(
        configuration: PlayerConfiguration(
          autoPlay: false,
          initialVolume: initialVolume.clamp(0.0, 100.0),
          resumePlayback: false,
          normalizeDownmix: true,
        ),
      );

  final List<StreamSubscription<Object?>> _subscriptions = [];
  final StreamController<AudioTrack> _autoAdvancedController =
      StreamController<AudioTrack>.broadcast();
  final StreamController<TrackMetadataSnapshot> _metadataController =
      StreamController<TrackMetadataSnapshot>.broadcast();
  final StreamController<PlaybackError> _errorController =
      StreamController<PlaybackError>.broadcast();
  final StreamController<BackendMediaCommand> _mediaCommandController =
      StreamController<BackendMediaCommand>.broadcast();

  Future<void>? _initFuture;
  Future<void>? _disposeFuture;
  Future<void> _playlistOp = Future.value();
  bool _disposed = false;
  bool _isMutatingPlaylist = false;
  bool _hasLoadedTrack = false;
  bool _loopSingle = false;
  int _loadEpoch = 0;

  AudioTrack? _preloadedNextTrack;
  final List<({Uint8List bytes, ImageProvider image})> _coverArtCache = [];
  int _coverArtCacheBytes = 0;
  ImageProvider? _currentCoverImage;
  bool _metadataEmitScheduled = false;
  TrackMetadataSnapshot _lastMetadata = TrackMetadataSnapshot.empty;

  // ====== Lifecycle ==============================================================================

  @override
  Future<void> initialize() {
    if (_disposed) return Future.value();
    return _initFuture ??= _performInitialize();
  }

  Future<void> _performInitialize() async {
    await _player.initialized;
    if (_disposed) return;

    await Future.wait([
      _player.setAudioClientName('Nordplayer'),
      _player.setAudioMediaRole(true),
      _player.setPrefetchPlaylist(true),
      _player.setDemuxer(
        const DemuxerSettings(maxBytes: _demuxerMaxBytes, maxBackBytes: _demuxerMaxBackBytes),
      ),
      _player.setMediaSession(
        const MediaSession(
          appName: 'Nordplayer',
          desktopEntry: 'com.nordplayer.nordplayer',
          artwork: MediaSessionArtwork.embedded,
          actions: _mediaSessionActions,
          autoApplyPlaylistNavigation: false,
        ),
      ),
    ]);
    if (_disposed) return;

    _subscriptions.addAll([
      _player.stream.playlist.listen(_handlePlaylistChanged),
      _player.stream.metadata.listen((_) => _scheduleMetadataEmit()),
      _player.stream.mediaTitle.listen((_) => _scheduleMetadataEmit()),
      _player.stream.coverArt.listen((art) {
        _currentCoverImage = art == null ? null : _resolveCachedCoverImage(art);
        _scheduleMetadataEmit();
      }),
      _player.stream.error.listen(_handleError),
      _player.stream.mediaSessionCommands.listen(_handleMediaSessionCommand),
    ]);
  }

  @override
  Future<void> dispose() {
    if (_disposeFuture != null) return _disposeFuture!;
    _disposed = true;
    _disposeFuture = _performDispose();
    return _disposeFuture!;
  }

  Future<void> _performDispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    _coverArtCache.clear();
    _coverArtCacheBytes = 0;
    _currentCoverImage = null;
    await _player.dispose();
    await _autoAdvancedController.close();
    await _metadataController.close();
    await _errorController.close();
    await _mediaCommandController.close();
  }

  // ====== Track Loading & Gapless Lookahead ======================================================

  @override
  Future<void> load(AudioTrack track, {bool play = true}) {
    final epoch = ++_loadEpoch;
    return _enqueuePlaylistOp(() async {
      if (epoch != _loadEpoch) return;
      _preloadedNextTrack = null;
      await _player.open(_toMedia(track), play: play);
      if (_disposed || epoch != _loadEpoch) return;
      _hasLoadedTrack = true;
    }, checkAutoAdvanceAfter: false);
  }

  @override
  Future<void> preloadNext(AudioTrack? track) {
    final epoch = _loadEpoch;
    return _enqueuePlaylistOp(() async {
      if (epoch != _loadEpoch) return;
      if (!_hasLoadedTrack) {
        _preloadedNextTrack = null;
        return;
      }

      // If mpv already advanced to the preloaded slot before this op started, let the post-mutation
      // auto-advance handler promote it and trigger a fresh preload for the new active track.
      if (_preloadedNextTrack != null && _player.state.playback.playlist.index == 1) {
        return;
      }

      if (track == null) {
        if (_preloadedNextTrack != null) {
          _preloadedNextTrack = null;
          await _player.clearPlaylist(keepCurrent: true);
        }
        return;
      }

      if (_preloadedNextTrack?.uri == track.uri) {
        return;
      }

      if (_preloadedNextTrack != null) {
        await _player.clearPlaylist(keepCurrent: true);
        _preloadedNextTrack = null;
      }
      if (epoch != _loadEpoch) return;
      await _player.add(_toMedia(track));
      if (epoch == _loadEpoch) {
        _preloadedNextTrack = track;
      }
    });
  }

  // ====== Transport ==============================================================================

  @override
  Future<void> play() => _guarded(_player.play);

  @override
  Future<void> pause() => _guarded(_player.pause);

  @override
  Future<void> stop() {
    ++_loadEpoch;
    return _enqueuePlaylistOp(() async {
      _hasLoadedTrack = false;
      _preloadedNextTrack = null;
      await _player.stop(keepPlaylist: false);
    }, checkAutoAdvanceAfter: false);
  }

  @override
  Future<void> seek(Duration position) =>
      _guarded(() => _player.seek(position < Duration.zero ? Duration.zero : position));

  // ====== Audio Output & Basic Playback Options ==================================================

  @override
  Future<void> setVolume(double volume) =>
      _guarded(() => _player.setVolume(volume.clamp(0.0, 100.0)));

  @override
  Future<void> setMuted(bool muted) => _guarded(() => _player.setMute(muted));

  @override
  Future<void> setLoopSingle(bool enabled) {
    _loopSingle = enabled;
    return _guarded(() => _player.setLoop(enabled ? Loop.file : Loop.off));
  }

  @override
  Future<void> setGapless(AudioGaplessMode mode) =>
      _guarded(() => _player.setGapless(_toGapless(mode)));

  @override
  Future<void> setReplayGain(AudioReplayGainMode mode) => _guarded(() {
    final updated = _player.state.settings.replayGain.copyWith(mode: _toReplayGain(mode));
    return _player.setReplayGain(updated);
  });

  @override
  Future<void> setAudioDevice(String deviceName) => _guarded(() {
    final target = deviceName.trim().isEmpty ? 'auto' : deviceName;
    final devices = _player.state.output.audioDevices;
    final matched = devices.firstWhere(
      (d) => d.name == target,
      orElse: () => Device(name: target, description: target),
    );
    return _player.setAudioDevice(matched);
  });

  @override
  Future<void> setMediaSessionFavorite(bool isFavorite) => _guarded(() {
    final current = _player.state.settings.mediaSession;
    if (current == null || current.isFavorite == isFavorite) return Future.value();
    return _player.setMediaSession(current.copyWith(isFavorite: isFavorite));
  });

  // ====== Streams ================================================================================

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<Duration> get bufferedStream => _player.stream.buffer;

  @override
  Stream<bool> get playingStream => _player.stream.playWhenReady;

  @override
  Stream<PlaybackStatus> get statusStream =>
      _player.stream.playbackState.map(_fromMpvPlaybackState);

  @override
  Stream<double> get volumeStream => _player.stream.volume.map((v) => v.clamp(0.0, 100.0));

  @override
  Stream<bool> get mutedStream => _player.stream.mute;

  @override
  Stream<AudioTrack> get autoAdvancedStream => _autoAdvancedController.stream;

  @override
  Stream<TrackMetadataSnapshot> get trackMetadataStream => _metadataController.stream;

  @override
  Stream<List<AudioDeviceInfo>> get audioDevicesStream => _player.stream.audioDevices.map(
    (devices) => List<AudioDeviceInfo>.unmodifiable([
      for (final d in devices) AudioDeviceInfo(name: d.name, description: d.description),
    ]),
  );

  @override
  Stream<PlaybackError> get errorStream => _errorController.stream;

  @override
  Stream<BackendMediaCommand> get mediaCommandStream => _mediaCommandController.stream;

  // ====== Internal Helpers =======================================================================

  Future<void> _enqueuePlaylistOp(
    Future<void> Function() action, {
    bool checkAutoAdvanceAfter = true,
  }) {
    final next = _playlistOp.then((_) async {
      if (_disposed) return;
      _isMutatingPlaylist = true;
      try {
        await action();
      } on Object catch (error) {
        if (!_disposed) {
          _errorController.add(PlaybackError(message: error.toString(), cause: error));
        }
      } finally {
        _isMutatingPlaylist = false;
      }
      if (checkAutoAdvanceAfter && !_disposed) {
        _checkAutoAdvance(_player.state.playback.playlist);
      }
    });
    _playlistOp = next;
    return next;
  }

  Future<void> _guarded(Future<void> Function() action) async {
    if (_disposed) return;
    try {
      await action();
    } on Object catch (error) {
      if (!_disposed) {
        _errorController.add(PlaybackError(message: error.toString(), cause: error));
      }
    }
  }

  void _handlePlaylistChanged(Playlist playlist) {
    if (_disposed || _isMutatingPlaylist) return;
    if (playlist.items.isEmpty) {
      _hasLoadedTrack = false;
      _preloadedNextTrack = null;
      return;
    }
    _checkAutoAdvance(playlist);
  }

  void _checkAutoAdvance(Playlist playlist) {
    if (_disposed || _isMutatingPlaylist) return;
    if (playlist.index == 1 && _preloadedNextTrack != null) {
      final promoted = _preloadedNextTrack!;
      _preloadedNextTrack = null;
      unawaited(
        _enqueuePlaylistOp(() async {
          await _player.clearPlaylist(keepCurrent: true);
          if (!_disposed) {
            _autoAdvancedController.add(promoted);
          }
        }, checkAutoAdvanceAfter: false),
      );
    }
  }

  ImageProvider _resolveCachedCoverImage(CoverArt art) {
    final bytes = art.bytes;
    for (var i = _coverArtCache.length - 1; i >= 0; i--) {
      final entry = _coverArtCache[i];
      if (entry.bytes.length == bytes.length && listEquals(entry.bytes, bytes)) {
        if (i != _coverArtCache.length - 1) {
          _coverArtCache
            ..removeAt(i)
            ..add(entry);
        }
        return entry.image;
      }
    }
    final image = art.image;
    if (bytes.length <= _maxCoverArtCacheBytes) {
      _coverArtCache.add((bytes: bytes, image: image));
      _coverArtCacheBytes += bytes.length;
      while (_coverArtCache.length > _maxCoverArtCacheEntries ||
          _coverArtCacheBytes > _maxCoverArtCacheBytes) {
        final evicted = _coverArtCache.removeAt(0);
        _coverArtCacheBytes -= evicted.bytes.length;
      }
    }
    return image;
  }

  void _scheduleMetadataEmit() {
    if (_disposed || _metadataEmitScheduled) return;
    _metadataEmitScheduled = true;
    scheduleMicrotask(() {
      _metadataEmitScheduled = false;
      _emitMetadataSnapshot();
    });
  }

  void _emitMetadataSnapshot() {
    if (_disposed) return;
    final file = _player.state.file;
    final tags = file.metadata;
    final sourceUri = file.streamPath.isNotEmpty
        ? file.streamPath
        : (file.path.isNotEmpty ? file.path : null);

    final snapshot = TrackMetadataSnapshot(
      sourceUri: sourceUri,
      title: _lookupTag(tags, const ['title', 'icy-title']),
      artist: _lookupTag(tags, const ['artist', 'album_artist', 'albumartist', 'performer']),
      album: _lookupTag(tags, const ['album']),
      artwork: _currentCoverImage,
      fallbackTitle: file.mediaTitle,
    );

    if (snapshot != _lastMetadata) {
      _lastMetadata = snapshot;
      _metadataController.add(snapshot);
    }
  }

  void _handleError(PlayerError error) {
    if (_disposed) return;
    _errorController.add(switch (error) {
      EndFileError(:final message, :final code) => PlaybackError(
        message: message,
        code: code,
        isFatal: true,
        cause: error,
      ),
      NetworkError(:final message, :final givenUp) => PlaybackError(
        message: message,
        isFatal: givenUp,
        cause: error,
      ),
      LogError(:final message) => PlaybackError(message: message, isFatal: false, cause: error),
    });
  }

  void _handleMediaSessionCommand(MediaSessionCommand command) {
    if (_disposed) return;
    switch (command) {
      case MediaSessionCommandNext():
        _mediaCommandController.add(const BackendMediaCommandNext());
      case MediaSessionCommandPrevious():
        _mediaCommandController.add(const BackendMediaCommandPrevious());
      case MediaSessionCommandLike():
        _mediaCommandController.add(const BackendMediaCommandLike());
      case MediaSessionCommandStop():
        _hasLoadedTrack = false;
        _preloadedNextTrack = null;
        _mediaCommandController.add(const BackendMediaCommandStop());
      case MediaSessionCommandSetShuffle():
        // Keep mpv's 2-item playlist unshuffled; PlayQueue owns shuffle order.
        unawaited(_guarded(() => _player.setShuffle(false)));
      case MediaSessionCommandSetRepeatMode():
        // Keep mpv's loop mode aligned with single-track repeat; PlayQueue owns repeat-all.
        unawaited(_guarded(() => _player.setLoop(_loopSingle ? Loop.file : Loop.off)));
      case MediaSessionCommandPlay():
      case MediaSessionCommandPause():
      case MediaSessionCommandPlayPause():
      case MediaSessionCommandSeekTo():
      case MediaSessionCommandSeekBy():
      case MediaSessionCommandSetPlaybackRate():
        // Auto-applied directly to Player by mpv_audio_kit.
        break;
    }
  }

  static Media _toMedia(AudioTrack track) {
    final extras = <String, Object?>{
      if (track.title != null && track.title!.isNotEmpty) 'title': track.title,
      if (track.artist != null && track.artist!.isNotEmpty) 'artist': track.artist,
      if (track.album != null && track.album!.isNotEmpty) 'album': track.album,
    };
    return Media(track.uri, extras: extras.isEmpty ? null : extras);
  }

  static Gapless _toGapless(AudioGaplessMode mode) => switch (mode) {
    AudioGaplessMode.off => Gapless.no,
    AudioGaplessMode.yes => Gapless.yes,
    AudioGaplessMode.weak => Gapless.weak,
  };

  static ReplayGain _toReplayGain(AudioReplayGainMode mode) => switch (mode) {
    AudioReplayGainMode.off => ReplayGain.no,
    AudioReplayGainMode.track => ReplayGain.track,
    AudioReplayGainMode.album => ReplayGain.album,
  };

  static PlaybackStatus _fromMpvPlaybackState(MpvPlaybackState state) => switch (state) {
    MpvPlaybackState.idle => PlaybackStatus.idle,
    MpvPlaybackState.loading => PlaybackStatus.loading,
    MpvPlaybackState.buffering => PlaybackStatus.buffering,
    MpvPlaybackState.playing => PlaybackStatus.playing,
    MpvPlaybackState.paused => PlaybackStatus.paused,
    MpvPlaybackState.completed => PlaybackStatus.completed,
  };

  static String? _lookupTag(Map<String, String> tags, List<String> candidates) {
    if (tags.isEmpty) return null;
    for (final candidate in candidates) {
      final exact = tags[candidate];
      if (exact != null && exact.trim().isNotEmpty) return exact.trim();
    }
    final lowerMap = <String, String>{
      for (final entry in tags.entries) entry.key.toLowerCase(): entry.value,
    };
    for (final candidate in candidates) {
      final value = lowerMap[candidate];
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }
}
