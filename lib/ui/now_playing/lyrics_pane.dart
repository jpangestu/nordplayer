import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Displays plain or line-synced lyrics for the active track inside Now Playing.
class const LyricsPane({super.key, final bool previewOnly = false}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends ConsumerState<LyricsPane> {
  final GlobalKey<_SyncedLyricsViewState> _syncedKey = GlobalKey();
  bool _paneHovered = false;
  int _openPopovers = 0;

  @override
  Widget build(BuildContext context) {
    final previewOnly = widget.previewOnly;
    final trackUri = ref.watch(currentTrackProvider.select((track) => track?.uri));
    final lyricsAsync = ref.watch(currentLyricsProvider);
    final nowPlayingConfig = ref.watch(appConfigProvider).nowPlaying;
    final blurEnabled = ref.watch(nowPlayingConfig.lyricsBlur.provider);
    final alignment = ref.watch(nowPlayingConfig.lyricsAlignment.provider);
    final offsetMs = ref.watch(currentLyricsOffsetProvider);
    final textAlign = switch (alignment) {
      LyricsAlignment.left => TextAlign.left,
      LyricsAlignment.center => TextAlign.center,
      LyricsAlignment.right => TextAlign.right,
    };

    final liveLyrics = lyricsAsync.value;
    final hasLiveLyrics = liveLyrics != null && liveLyrics.isNotEmpty;
    final LyricsDocument? document = previewOnly
        ? (hasLiveLyrics ? liveLyrics : _previewSampleLyrics)
        : (trackUri != null && !lyricsAsync.isLoading && hasLiveLyrics ? liveLyrics : null);

    final Widget content;
    if (document != null) {
      content = document.isSynced
          ? _SyncedLyricsView(
              key: _syncedKey,
              document: document,
              previewOnly: previewOnly,
              blurEnabled: blurEnabled,
              textAlign: textAlign,
              offset: Duration(milliseconds: offsetMs),
            )
          : _PlainLyricsView(document: document, textAlign: textAlign);
    } else if (trackUri == null) {
      content = const _LyricsMessageState(message: 'No track playing');
    } else if (lyricsAsync.isLoading) {
      content = const Center(
        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else {
      content = const _LyricsMessageState(message: 'No lyrics available');
    }

    final hasSyncedContent = document?.isSynced ?? false;
    final showBar = previewOnly || _paneHovered || _openPopovers > 0;

    return MouseRegion(
      onEnter: (_) => setState(() => _paneHovered = true),
      onExit: (_) => setState(() => _paneHovered = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: content),
          IgnorePointer(
            ignoring: !showBar || previewOnly,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              opacity: showBar ? 1.0 : 0.0,
              child: _LyricsBottomBar(
                blurEnabled: blurEnabled,
                alignment: alignment,
                offsetMs: offsetMs,
                onPopoverVisibilityChanged: (isOpen) =>
                    setState(() => _openPopovers = math.max(0, _openPopovers + (isOpen ? 1 : -1))),
                onAdjustOffset: hasSyncedContent
                    ? (delta) {
                        if (trackUri != null) {
                          ref.read(lyricsOffsetsProvider.notifier).adjust(trackUri, delta);
                        }
                      }
                    : null,
                onResetOffset: hasSyncedContent
                    ? () {
                        if (trackUri != null) {
                          ref.read(lyricsOffsetsProvider.notifier).reset(trackUri);
                        }
                      }
                    : null,
                onScrollToActive: hasSyncedContent
                    ? () => _syncedKey.currentState?.scrollToActive()
                    : null,
                onAlignmentChanged: (next) => nowPlayingConfig.lyricsAlignment.value = next,
                onToggleBlur: () => nowPlayingConfig.lyricsBlur.value = !blurEnabled,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ====== Bottom Bar ===============================================================================

class const _LyricsBottomBar({
  required final bool blurEnabled,
  required final LyricsAlignment alignment,
  required final int offsetMs,
  required final ValueChanged<bool> onPopoverVisibilityChanged,
  required final ValueChanged<int>? onAdjustOffset,
  required final VoidCallback? onResetOffset,
  required final VoidCallback? onScrollToActive,
  required final ValueChanged<LyricsAlignment> onAlignmentChanged,
  required final VoidCallback onToggleBlur,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final disabledColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.35);
    final offsetLabel = offsetMs == 0
        ? '0.0s'
        : offsetMs > 0
        ? '+${(offsetMs / 1000).toStringAsFixed(1)}s'
        : '−${(-offsetMs / 1000).toStringAsFixed(1)}s';
    final canReset = offsetMs != 0 && onResetOffset != null;
    final alignmentIcon = switch (alignment) {
      LyricsAlignment.left => LucideIcons.alignLeft,
      LyricsAlignment.center => LucideIcons.alignCenter,
      LyricsAlignment.right => LucideIcons.alignRight,
    };

    Widget offsetReadout = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 40),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Text(
          offsetLabel,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'jetbrains_mono',
            fontFeatures: const [FontFeature.tabularFigures()],
            color: onAdjustOffset == null
                ? disabledColor
                : offsetMs != 0
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    if (canReset) {
      offsetReadout = Tooltip(
        message: 'Reset offset',
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onResetOffset,
          child: offsetReadout,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          IconButton(
            onPressed: onScrollToActive,
            color: colorScheme.onSurfaceVariant,
            disabledColor: disabledColor,
            icon: const Icon(LucideIcons.locateFixed),
            iconSize: 16,
            tooltip: 'Go to active lyric',
            visualDensity: .compact,
          ),
          Popover(
            preferredAlignment: .center,
            preferAbove: true,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            onVisibilityChanged: onPopoverVisibilityChanged,
            anchorBuilder: (_, controller, _) => IconButton(
              onPressed: controller.toggle,
              color: controller.isShowing ? colorScheme.primary : colorScheme.onSurfaceVariant,
              icon: Icon(alignmentIcon),
              iconSize: 16,
              tooltip: 'Lyrics alignment',
              visualDensity: .compact,
            ),
            popoverBuilder: (_, controller) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (value, icon, tooltip) in const [
                  (LyricsAlignment.left, LucideIcons.alignLeft, 'Align left'),
                  (LyricsAlignment.center, LucideIcons.alignCenter, 'Align center'),
                  (LyricsAlignment.right, LucideIcons.alignRight, 'Align right'),
                ])
                  IconButton(
                    onPressed: () {
                      onAlignmentChanged(value);
                      controller.hide();
                    },
                    color: alignment == value ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    icon: Icon(icon),
                    iconSize: 16,
                    tooltip: tooltip,
                    visualDensity: .compact,
                  ),
              ],
            ),
          ),
          Popover(
            preferredAlignment: .center,
            preferAbove: true,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            onVisibilityChanged: onPopoverVisibilityChanged,
            anchorBuilder: (_, controller, _) => IconButton(
              onPressed: onAdjustOffset == null ? null : controller.toggle,
              color: (offsetMs != 0 || controller.isShowing)
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
              disabledColor: disabledColor,
              icon: const Icon(LucideIcons.timer),
              iconSize: 16,
              tooltip: offsetMs == 0 ? 'Lyrics sync' : 'Lyrics sync ($offsetLabel)',
              visualDensity: .compact,
            ),
            popoverBuilder: (_, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: onAdjustOffset == null ? null : () => onAdjustOffset!(-100),
                  color: colorScheme.onSurfaceVariant,
                  disabledColor: disabledColor,
                  icon: const Icon(LucideIcons.minus),
                  iconSize: 14,
                  tooltip: 'Show 0.1s earlier',
                  visualDensity: .compact,
                ),
                offsetReadout,
                IconButton(
                  onPressed: onAdjustOffset == null ? null : () => onAdjustOffset!(100),
                  color: colorScheme.onSurfaceVariant,
                  disabledColor: disabledColor,
                  icon: const Icon(LucideIcons.plus),
                  iconSize: 14,
                  tooltip: 'Delay by 0.1s',
                  visualDensity: .compact,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onToggleBlur,
            color: blurEnabled ? colorScheme.primary : colorScheme.onSurfaceVariant,
            icon: Icon(blurEnabled ? LucideIcons.droplet : LucideIcons.dropletOff),
            iconSize: 16,
            tooltip: blurEnabled ? 'Disable lyrics blur' : 'Enable lyrics blur',
            visualDensity: .compact,
          ),
        ],
      ),
    );
  }
}

// ====== Empty / Status State =====================================================================

class const _LyricsMessageState({required final String message}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.micVocal, size: 28, color: muted.withValues(alpha: 0.45)),
          const SizedBox(height: 10),
          Text(
            message,
            style: theme.textTheme.titleMedium?.copyWith(color: muted.withValues(alpha: 0.72)),
          ),
        ],
      ),
    );
  }
}

