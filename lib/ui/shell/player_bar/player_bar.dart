import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_widgets.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart';
import 'package:nordplayer/ui/shell/player_bar/volume_slider.dart';

class const PlayerBar({super.key}) extends ConsumerWidget {
  static const PlayerBarWidgetBuilder _widgetBuilder = PlayerBarWidgetBuilder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.playerBarLayout.provider);

    return AdaptiveSurface(
      elevation: .mid,
      child: LayoutTreeView(
        root: layoutRoot,
        widgetBuilder: _widgetBuilder.build,
        dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
      ),
    );
  }
}

// ====== Widget Builder ===========================================================================

const AudioTrack _previewPlaceholderTrack = AudioTrack(
  id: 'preview_placeholder',
  uri: 'preview://myself_and_i',
  title: 'Myself & I - Orchestral Version',
  artist: 'TheFatRat',
  album: 'Myself & I - Orchestral Version',
  duration: Duration(minutes: 3, seconds: 23),
  artwork: AssetImage('assets/album_art.jpg'),
);
const Duration _previewPlaceholderPosition = Duration(seconds: 32);
const Duration _previewPlaceholderBuffered = Duration(seconds: 77);

/// Builds layout-managed [PlayerBar] widgets.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so controls cannot alter live
/// playback and sample placeholder metadata is shown when no track is loaded.
class const PlayerBarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = PlayerBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    return switch (widgetType) {
      PlayerBarWidgetType.albumArt => _PlayerBarAlbumArt(previewOnly: previewOnly),
      PlayerBarWidgetType.trackTitle => _wrapFlexibleHorizontal(
        _PlayerBarTrackLabel(
          previewOnly: previewOnly,
          valueKeyOf: (t) => t?.displayTitle,
          builder: (t) => t != null
              ? TrackTitle(title: t.displayTitle)
              : const TrackTitle(title: 'Not Playing', isIdle: true),
        ),
        ctx,
      ),
      PlayerBarWidgetType.trackArtist => _wrapFlexibleHorizontal(
        _PlayerBarTrackLabel(
          previewOnly: previewOnly,
          valueKeyOf: (t) => t?.displayArtist ?? '',
          builder: (t) => t != null && t.displayArtist.isNotEmpty
              ? TrackArtist(artist: t.displayArtist)
              : const SizedBox.shrink(),
        ),
        ctx,
      ),
      PlayerBarWidgetType.trackAlbum => _wrapFlexibleHorizontal(
        _PlayerBarTrackLabel(
          previewOnly: previewOnly,
          valueKeyOf: (t) => t == null ? null : (t.displayAlbum ?? ''),
          builder: (t) => t != null ? TrackAlbum(album: t.displayAlbum) : const SizedBox.shrink(),
        ),
        ctx,
      ),
      PlayerBarWidgetType.favorite => _PlayerBarFavoriteButton(previewOnly: previewOnly),
      PlayerBarWidgetType.shuffle => _PlayerBarShuffleButton(previewOnly: previewOnly),
      PlayerBarWidgetType.previous => _PlayerBarPreviousButton(previewOnly: previewOnly),
      PlayerBarWidgetType.playPause => _PlayerBarPlayPauseButton(previewOnly: previewOnly),
      PlayerBarWidgetType.next => _PlayerBarNextButton(previewOnly: previewOnly),
      PlayerBarWidgetType.repeat => _PlayerBarRepeatButton(previewOnly: previewOnly),
      PlayerBarWidgetType.progressBar =>
        ctx.isHorizontalGroup && item.size != null
            ? _PlayerBarProgressBar(previewOnly: previewOnly)
            : _wrapExpandingHorizontal(
                _PlayerBarProgressBar(previewOnly: previewOnly),
                ctx,
                fallbackWidth: 240.0,
              ),
      PlayerBarWidgetType.volumeSlider => _buildVolumeSlider(
        ctx,
        expandToParentWidth: ctx.isHorizontalGroup && item.size != null,
      ),
    };
  }

  Widget _wrapFlexibleHorizontal(Widget child, LayoutWidgetRenderContext ctx) {
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: child) : child;
  }

  Widget _wrapExpandingHorizontal(
    Widget child,
    LayoutWidgetRenderContext ctx, {
    required double fallbackWidth,
  }) {
    if (ctx.isHorizontalGroup) {
      return ctx.hasBoundedWidth
          ? Expanded(child: child)
          : SizedBox(width: fallbackWidth, child: child);
    }
    return SizedBox(width: ctx.hasBoundedWidth ? double.infinity : fallbackWidth, child: child);
  }

  Widget _buildVolumeSlider(LayoutWidgetRenderContext ctx, {bool expandToParentWidth = false}) {
    if (expandToParentWidth) {
      return _PlayerBarVolumeSlider(previewOnly: previewOnly, expandTrack: true);
    }
    final slider = _PlayerBarVolumeSlider(previewOnly: previewOnly);
    final constrained = ctx.hasBoundedWidth
        ? ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160.0), child: slider)
        : SizedBox(width: 160.0, child: slider);

    return ctx.isHorizontalGroup && ctx.hasBoundedWidth
        ? Flexible(child: constrained)
        : constrained;
  }
}

// ====== Widgets Wiring ===========================================================================

