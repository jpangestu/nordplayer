import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart';
import 'package:nordplayer/ui/shell/player_bar/volume_slider.dart';

/// Track metadata rendered by player bar components.
typedef PlayerBarTrack = ({
  String title,
  String artist,
  String? album,
  Duration duration,
  ImageProvider? albumArt,
});

/// Playback repeat mode for the player bar.
enum PlaybackRepeatMode { off, all, one }

/// Reactive playback state and actions consumed by [PlayerBarWidgetBuilder].
abstract interface class PlayerBarController {
  ValueListenable<int> get trackIndex;
  PlayerBarTrack get currentTrack;
  ValueListenable<Duration> get progress;
  Duration get buffered;
  ValueListenable<bool> get isPlaying;
  ValueListenable<bool> get isShuffle;
  ValueListenable<PlaybackRepeatMode> get repeatMode;
  ValueListenable<TimeLabelType> get timeLabelType;
  ValueListenable<Set<int>> get favoriteTracks;
  ValueListenable<double> get volume;
  ValueListenable<bool> get isMuted;

  VoidCallback? get onAlbumArtTap;
  VoidCallback? get onTitleTap;
  VoidCallback? get onArtistTap;
  VoidCallback? get onAlbumTap;

  void toggleFavorite();
  void toggleShuffle();
  void skipPrevious();
  void togglePlayPause();
  void skipNext();
  void cycleRepeatMode();
  void seek(Duration position);
  void toggleTimeLabelType();
  void setVolume(double value);
  void toggleMute();
}

// ====== Widget Builder ===========================================================================

/// Builds layout-managed [PlayerBar] components bound to a [PlayerBarController].
class PlayerBarWidgetBuilder(final PlayerBarController controller) {
  late final Listenable _favoriteListenable = Listenable.merge([
    controller.trackIndex,
    controller.favoriteTracks,
  ]);
  late final Listenable _progressListenable = Listenable.merge([
    controller.trackIndex,
    controller.progress,
    controller.timeLabelType,
  ]);
  late final Listenable _volumeListenable = Listenable.merge([
    controller.volume,
    controller.isMuted,
  ]);

  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = PlayerBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    return switch (widgetType) {
      PlayerBarWidgetType.albumArt => _buildAlbumArt(),
      PlayerBarWidgetType.trackTitle => _buildTrackLabel(
        ctx,
        (t) => TrackTitle(title: t.title, onTap: controller.onTitleTap),
      ),
      PlayerBarWidgetType.trackArtist => _buildTrackLabel(
        ctx,
        (t) => TrackArtist(artist: t.artist, onTap: controller.onArtistTap),
      ),
      PlayerBarWidgetType.trackAlbum => _buildTrackLabel(
        ctx,
        (t) => TrackAlbum(album: t.album, onTap: controller.onAlbumTap),
      ),
      PlayerBarWidgetType.favorite => _buildFavoriteButton(),
      PlayerBarWidgetType.shuffle => _buildShuffleButton(),
      PlayerBarWidgetType.previous => PreviousButton(onPressed: controller.skipPrevious),
      PlayerBarWidgetType.playPause => _buildPlayPauseButton(),
      PlayerBarWidgetType.next => NextButton(onPressed: controller.skipNext),
      PlayerBarWidgetType.repeat => _buildRepeatButton(),
      PlayerBarWidgetType.progressBar => _buildProgressBar(ctx),
      PlayerBarWidgetType.volumeSlider => _buildVolumeSlider(ctx),
    };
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

  Widget _buildAlbumArt() {
    return ValueListenableBuilder<int>(
      valueListenable: controller.trackIndex,
      builder: (_, _, _) {
        final albumArt = controller.currentTrack.albumArt;
        return LayoutBuilder(
          builder: (_, constraints) {
            final availableHeight = constraints.maxHeight.isFinite ? constraints.maxHeight : 84.0;
            final size = math.min(
              (availableHeight - 28.0).clamp(36.0, 68.0),
              constraints.biggest.shortestSide,
            );
            return AlbumArt(size: size, image: albumArt, onTap: controller.onAlbumArtTap);
          },
        );
      },
    );
  }

  Widget _buildTrackLabel(
    LayoutWidgetRenderContext ctx,
    Widget Function(PlayerBarTrack track) builder,
  ) {
    final label = ValueListenableBuilder<int>(
      valueListenable: controller.trackIndex,
      builder: (_, _, _) => builder(controller.currentTrack),
    );
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: label) : label;
  }

  Widget _buildFavoriteButton() {
    return ListenableBuilder(
      listenable: _favoriteListenable,
      builder: (_, _) => FavoriteButton(
        isFavorite: controller.favoriteTracks.value.contains(controller.trackIndex.value),
        onPressed: controller.toggleFavorite,
      ),
    );
  }

  Widget _buildShuffleButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: controller.isShuffle,
      builder: (_, value, _) =>
          ShuffleButton(isShuffle: value, onPressed: controller.toggleShuffle),
    );
  }

  Widget _buildPlayPauseButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: controller.isPlaying,
      builder: (_, value, _) =>
          PlayPauseButton(isPlaying: value, onPressed: controller.togglePlayPause),
    );
  }

  Widget _buildRepeatButton() {
    return ValueListenableBuilder<PlaybackRepeatMode>(
      valueListenable: controller.repeatMode,
      builder: (_, mode, _) => RepeatButton(mode: mode, onPressed: controller.cycleRepeatMode),
    );
  }

  Widget _buildProgressBar(LayoutWidgetRenderContext ctx) {
    final bar = ListenableBuilder(
      listenable: _progressListenable,
      builder: (_, _) => ProgressBar(
        progress: controller.progress.value,
        total: controller.currentTrack.duration,
        buffered: controller.buffered,
        timeLabelType: controller.timeLabelType.value,
        onSeek: controller.seek,
        onRightTimeLabelTap: controller.toggleTimeLabelType,
      ),
    );

    return _wrapExpandingHorizontal(bar, ctx, fallbackWidth: 240.0);
  }

  Widget _buildVolumeSlider(LayoutWidgetRenderContext ctx) {
    final slider = ListenableBuilder(
      listenable: _volumeListenable,
      builder: (_, _) => VolumeSlider(
        volume: controller.volume.value,
        isMuted: controller.isMuted.value,
        onChanged: controller.setVolume,
        onMute: controller.toggleMute,
      ),
    );

    final constrained = ctx.hasBoundedWidth
        ? ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160.0), child: slider)
        : SizedBox(width: 160.0, child: slider);

    return ctx.isHorizontalGroup && ctx.hasBoundedWidth
        ? Flexible(child: constrained)
        : constrained;
  }
}