// ====== Edge Fade ================================================================================

/// Applies a responsive top/bottom fade mask and passes the resolved `fadeHeight` to [builder]
/// so scroll padding keeps the first and last lines outside the fade zone.
class const _LyricsEdgeFade({required final Widget Function(double fadeHeight) builder})
    extends StatelessWidget {
  static const double _fraction = 0.1;
  static const double _minHeight = 16.0;
  static const double _maxHeight = 128.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final height = constraints.maxHeight;
        final fadeHeight = height.isFinite && height > 0
            ? (height * _fraction).clamp(_minHeight, _maxHeight).clamp(0.0, height * 0.45)
            : _minHeight;

        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final stop = bounds.height > 0 ? (fadeHeight / bounds.height).clamp(0.0, 0.45) : 0.0;
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
              stops: [0.0, stop, 1.0 - stop, 1.0],
            ).createShader(bounds);
          },
          child: builder(fadeHeight),
        );
      },
    );
  }
}

// ====== Plain Lyrics View ========================================================================

class const _PlainLyricsView({
  required final LyricsDocument document,
  required final TextAlign textAlign,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final lineStyle = theme.textTheme.headlineMedium?.copyWith(
      height: 1.55,
      color: colorScheme.onSurface.withValues(alpha: 0.88),
    );

    return _LyricsEdgeFade(
      builder: (fadeHeight) => ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: fadeHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in document.lines)
                if (line.isEmpty)
                  const SizedBox(height: 18)
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(line.text, textAlign: textAlign, style: lineStyle),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

// ====== Synced Lyrics View =======================================================================

class const _SyncedLyricsView({
  super.key,
  required final LyricsDocument document,
  required final bool previewOnly,
  required final bool blurEnabled,
  required final TextAlign textAlign,
  final Duration offset = Duration.zero,
}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<_SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

enum _LyricLineState { passed, active, upcoming }

class _SyncedLyricsViewState extends ConsumerState<_SyncedLyricsView> {
  static const Duration _autoScrollResumeDelay = Duration(seconds: 4);
  static const Duration _scrollDuration = Duration(milliseconds: 420);

  final ScrollController _scrollController = ScrollController();
  late List<GlobalKey> _lineKeys;
  ValueListenable<Duration>? _positionListenable;
  PlaybackController? _playback;
  Timer? _resumeAutoScrollTimer;
  int _activeIndex = -1;
  int _passedThroughIndex = -1;
  bool _userScrolling = false;

  @override
  void initState() {
    super.initState();
    _lineKeys = List<GlobalKey>.generate(widget.document.lines.length, (_) => GlobalKey());
    _syncPositionListener();
    _resetIndices();
    if (_activeIndex >= 0) {
      _scrollToIndex(_activeIndex);
    }
  }

  @override
  void didUpdateWidget(_SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previewOnly != oldWidget.previewOnly) {
      _syncPositionListener();
    }

    if (widget.document != oldWidget.document) {
      _resumeAutoScrollTimer?.cancel();
      _resumeAutoScrollTimer = null;
      _userScrolling = false;
      _lineKeys = List<GlobalKey>.generate(widget.document.lines.length, (_) => GlobalKey());
      _resetIndices();

      if (_activeIndex >= 0) {
        _scrollToIndex(_activeIndex);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.jumpTo(0);
          }
        });
      }
    } else if (widget.offset != oldWidget.offset &&
        !widget.previewOnly &&
        _positionListenable != null) {
      final resolved = widget.document.resolveLineAt(_positionListenable!.value - widget.offset);
      if (resolved.active != _activeIndex || resolved.passedThrough != _passedThroughIndex) {
        _activeIndex = resolved.active;
        _passedThroughIndex = resolved.passedThrough;
        if (!_userScrolling && resolved.active >= 0) {
          _scrollToIndex(resolved.active);
        }
      }
    }
  }

  @override
  void dispose() {
    _positionListenable?.removeListener(_handlePositionChanged);
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  int get _focalIndex => _activeIndex >= 0
      ? _activeIndex
      : (_passedThroughIndex >= 0
            ? math.min(_passedThroughIndex + 1, widget.document.lines.length - 1)
            : 0);

  @override
  Widget build(BuildContext context) {
    final lines = widget.document.lines;
    final focalIndex = _focalIndex;

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) _handleUserScrollInteraction();
      },
      child: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          if (notification.direction != ScrollDirection.idle) {
            _handleUserScrollInteraction();
          }
          return false;
        },
        child: _LyricsEdgeFade(
          builder: (fadeHeight) => ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: fadeHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < lines.length; i++)
                    _SyncedLyricLine(
                      key: _lineKeys[i],
                      line: lines[i],
                      state: i == _activeIndex
                          ? _LyricLineState.active
                          : i <= _passedThroughIndex
                          ? _LyricLineState.passed
                          : _LyricLineState.upcoming,
                      blurSigma: (!widget.blurEnabled || _userScrolling)
                          ? 0.0
                          : switch ((i - focalIndex).abs()) {
                              0 || 1 => 0.0,
                              2 => 0.8,
                              3 => 1.8,
                              _ => 2.8,
                            },
                      interactive: !widget.previewOnly && lines[i].startTime != null,
                      textAlign: widget.textAlign,
                      onTap: () => _handleLineTap(i),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void scrollToActive() {
    final lines = widget.document.lines;
    if (lines.isEmpty) return;

    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = null;
    if (_userScrolling) {
      setState(() => _userScrolling = false);
    }

    _scrollToIndex(_focalIndex);
  }

  void _syncPositionListener() {
    _positionListenable?.removeListener(_handlePositionChanged);
    _positionListenable = null;
    _playback = null;

    if (widget.previewOnly) return;
    final playback = ref.read(playbackControllerProvider);
    _playback = playback;
    _positionListenable = playback.position..addListener(_handlePositionChanged);
  }

  void _resetIndices() {
    if (widget.previewOnly) {
      _activeIndex = math.min(5, widget.document.lines.length - 1);
      _passedThroughIndex = _activeIndex - 1;
      return;
    }
    if (_positionListenable != null) {
      final resolved = widget.document.resolveLineAt(_positionListenable!.value - widget.offset);
      _activeIndex = resolved.active;
      _passedThroughIndex = resolved.passedThrough;
      return;
    }
    _activeIndex = -1;
    _passedThroughIndex = -1;
  }

  void _handlePositionChanged() {
    if (!mounted || widget.previewOnly || _positionListenable == null) return;
    final resolved = widget.document.resolveLineAt(_positionListenable!.value - widget.offset);
    if (resolved.active == _activeIndex && resolved.passedThrough == _passedThroughIndex) return;

    setState(() {
      _activeIndex = resolved.active;
      _passedThroughIndex = resolved.passedThrough;
    });
    if (!_userScrolling && resolved.active >= 0) {
      _scrollToIndex(resolved.active);
    }
  }

  void _handleUserScrollInteraction() {
    if (widget.previewOnly) return;
    if (!_userScrolling) setState(() => _userScrolling = true);
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(_autoScrollResumeDelay, () {
      if (!mounted) return;
      setState(() => _userScrolling = false);
      if (_activeIndex >= 0) {
        _scrollToIndex(_activeIndex);
      }
    });
  }

  void _handleLineTap(int index) {
    final startTime = widget.document.lines[index].startTime;
    if (widget.previewOnly || startTime == null) return;

    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = null;
    final wasScrolling = _userScrolling;
    _userScrolling = false;
    final nextPassed = index - 1;
    if (wasScrolling || _activeIndex != index || _passedThroughIndex != nextPassed) {
      setState(() {
        _activeIndex = index;
        _passedThroughIndex = nextPassed;
      });
    }
    _scrollToIndex(index);
    final seekTarget = startTime + widget.offset;
    unawaited(_playback?.seek(seekTarget.isNegative ? Duration.zero : seekTarget));
  }

  void _scrollToIndex(int index) {
    if (index < 0 || index >= _lineKeys.length) return;
    void scrollTo(BuildContext lineContext) {
      Scrollable.ensureVisible(
        lineContext,
        alignment: 0.5,
        duration: _scrollDuration,
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
      );
    }

    final lineContext = _lineKeys[index].currentContext;
    if (lineContext != null) {
      scrollTo(lineContext);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || index >= _lineKeys.length) return;
      final deferredContext = _lineKeys[index].currentContext;
      if (deferredContext != null) scrollTo(deferredContext);
    });
  }
}

