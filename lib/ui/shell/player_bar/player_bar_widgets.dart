import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart';
import 'package:nordplayer/ui/shell/player_bar/volume_slider.dart';

// ====== Wired Playback Widgets ===================================================================

/// Sample track shown in preview mode (e.g. Layout Editor) when no live track is loaded.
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

/// Reactive [AlbumArt] wired to [PlaybackController.currentTrack].
class const WiredAlbumArt({
  super.key,
  final bool previewOnly = false,
  final double cornerRadius = 0.0,
  final int? decodeMaxExtent = 192,
  final bool showShadow = false,
  final double minSize = 36.0,
  final double? maxSize = 68.0,
  final double verticalInset = 28.0,
  final VoidCallback? onTap,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) {
        final effectiveTrack = track ?? (previewOnly ? _previewPlaceholderTrack : null);
        return LayoutBuilder(
          builder: (_, constraints) {
            final availH = constraints.maxHeight.isFinite
                ? math.max(0.0, constraints.maxHeight - verticalInset)
                : double.infinity;
            final available = math.min(constraints.maxWidth, availH);
            final resolved = available.isFinite ? available : (maxSize ?? minSize);
            final size = maxSize != null
                ? resolved.clamp(minSize, maxSize!)
                : math.max(minSize, resolved);
            return AlbumArt(
              size: size,
              image: effectiveTrack?.artwork,
              cornerRadius: cornerRadius,
              decodeMaxExtent:
                  decodeMaxExtent ?? (size <= 192 ? 192 : (size <= 512 ? 512 : 768)),
              showShadow: showShadow,
              onTap: onTap,
            );
          },
        );
      },
    );
  }
}

/// Reactive [TrackTitle] wired to [PlaybackController.currentTrack].
class const WiredTrackTitle({
  super.key,
  final bool previewOnly = false,
  final TextStyle? style,
  final TextAlign? textAlign,
  final String idleTitle = 'Not Playing',
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _WiredTrackLabel(
      previewOnly: previewOnly,
      textAlign: textAlign,
      valueKeyOf: (t) => t?.displayTitle,
      builder: (t) => t != null
          ? TrackTitle(title: t.displayTitle, style: style, textAlign: textAlign)
          : TrackTitle(title: idleTitle, isIdle: true, style: style, textAlign: textAlign),
    );
  }
}

/// Reactive [TrackArtist] wired to [PlaybackController.currentTrack].
class const WiredTrackArtist({
  super.key,
  final bool previewOnly = false,
  final TextStyle? style,
  final TextAlign? textAlign,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _WiredTrackLabel(
      previewOnly: previewOnly,
      textAlign: textAlign,
      valueKeyOf: (t) => t?.displayArtist ?? '',
      builder: (t) => t != null && t.displayArtist.isNotEmpty
          ? TrackArtist(artist: t.displayArtist, style: style, textAlign: textAlign)
          : const SizedBox.shrink(),
    );
  }
}

/// Reactive [TrackAlbum] wired to [PlaybackController.currentTrack].
class const WiredTrackAlbum({
  super.key,
  final bool previewOnly = false,
  final TextStyle? style,
  final TextAlign? textAlign,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _WiredTrackLabel(
      previewOnly: previewOnly,
      textAlign: textAlign,
      valueKeyOf: (t) => t == null ? null : (t.displayAlbum ?? ''),
      builder: (t) => t != null
          ? TrackAlbum(album: t.displayAlbum, style: style, textAlign: textAlign)
          : const SizedBox.shrink(),
    );
  }
}

class const _WiredTrackLabel({
  required final Widget Function(AudioTrack? track) builder,
  required final Object? Function(AudioTrack? track) valueKeyOf,
  final bool previewOnly = false,
  final TextAlign? textAlign,
}) extends ConsumerWidget {
  static const Duration _transitionDuration = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);
    final alignment = switch (textAlign) {
      TextAlign.center => AlignmentDirectional.center,
      TextAlign.right || TextAlign.end => AlignmentDirectional.centerEnd,
      _ => AlignmentDirectional.centerStart,
    };

    return ValueListenableBuilder<AudioTrack?>(
      valueListenable: playback.currentTrack,
      builder: (_, track, _) {
        final effective = track ?? (previewOnly ? _previewPlaceholderTrack : null);
        return AnimatedSwitcher(
          duration: _transitionDuration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (currentChild, previousChildren) =>
              Stack(alignment: alignment, children: [...previousChildren, ?currentChild]),
          child: KeyedSubtree(
            key: ValueKey<Object?>(valueKeyOf(effective)),
            child: builder(effective),
          ),
        );
      },
    );
  }
}