// ====== Track Components =========================================================================

/// Square album artwork with fallback music icon placeholder.
class const AlbumArt({
  super.key,
  final double size = 56.0,
  final ImageProvider? image,
  final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    Widget placeholder() => ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          LucideIcons.music,
          size: (size * 0.42).clamp(16.0, 26.0),
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );

    final content = SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant)),
        child: ClipRect(
          child: image != null
              ? Image(
                  image: image!,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => placeholder(),
                )
              : placeholder(),
        ),
      ),
    );

    if (onTap == null) return content;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: content),
    );
  }
}

/// Interactive single-line track title label.
class const TrackTitle({super.key, required final String title, final VoidCallback? onTap})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return _InteractiveLabel(
      text: title,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurface,
        height: 1.25,
      ),
      onTap: onTap,
    );
  }
}

/// Interactive single-line track artist label.
class const TrackArtist({super.key, required final String artist, final VoidCallback? onTap})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return _InteractiveLabel(
      text: artist,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        height: 1.25,
      ),
      onTap: onTap,
    );
  }
}

/// Interactive single-line track album label.
class const TrackAlbum({super.key, final String? album, final VoidCallback? onTap})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasAlbum = album != null && album!.isNotEmpty;
    final theme = Theme.of(context);

    return _InteractiveLabel(
      text: hasAlbum ? album! : 'Unknown Album',
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
        height: 1.2,
      ),
      onTap: hasAlbum ? onTap : null,
    );
  }
}

class const _InteractiveLabel({
  required final String text,
  final TextStyle? style,
  final VoidCallback? onTap,
}) extends StatefulWidget {
  @override
  State<_InteractiveLabel> createState() => _InteractiveLabelState();
}

class _InteractiveLabelState extends State<_InteractiveLabel> {
  bool _isHovered = false;

  @override
  void didUpdateWidget(_InteractiveLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _isHovered) {
      _isHovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = _isHovered && widget.onTap != null
        ? widget.style?.copyWith(
            decoration: TextDecoration.underline,
            decorationColor: widget.style?.color,
          )
        : widget.style;

    final label = Text(widget.text, maxLines: 1, overflow: .ellipsis, style: effectiveStyle);

    if (widget.onTap == null) return label;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(onTap: widget.onTap, child: label),
    );
  }
}

// ====== Buttons ==================================================================================

/// Heart button that toggles whether the current track is favorited.
class const FavoriteButton({
  super.key,
  required final bool isFavorite,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: onPressed,
      icon: Icon(
        LucideIcons.heart,
        size: 16,
        color: isFavorite ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
      padding: const .all(4),
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      style: const ButtonStyle(tapTargetSize: .shrinkWrap),
    );
  }
}

/// Shuffle toggle button.
class const ShuffleButton({
  super.key,
  required final bool isShuffle,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: onPressed,
      icon: Icon(LucideIcons.shuffle, color: isShuffle ? colorScheme.primary : null),
      iconSize: 17,
      tooltip: isShuffle ? 'Shuffle: On' : 'Shuffle: Off',
      visualDensity: .compact,
    );
  }
}

/// Skip to previous track button.
class const PreviousButton({super.key, required final VoidCallback? onPressed})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: const Icon(LucideIcons.skipBack),
      iconSize: 18,
      tooltip: 'Previous',
      visualDensity: .compact,
    );
  }
}

/// Play / Pause toggle button.
class const PlayPauseButton({
  super.key,
  required final bool isPlaying,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(isPlaying ? LucideIcons.pause : LucideIcons.play),
      iconSize: 24,
      tooltip: isPlaying ? 'Pause' : 'Play',
      visualDensity: .compact,
    );
  }
}

/// Skip to next track button.
class const NextButton({super.key, required final VoidCallback? onPressed})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: const Icon(LucideIcons.skipForward),
      iconSize: 18,
      tooltip: 'Next',
      visualDensity: .compact,
    );
  }
}

/// Repeat mode cycle button (Off -> All -> One).
class const RepeatButton({
  super.key,
  required final PlaybackRepeatMode mode,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = mode == PlaybackRepeatMode.one ? LucideIcons.repeat1 : LucideIcons.repeat;
    final tooltip = switch (mode) {
      PlaybackRepeatMode.off => 'Repeat: Off',
      PlaybackRepeatMode.all => 'Repeat: All',
      PlaybackRepeatMode.one => 'Repeat: One',
    };

    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, color: mode != PlaybackRepeatMode.off ? colorScheme.primary : null),
      iconSize: 17,
      tooltip: tooltip,
      visualDensity: .compact,
    );
  }
}