class const _SyncedLyricLine({
  super.key,
  required final LyricsLine line,
  required final _LyricLineState state,
  required final double blurSigma,
  required final bool interactive,
  required final TextAlign textAlign,
  required final VoidCallback onTap,
}) extends StatefulWidget {
  @override
  State<_SyncedLyricLine> createState() => _SyncedLyricLineState();
}

class _SyncedLyricLineState extends State<_SyncedLyricLine> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final style = theme.textTheme.titleLarge?.copyWith(
      height: 1.35,
      fontWeight: FontWeight.w700,
      color: onSurface,
    );
    final effectiveBlur = _hovered ? 0.0 : widget.blurSigma;
    final opacity = switch (widget.state) {
      _LyricLineState.active => 1.0,
      _ when _hovered => 0.92,
      _LyricLineState.passed => 0.32,
      _LyricLineState.upcoming => 0.50,
    };

    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: effectiveBlur),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          opacity: opacity,
          child: Text(widget.line.text, textAlign: widget.textAlign, style: style),
        ),
        builder: (_, sigma, child) => ImageFiltered(
          enabled: sigma > 0.05,
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
          child: child,
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: widget.interactive
          ? InkWell(
              onTap: widget.onTap,
              onHover: (hovered) {
                if (_hovered != hovered) setState(() => _hovered = hovered);
              },
              hoverColor: onSurface.withValues(alpha: 0.06),
              splashColor: onSurface.withValues(alpha: 0.08),
              child: child,
            )
          : child,
    );
  }
}