/// Reactive [FavoriteButton] wired to [PlaybackController].
class const WiredFavoriteButton({super.key, final bool previewOnly = false})
    extends ConsumerWidget {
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

/// Reactive [ShuffleButton] wired to [PlaybackController].
class const WiredShuffleButton({super.key, final bool previewOnly = false}) extends ConsumerWidget {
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

/// Reactive [PreviousButton] wired to [PlaybackController].
class const WiredPreviousButton({super.key, final bool previewOnly = false})
    extends ConsumerWidget {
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

/// Reactive [PlayPauseButton] wired to [PlaybackController].
class const WiredPlayPauseButton({super.key, final bool previewOnly = false})
    extends ConsumerWidget {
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

/// Reactive [NextButton] wired to [PlaybackController].
class const WiredNextButton({super.key, final bool previewOnly = false}) extends ConsumerWidget {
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

/// Reactive [RepeatButton] wired to [PlaybackController].
class const WiredRepeatButton({super.key, final bool previewOnly = false}) extends ConsumerWidget {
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

/// Reactive [ProgressBar] wired to [PlaybackController] and [AudioConfig.timeLabelType].
class const WiredProgressBar({super.key, final bool previewOnly = false}) extends ConsumerWidget {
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

/// Reactive [VolumeSlider] wired to [PlaybackController].
class const WiredVolumeSlider({
  super.key,
  final bool previewOnly = false,
  final bool expandTrack = false,
}) extends ConsumerWidget {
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

/// Reactive [HoverVolumeButton] wired to [PlaybackController].
class const WiredHoverVolumeButton({super.key, final bool previewOnly = false})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackControllerProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([playback.volume, playback.isMuted]),
      builder: (_, _) => HoverVolumeButton(
        volume: playback.volume.value,
        isMuted: playback.isMuted.value,
        onChanged: previewOnly ? (_) {} : (value) => unawaited(playback.setVolume(value)),
        onMute: previewOnly ? () {} : () => unawaited(playback.toggleMute()),
      ),
    );
  }
}

// ====== Track Widgets ============================================================================

/// Square album artwork with fallback music icon placeholder and smooth decode-first crossfade.
class const AlbumArt({
  super.key,
  final double size = 56.0,
  final ImageProvider? image,
  final VoidCallback? onTap,
  final double cornerRadius = 0.0,
  final int decodeMaxExtent = 192,
  final bool showShadow = false,
}) extends StatefulWidget {
  @override
  State<AlbumArt> createState() => _AlbumArtState();
}

class _AlbumArtState extends State<AlbumArt> with SingleTickerProviderStateMixin {
  static const Duration _transitionDuration = Duration(milliseconds: 220);

  ImageInfo? _currentInfo;
  ImageInfo? _outgoingInfo;
  bool _isCrossfading = false;
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;

  late final AnimationController _fadeController;
  late final CurvedAnimation _fadeOpacity;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(vsync: this, duration: _transitionDuration, value: 1.0)
      ..addStatusListener(_handleFadeStatus);
    _fadeOpacity = CurvedAnimation(parent: _fadeController, curve: Curves.easeOutCubic);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncImage(widget.image, inBuildPhase: true);
  }

  @override
  void didUpdateWidget(AlbumArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image || oldWidget.decodeMaxExtent != widget.decodeMaxExtent) {
      _syncImage(widget.image);
    }
  }

  @override
  void dispose() {
    _fadeOpacity.dispose();
    _fadeController
      ..removeStatusListener(_handleFadeStatus)
      ..dispose();
    _detachStream();
    _outgoingInfo?.dispose();
    _outgoingInfo = null;
    _currentInfo?.dispose();
    _currentInfo = null;
    super.dispose();
  }

  void _handleFadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_isCrossfading) return;
    _outgoingInfo?.dispose();
    _outgoingInfo = null;
    _isCrossfading = false;
    if (mounted) setState(() {});
  }

  void _syncImage(ImageProvider? provider, {bool inBuildPhase = false}) {
    if (provider == null) {
      _detachStream();
      if (_currentInfo != null) {
        _transitionTo(null, animate: !inBuildPhase, updateState: !inBuildPhase);
      }
      return;
    }

    final resized = ResizeImage(
      provider,
      width: widget.decodeMaxExtent,
      height: widget.decodeMaxExtent,
      policy: ResizeImagePolicy.fit,
    );
    final newStream = resized.resolve(createLocalImageConfiguration(context));
    if (newStream.key == _imageStream?.key) return;

    _detachStream();
    var isResolvingSync = true;
    _imageStream = newStream;
    _streamListener = ImageStreamListener(
      (info, synchronousCall) {
        if (!mounted) {
          info.dispose();
          return;
        }
        final canAnimate = !inBuildPhase || !synchronousCall;
        _transitionTo(info, animate: canAnimate, updateState: canAnimate);
      },
      onError: (_, _) {
        if (!mounted) return;
        if (_currentInfo != null) {
          final canUpdateState = !(inBuildPhase && isResolvingSync);
          _transitionTo(null, animate: canUpdateState, updateState: canUpdateState);
        }
      },
    );
    _imageStream!.addListener(_streamListener!);
    isResolvingSync = false;
  }

  void _transitionTo(ImageInfo? nextInfo, {required bool animate, required bool updateState}) {
    if (!animate) {
      _fadeController.value = 1.0;
      _isCrossfading = false;
      _outgoingInfo?.dispose();
      _outgoingInfo = null;
      final previous = _currentInfo;
      _currentInfo = nextInfo;
      previous?.dispose();
      if (updateState && mounted) setState(() {});
      return;
    }

    if (_currentInfo == null && nextInfo == null) return;

    _outgoingInfo?.dispose();
    _outgoingInfo = _currentInfo;
    _currentInfo = nextInfo;
    _isCrossfading = true;
    _fadeController.forward(from: 0.0);
    if (updateState && mounted) setState(() {});
  }

  void _detachStream() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
  }

  Widget _buildLayer(ImageInfo? info, ColorScheme colorScheme) {
    final image = info?.image;
    if (image != null) {
      return RawImage(
        image: image,
        scale: info!.scale,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    }
    final iconSize = widget.size > 100
        ? (widget.size * 0.34).clamp(16.0, 72.0)
        : (widget.size * 0.42).clamp(16.0, 26.0);
    return ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(LucideIcons.music, size: iconSize, color: colorScheme.onSurfaceVariant),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final currentLayer = _buildLayer(_currentInfo, colorScheme);
    final hasRounding = widget.cornerRadius > 0.0;
    final borderRadius = hasRounding ? BorderRadius.circular(widget.cornerRadius) : null;

    final imageStack = _isCrossfading
        ? Stack(
            fit: StackFit.expand,
            children: [
              _buildLayer(_outgoingInfo, colorScheme),
              FadeTransition(opacity: _fadeOpacity, child: currentLayer),
            ],
          )
        : currentLayer;

    final content = SizedBox(
      width: widget.size,
      height: widget.size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: widget.showShadow
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ]
              : null,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: hasRounding
              ? ClipRRect(borderRadius: borderRadius!, child: imageStack)
              : ClipRect(child: imageStack),
        ),
      ),
    );

    if (widget.onTap == null) return content;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: widget.onTap, child: content),
    );
  }
}

