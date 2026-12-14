import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/painting.dart' show ImageProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio_models.dart';
import 'package:nordplayer/core/audio/backends/mpv_audio_backend.dart';
import 'package:nordplayer/core/audio/playback_controller.dart';

/// Concrete [AudioBackend] provider. Swap here to change the playback backend globally or in tests.
final Provider<AudioBackend> audioBackendProvider = Provider<AudioBackend>((ref) {
  final initialVolume = ref.read(appConfigProvider).audio.volume.value.clamp(0.0, 100.0);
  return MpvAudioBackend(initialVolume: initialVolume);
});

/// Singleton [PlaybackController] coordinating [PlayQueue], [AudioBackend], and [AppConfig.audio].
final Provider<PlaybackController> playbackControllerProvider = Provider<PlaybackController>((ref) {
  final backend = ref.watch(audioBackendProvider);
  final audioConfig = ref.read(appConfigProvider).audio;
  final controller = PlaybackController(backend: backend, config: audioConfig);

  unawaited(controller.initialize());
  ref.onDispose(() => unawaited(controller.dispose()));
  return controller;
});

/// Bridges a [ValueListenable] into a low-frequency Riverpod [Provider].
Provider<T> _valueListenableProvider<T>(ValueListenable<T> Function(PlaybackController) select) {
  return Provider<T>((ref) {
    final controller = ref.watch(playbackControllerProvider);
    final listenable = select(controller);
    void listener() => ref.invalidateSelf();
    listenable.addListener(listener);
    ref.onDispose(() => listenable.removeListener(listener));
    return listenable.value;
  });
}

// ====== Low-Frequency Reactive Playback Providers ================================================

/// Currently active track (with layered caller → backend tags → filename metadata), or `null`.
final Provider<AudioTrack?> currentTrackProvider = _valueListenableProvider<AudioTrack?>(
  (c) => c.currentTrack,
);

/// Album artwork of the currently active track, or `null`.
///
/// Watched by [WindowBackdrop] so blurred artwork never re-rasterizes on playback position ticks.
final Provider<ImageProvider?> currentAlbumArtProvider = Provider<ImageProvider?>((ref) {
  return ref.watch(currentTrackProvider.select((track) => track?.artwork));
});

/// Stable user-intent-to-play state (suitable for play/pause indicators).
final Provider<bool> isPlayingProvider = _valueListenableProvider<bool>((c) => c.isPlaying);

/// Aggregate playback lifecycle status.
final Provider<PlaybackStatus> playbackStatusProvider = _valueListenableProvider<PlaybackStatus>(
  (c) => c.status,
);

/// Active playback queue snapshot.
final Provider<PlaybackQueueSnapshot> playbackQueueProvider =
    _valueListenableProvider<PlaybackQueueSnapshot>((c) => c.queue);

/// Available audio output devices reported by the backend.
final Provider<List<AudioDeviceInfo>> audioDevicesProvider =
    _valueListenableProvider<List<AudioDeviceInfo>>((c) => c.audioDevices);

/// Most recent playback error, if any.
final Provider<PlaybackError?> playbackErrorProvider = _valueListenableProvider<PlaybackError?>(
  (c) => c.lastError,
);