// ====== Sample ===================================================================================

const LyricsDocument _previewSampleLyrics = LyricsDocument(
  syncType: LyricsSyncType.line,
  source: 'Preview',
  lines: [
    LyricsLine(startTime: Duration(seconds: 3, milliseconds: 620), text: 'A kingdom of dust'),
    LyricsLine(startTime: Duration(seconds: 8, milliseconds: 990), text: 'My eyes running dry'),
    LyricsLine(startTime: Duration(seconds: 14, milliseconds: 450), text: 'A throne gone to rust'),
    LyricsLine(
      startTime: Duration(seconds: 19, milliseconds: 720),
      text: "You're lost in a fading light",
    ),
    LyricsLine(
      startTime: Duration(seconds: 25, milliseconds: 210),
      text: "I'm freezing tonight (without you near)",
    ),
    LyricsLine(
      startTime: Duration(seconds: 30, milliseconds: 20),
      text: 'Under bottomless skies (dream you were here)',
    ),
    LyricsLine(
      startTime: Duration(seconds: 36, milliseconds: 590),
      text: 'But I go on without you',
    ),
    LyricsLine(startTime: Duration(seconds: 40, milliseconds: 370), text: 'Me, myself, and I'),
    LyricsLine(startTime: Duration(seconds: 46, milliseconds: 750), text: 'Myself and I'),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 9, milliseconds: 340),
      text: 'To the ends of the earth',
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 11, milliseconds: 210),
      text: 'Ashes and dirt',
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 12, milliseconds: 550),
      text: "Whatever it's worth",
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 14, milliseconds: 800),
      text: "I'm searching for you",
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 16, milliseconds: 580),
      text: "Heaven, I'd move",
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 18, milliseconds: 60),
      text: "All Hell, I'd walk through",
    ),
    LyricsLine(
      startTime: Duration(minutes: 1, seconds: 20, milliseconds: 280),
      text: "I'd cross the line and back again for you",
    ),
  ],
);
