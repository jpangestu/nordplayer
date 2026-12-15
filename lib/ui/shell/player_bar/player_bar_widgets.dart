import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart' show PlaybackRepeatMode;

// ====== Track Widgets ============================================================================

/// Square album artwork with fallback music icon placeholder and smooth decode-first crossfade.
class const AlbumArt({
  super.key,
  final double size = 56.0,
  final ImageProvider? image,
  final VoidCallback? onTap,
}) extends StatefulWidget {
  @override
  State<AlbumArt> createState() => _AlbumArtState();
}

class _AlbumArtState extends State<AlbumArt> with SingleTickerProviderStateMixin {
  static const Duration _transitionDuration = Duration(milliseconds: 220);
  // Fixed decode bucket keeps 56–68px thumbnails sharp up to ~3x DPI (~144 KB RGBA) without
  // re-decoding when PlayerBar height is resized or allocating full-resolution embedded covers.
  static const int _decodeMaxExtent = 192;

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
    if (oldWidget.image != widget.image) {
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
      width: _decodeMaxExtent,
      height: _decodeMaxExtent,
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
    return ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          LucideIcons.music,
          size: (widget.size * 0.42).clamp(16.0, 26.0),
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final currentLayer = _buildLayer(_currentInfo, colorScheme);

    final content = SizedBox(
      width: widget.size,
      height: widget.size,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant)),
        child: ClipRect(
          child: _isCrossfading
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildLayer(_outgoingInfo, colorScheme),
                    FadeTransition(opacity: _fadeOpacity, child: currentLayer),
                  ],
                )
              : currentLayer,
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
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isIdle
        ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72)
        : theme.colorScheme.onSurface;

    return _InteractiveLabel(
      text: title,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: isIdle ? FontWeight.w500 : FontWeight.w600,
        color: color,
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