class const _PlayerBarAlbumArt({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) {
        final effectiveTrack = track ?? (previewOnly ? _previewPlaceholderTrack : null);
        return LayoutBuilder(
          builder: (_, constraints) {
            final availableHeight = constraints.maxHeight.isFinite ? constraints.maxHeight : 84.0;
            final size = math.min(
              (availableHeight - 28.0).clamp(36.0, 68.0),
              constraints.biggest.shortestSide,
            );
            return AlbumArt(size: size, image: effectiveTrack?.artwork);
          },
        );
      },
    );
  }
}

class const _PlayerBarTrackLabel({
  required final Widget Function(AudioTrack? track) builder,
  required final Object? Function(AudioTrack? track) valueKeyOf,
  final bool previewOnly = false,
}) extends ConsumerWidget {
  static const Duration _transitionDuration = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) {
        final effective = track ?? (previewOnly ? _previewPlaceholderTrack : null);
        return AnimatedSwitcher(
          duration: _transitionDuration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [...previousChildren, ?currentChild],
          ),
          child: KeyedSubtree(
            key: ValueKey<Object?>(valueKeyOf(effective)),
            child: builder(effective),
          ),
        );
      },
    );
  }
}

class const _PlayerBarFavoriteButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([playback.currentTrack, playback.isCurrentTrackFavorite]),
      builder: (_, _) {
        final hasTrack = playback.currentTrack.value != null;
        return FavoriteButton(
          isFavorite: hasTrack ? playback.isCurrentTrackFavorite.value : previewOnly,
          onPressed: previewOnly
              ? () {}
              : (hasTrack ? () => unawaited(playback.toggleFavorite()) : null),
        );
      },
    );
  }
}

class const _PlayerBarShuffleButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<bool>(
      valueListenable: playback.isShuffle,
      builder: (_, value, _) => ShuffleButton(
        isShuffle: value,
        onPressed: previewOnly ? () {} : () => unawaited(playback.toggleShuffle()),
      ),
    );
  }
}

class const _PlayerBarPreviousButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) => PreviousButton(
        onPressed: previewOnly
            ? () {}
            : (track != null ? () => unawaited(playback.skipPrevious()) : null),
      ),
    );
  }
}

class const _PlayerBarPlayPauseButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([playback.currentTrack, playback.isPlaying]),
      builder: (_, _) {
        final hasTrack = playback.currentTrack.value != null;
        return PlayPauseButton(
          isPlaying: hasTrack && playback.isPlaying.value,
          onPressed: previewOnly
              ? () {}
              : (hasTrack ? () => unawaited(playback.togglePlayPause()) : null),
        );
      },
    );
  }
}

class const _PlayerBarNextButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) => NextButton(
        onPressed: previewOnly
            ? () {}
            : (track != null ? () => unawaited(playback.skipNext()) : null),
      ),
    );
  }
}

class const _PlayerBarRepeatButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<PlaybackRepeatMode>(
      valueListenable: playback.repeatMode,
      builder: (_, mode, _) => RepeatButton(
        mode: mode,
        onPressed: previewOnly ? () {} : () => unawaited(playback.cycleRepeatMode()),
      ),
    );
  }
}

class const _PlayerBarProgressBar({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);
    final timeLabelEntry = ref.watch(appConfigProvider).audio.timeLabelType;
    final timeLabelType = ref.watch(timeLabelEntry.provider);

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          playback.currentTrack,
          playback.position,
          playback.duration,
          playback.buffered,
        ]),
        builder: (_, _) {
          final track = playback.currentTrack.value;
          if (track == null && previewOnly) {
            return ProgressBar(
              progress: _previewPlaceholderPosition,
              total: _previewPlaceholderTrack.duration ?? Duration.zero,
              buffered: _previewPlaceholderBuffered,
              timeLabelType: timeLabelType,
              onSeek: (_) {},
              onRightTimeLabelTap: () {},
            );
          }

          final engineDuration = playback.duration.value;
          final total = track == null
              ? Duration.zero
              : (engineDuration > Duration.zero
                    ? engineDuration
                    : (track.duration ?? Duration.zero));

          return ProgressBar(
            progress: track != null ? playback.position.value : Duration.zero,
            total: total,
            buffered: track != null ? playback.buffered.value : Duration.zero,
            timeLabelType: timeLabelType,
            onSeek: previewOnly
                ? (_) {}
                : (track != null ? (pos) => unawaited(playback.seek(pos)) : null),
            onRightTimeLabelTap: previewOnly
                ? () {}
                : () {
                    timeLabelEntry.value = timeLabelEntry.value == TimeLabelType.totalTime
                        ? TimeLabelType.remainingTime
                        : TimeLabelType.totalTime;
                  },
          );
        },
      ),
    );
  }
}

class const _PlayerBarVolumeSlider({final bool previewOnly = false, final bool expandTrack = false})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([playback.volume, playback.isMuted]),
      builder: (_, _) => VolumeSlider(
        volume: playback.volume.value,
        isMuted: playback.isMuted.value,
        expandSlider: expandTrack,
        onChanged: previewOnly ? (_) {} : (value) => unawaited(playback.setVolume(value)),
        onMute: previewOnly ? () {} : () => unawaited(playback.toggleMute()),
      ),
    );
  }
}
