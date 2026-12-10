import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_widgets.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart' show TimeLabelType;

final playerBarControllerProvider = Provider<PlayerBarController>((ref) {
  final controller = _DummyPlayerBarController();
  ref.onDispose(controller.dispose);
  return controller;
});

final playerBarWidgetBuilderProvider = Provider<PlayerBarWidgetBuilder>((ref) {
  return PlayerBarWidgetBuilder(ref.watch(playerBarControllerProvider));
});

class const PlayerBar({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.playerBarLayout.provider);
    final widgetBuilder = ref.watch(playerBarWidgetBuilderProvider);

    return AdaptiveSurface(
      elevation: .mid,
      child: LayoutTreeView(
        root: layoutRoot,
        widgetBuilder: widgetBuilder.build,
        dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
      ),
    );
  }
}

// ====== Dummy Stuff ==============================================================================

class _DummyPlayerBarController implements PlayerBarController {
  static const _tickInterval = Duration(milliseconds: 200);

  Timer? _timer;
  double _lastNonZeroVolume = 75.0;

  @override
  final ValueNotifier<int> trackIndex = ValueNotifier<int>(0);
  @override
  final ValueNotifier<Duration> progress = ValueNotifier<Duration>(const Duration(seconds: 32));
  @override
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<bool> isShuffle = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<PlaybackRepeatMode> repeatMode = ValueNotifier<PlaybackRepeatMode>(
    PlaybackRepeatMode.off,
  );
  @override
  final ValueNotifier<TimeLabelType> timeLabelType = ValueNotifier<TimeLabelType>(
    TimeLabelType.totalTime,
  );
  @override
  final ValueNotifier<Set<int>> favoriteTracks = ValueNotifier<Set<int>>(const {0});
  @override
  final ValueNotifier<double> volume = ValueNotifier<double>(75.0);
  @override
  final ValueNotifier<bool> isMuted = ValueNotifier<bool>(false);

  @override
  PlayerBarTrack get currentTrack => _dummyTracks[trackIndex.value];

  @override
  Duration get buffered {
    final target = progress.value + const Duration(seconds: 45);
    return target > currentTrack.duration ? currentTrack.duration : target;
  }

  @override
  VoidCallback? get onAlbumArtTap => () {};
  @override
  VoidCallback? get onTitleTap => () {};
  @override
  VoidCallback? get onArtistTap => () {};
  @override
  VoidCallback? get onAlbumTap => () {};

  @override
  void toggleShuffle() => isShuffle.value = !isShuffle.value;

  @override
  void togglePlayPause() {
    if (!isPlaying.value && progress.value >= currentTrack.duration) {
      progress.value = Duration.zero;
    }
    isPlaying.value = !isPlaying.value;
    _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    if (!isPlaying.value) return;

    _timer = Timer.periodic(_tickInterval, (_) {
      final next = progress.value + _tickInterval;
      if (next >= currentTrack.duration) {
        _handleTrackEnded();
      } else {
        progress.value = next;
      }
    });
  }

  void _handleTrackEnded() {
    switch (repeatMode.value) {
      case PlaybackRepeatMode.one:
        progress.value = Duration.zero;
      case PlaybackRepeatMode.all:
        trackIndex.value = (trackIndex.value + 1) % _dummyTracks.length;
        progress.value = Duration.zero;
      case PlaybackRepeatMode.off:
        if (trackIndex.value < _dummyTracks.length - 1) {
          trackIndex.value = trackIndex.value + 1;
          progress.value = Duration.zero;
        } else {
          progress.value = currentTrack.duration;
          isPlaying.value = false;
          _timer?.cancel();
        }
    }
  }

  @override
  void skipPrevious() {
    if (progress.value > const Duration(seconds: 3)) {
      progress.value = Duration.zero;
    } else {
      trackIndex.value = (trackIndex.value - 1 + _dummyTracks.length) % _dummyTracks.length;
      progress.value = Duration.zero;
    }
  }

  @override
  void skipNext() {
    trackIndex.value = (trackIndex.value + 1) % _dummyTracks.length;
    progress.value = Duration.zero;
  }

  @override
  void cycleRepeatMode() {
    repeatMode.value = switch (repeatMode.value) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
  }

  @override
  void toggleFavorite() {
    final next = Set<int>.of(favoriteTracks.value);
    if (!next.add(trackIndex.value)) {
      next.remove(trackIndex.value);
    }
    favoriteTracks.value = next;
  }

  @override
  void seek(Duration position) => progress.value = position;

  @override
  void toggleTimeLabelType() {
    timeLabelType.value = timeLabelType.value == TimeLabelType.totalTime
        ? TimeLabelType.remainingTime
        : TimeLabelType.totalTime;
  }

  @override
  void setVolume(double value) {
    volume.value = value;
    if (value > 0) {
      _lastNonZeroVolume = value;
      isMuted.value = false;
    } else {
      isMuted.value = true;
    }
  }

  @override
  void toggleMute() {
    if (isMuted.value) {
      isMuted.value = false;
      if (volume.value <= 0) {
        volume.value = _lastNonZeroVolume > 0 ? _lastNonZeroVolume : 50.0;
      }
    } else {
      if (volume.value > 0) {
        _lastNonZeroVolume = volume.value;
      }
      isMuted.value = true;
    }
  }

  void dispose() {
    _timer?.cancel();
    trackIndex.dispose();
    progress.dispose();
    isPlaying.dispose();
    isShuffle.dispose();
    repeatMode.dispose();
    timeLabelType.dispose();
    favoriteTracks.dispose();
    volume.dispose();
    isMuted.dispose();
  }
}

const _dummyTracks = <PlayerBarTrack>[
  (
    title: 'Fjord Drift',
    artist: 'Nordic Signals',
    album: 'Polar Night Sessions',
    duration: Duration(minutes: 4, seconds: 16),
    albumArt: AssetImage('assets/album_art.jpg'),
  ),
  (
    title: 'Midnight Aurora',
    artist: 'Polar Echoes',
    album: 'Frostline',
    duration: Duration(minutes: 3, seconds: 42),
    albumArt: null,
  ),
  (
    title: 'Long Winter Set (Live at Tromsø)',
    artist: 'Arctic Ambient',
    album: 'Northern Transmissions',
    duration: Duration(hours: 1, minutes: 4, seconds: 18),
    albumArt: AssetImage('assets/album_art.jpg'),
  ),
];