/// Interactive single-line track title label.
class const TrackTitle({
  super.key,
  required final String title,
  final bool isIdle = false,
  final VoidCallback? onTap,
  final TextStyle? style,
  final TextAlign? textAlign,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isIdle
        ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72)
        : theme.colorScheme.onSurface;
    final baseStyle = style ?? theme.textTheme.bodyMedium;

    return _InteractiveLabel(
      text: title,
      textAlign: textAlign,
      style: baseStyle?.copyWith(
        fontWeight: baseStyle.fontWeight ?? (isIdle ? FontWeight.w500 : FontWeight.w600),
        color: color,
        height: baseStyle.height ?? 1.25,
      ),
      onTap: onTap,
    );
  }
}

/// Interactive single-line track artist label.
class const TrackArtist({
  super.key,
  required final String artist,
  final VoidCallback? onTap,
  final TextStyle? style,
  final TextAlign? textAlign,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.bodySmall;

    return _InteractiveLabel(
      text: artist,
      textAlign: textAlign,
      style: baseStyle?.copyWith(
        color: baseStyle.color ?? theme.colorScheme.onSurfaceVariant,
        height: baseStyle.height ?? 1.25,
      ),
      onTap: onTap,
    );
  }
}

/// Interactive single-line track album label.
class const TrackAlbum({
  super.key,
  final String? album,
  final VoidCallback? onTap,
  final TextStyle? style,
  final TextAlign? textAlign,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasAlbum = album != null && album!.isNotEmpty;
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.labelSmall;

    return _InteractiveLabel(
      text: hasAlbum ? album! : 'Unknown Album',
      textAlign: textAlign,
      style: baseStyle?.copyWith(
        color: baseStyle.color ?? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
        height: baseStyle.height ?? 1.2,
      ),
      onTap: hasAlbum ? onTap : null,
    );
  }
}

class const _InteractiveLabel({
  required final String text,
  final TextStyle? style,
  final TextAlign? textAlign,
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

    final label = Text(
      widget.text,
      maxLines: 1,
      overflow: .ellipsis,
      textAlign: widget.textAlign,
      style: effectiveStyle,
    );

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

/// Button that opens or closes the full-window Now Playing view.
class const NowPlayingToggleButton({
  super.key,
  final bool isExpanded = false,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(isExpanded ? LucideIcons.minimize : LucideIcons.maximize),
      iconSize: 17,
      tooltip: isExpanded ? 'Close Now Playing' : 'Open Now Playing',
      visualDensity: .compact,
    );
  }
}
