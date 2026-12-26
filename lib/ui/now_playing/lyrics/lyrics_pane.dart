import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyric_line.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyrics_source_ui.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyrics_widgets.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Displays plain, line-synced, or word-synced lyrics for the active track inside Now Playing.
class const LyricsPane({super.key, final bool previewOnly = false}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends ConsumerState<LyricsPane> {
  final GlobalKey<_SyncedLyricsViewState> _syncedKey = GlobalKey();
  final PopoverController _offsetPopoverController = PopoverController();
  final PopoverController _sourcePopoverController = PopoverController();
  bool _paneHovered = false;
  int _openPopovers = 0;
  bool _isSearching = false;

  @override
  Widget build(BuildContext context) {
    final previewOnly = widget.previewOnly;
    ref.listen(currentTrackProvider.select((track) => track?.uri), (previous, next) {
      if (previous == next) return;
      _sourcePopoverController.hide();
      _offsetPopoverController.hide();
      if (_isSearching) {
        setState(() => _isSearching = false);
      }
    });

    final track = ref.watch(currentTrackProvider);
    final trackId = track?.id;
    final trackUri = track?.uri;

    final isSearching = _isSearching && !previewOnly && track != null;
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
        ? (hasLiveLyrics && !liveLyrics.isInstrumental ? liveLyrics : _previewSampleLyrics)
        : (trackUri != null && !lyricsAsync.isLoading && hasLiveLyrics ? liveLyrics : null);

    final Widget content;
    if (isSearching) {
      content = LyricsSearchView(
        track: track,
        onClose: () => setState(() => _isSearching = false),
      );
    } else if (document != null) {
      content = document.isInstrumental
          ? const LyricsMessageState(message: 'Instrumental')
          : document.isSynced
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
      content = const LyricsMessageState(message: 'No track playing');
    } else if (lyricsAsync.isLoading) {
      content = const Center(
        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else {
      content = LyricsMessageState(
        message: 'No lyrics available',
        actionLabel: (!previewOnly && track != null) ? 'Search online' : null,
        onAction: (!previewOnly && track != null) ? () => setState(() => _isSearching = true) : null,
      );
    }

    final hasSyncedContent = document?.isSynced ?? false;
    final showBar = !isSearching && (previewOnly || _paneHovered || _openPopovers > 0);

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
              child: LyricsBottomBar(
                blurEnabled: blurEnabled,
                alignment: alignment,
                offsetMs: offsetMs,
                onPopoverVisibilityChanged: (isOpen) =>
                    setState(() => _openPopovers = math.max(0, _openPopovers + (isOpen ? 1 : -1))),
                onAdjustOffset: hasSyncedContent
                    ? (delta) {
                        if (trackId != null) {
                          ref.read(lyricsOffsetsProvider.notifier).adjust(trackId, delta);
                        }
                      }
                    : null,
                onResetOffset: hasSyncedContent
                    ? () {
                        if (trackId != null) {
                          ref.read(lyricsOffsetsProvider.notifier).reset(trackId);
                        }
                      }
                    : null,
                onScrollToActive: hasSyncedContent
                    ? () => _syncedKey.currentState?.scrollToActive()
                    : null,
                onAlignmentChanged: (next) => nowPlayingConfig.lyricsAlignment.value = next,
                onToggleBlur: () => nowPlayingConfig.lyricsBlur.value = !blurEnabled,
                offsetPopoverController: _offsetPopoverController,
                sourcePopoverController: _sourcePopoverController,
                sourcePopoverBuilder: (!previewOnly && track != null)
                    ? (_, controller) => LyricsSourceMenu(
                        track: track,
                        onClose: controller.hide,
                        onOpenSearch: () => setState(() => _isSearching = true),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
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

    return LyricsEdgeFade(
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
  _SyncedLyricsViewState createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<_SyncedLyricsView>
    with SingleTickerProviderStateMixin {
  static const Duration _autoScrollResumeDelay = Duration(seconds: 4);
  static const Duration _scrollDuration = Duration(milliseconds: 420);
  static const Duration _resyncDriftThreshold = Duration(milliseconds: 80);

  final ScrollController _scrollController = ScrollController();
  final Stopwatch _stopwatch = Stopwatch();
  final ValueNotifier<Duration> _smoothPosition = ValueNotifier(Duration.zero);

  late List<GlobalKey> _lineKeys;
  Map<int, LyricsInstrumentalGap> _gaps = const {};
  Map<int, GlobalKey> _gapKeys = const {};
  Ticker? _ticker;
  ValueListenable<Duration>? _positionListenable;
  ValueListenable<bool>? _isPlayingListenable;
  PlaybackController? _playback;
  Timer? _resumeAutoScrollTimer;
  Duration _anchorPosition = Duration.zero;
  bool _isPlaying = false;
  Set<int> _activeIndices = const {};
  int _lastStartedIndex = -1;
  LyricsInstrumentalGap? _activeGap;
  bool _userScrolling = false;

  int get _primaryActiveIndex => _activeIndices.isEmpty ? -1 : _activeIndices.reduce(math.max);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_handleTick);
    _rebuildKeysAndGaps();
    _syncPositionListener();
    _resetIndices();
    _updateClockRunning();
    _scrollToCurrentTarget();
  }

  @override
  void didUpdateWidget(_SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previewChanged = widget.previewOnly != oldWidget.previewOnly;
    if (previewChanged) {
      _syncPositionListener();
    }

    if (widget.document != oldWidget.document || previewChanged) {
      _resumeAutoScrollTimer?.cancel();
      _resumeAutoScrollTimer = null;
      _userScrolling = false;
      _rebuildKeysAndGaps();
      _resetIndices();
      _updateClockRunning();

      if (!_scrollToCurrentTarget()) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.jumpTo(0);
          }
        });
      }
    } else if (widget.offset != oldWidget.offset &&
        !widget.previewOnly &&
        _positionListenable != null) {
      _applyResolvedPosition(_smoothPosition.value, notify: false);
    }
  }

  @override
  void dispose() {
    _positionListenable?.removeListener(_handlePositionChanged);
    _isPlayingListenable?.removeListener(_handlePlayingChanged);
    _ticker?.dispose();
    _stopwatch.stop();
    _smoothPosition.dispose();
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  int get _focalIndex {
    final primary = _primaryActiveIndex;
    if (primary >= 0) return primary;
    if (_activeGap != null) return _activeGap!.beforeLineIndex;
    return _lastStartedIndex >= 0
        ? math.min(_lastStartedIndex + 1, widget.document.lines.length - 1)
        : 0;
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.document.lines;
    final hasDuet = widget.document.hasDuet;
    final (focusStart, focusEnd) = _activeIndices.isEmpty
        ? (_focalIndex, _focalIndex)
        : (_activeIndices.reduce(math.min), _activeIndices.reduce(math.max));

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
        child: RepaintBoundary(
          child: LyricsEdgeFade(
            builder: (fadeHeight) => ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: fadeHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < lines.length; i++) ...[
                      if (_gaps[i] case final gap?)
                        RepaintBoundary(
                          child: InstrumentalDotsSlot(
                            key: _gapKeys[i],
                            gap: gap,
                            visible: _activeGap?.beforeLineIndex == i,
                            positionListenable: _smoothPosition,
                            offset: widget.offset,
                            textAlign: widget.textAlign,
                            upcomingLine: lines[i],
                            hasDuet: hasDuet,
                          ),
                        ),
                      RepaintBoundary(
                        child: LyricLine(
                          key: _lineKeys[i],
                          line: lines[i],
                          state: _activeIndices.contains(i)
                              ? LyricLineState.active
                              : i <= _lastStartedIndex
                              ? LyricLineState.passed
                              : LyricLineState.upcoming,
                          blurSigma: _blurForLine(i, focusStart: focusStart, focusEnd: focusEnd),
                          interactive:
                              !widget.previewOnly &&
                              (lines[i].startTime != null ||
                                  lines[i].backgroundLines.any((b) => b.startTime != null)),
                          textAlign: widget.textAlign,
                          hasDuet: hasDuet,
                          positionListenable: _smoothPosition,
                          offset: widget.offset,
                          previewOnly: widget.previewOnly,
                          onSeek: (startTime) => _handleLineSeek(i, startTime),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _blurForLine(int index, {required int focusStart, required int focusEnd}) {
    if (!widget.blurEnabled || _userScrolling) return 0.0;
    final nearestFocus = index.clamp(focusStart, focusEnd);
    return switch ((index - nearestFocus).abs()) {
      0 || 1 => 0.0,
      2 => 0.8,
      3 => 1.8,
      _ => 2.8,
    };
  }

  void scrollToActive() {
    if (widget.document.lines.isEmpty) return;

    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = null;
    if (_userScrolling) {
      setState(() => _userScrolling = false);
    }

    if (!_scrollToCurrentTarget()) {
      _scrollToIndex(_focalIndex);
    }
  }

  void _rebuildKeysAndGaps() {
    _lineKeys = List<GlobalKey>.generate(widget.document.lines.length, (_) => GlobalKey());
    _gaps = widget.previewOnly ? const {} : widget.document.instrumentalGaps();
    _gapKeys = {for (final index in _gaps.keys) index: GlobalKey()};
  }

  void _syncPositionListener() {
    _positionListenable?.removeListener(_handlePositionChanged);
    _isPlayingListenable?.removeListener(_handlePlayingChanged);
    _positionListenable = null;
    _isPlayingListenable = null;
    _playback = null;
    _isPlaying = false;
    _stopClock();

    if (widget.previewOnly) return;
    final playback = ref.read(playbackControllerProvider);
    _playback = playback;
    _anchorPosition = playback.position.value;
    _smoothPosition.value = _anchorPosition;
    _isPlaying = playback.isPlaying.value;
    _positionListenable = playback.position..addListener(_handlePositionChanged);
    _isPlayingListenable = playback.isPlaying..addListener(_handlePlayingChanged);
  }

  void _resetIndices() {
    if (widget.previewOnly) {
      final index = math.min(5, widget.document.lines.length - 1);
      _activeIndices = index >= 0 ? {index} : const {};
      _lastStartedIndex = index;
      _activeGap = null;
      return;
    }
    if (_positionListenable != null) {
      final resolved = widget.document.resolveLinesAt(_positionListenable!.value - widget.offset);
      _activeIndices = resolved.active;
      _lastStartedIndex = resolved.lastStarted;
      _activeGap = resolved.gap;
      return;
    }
    _activeIndices = const {};
    _lastStartedIndex = -1;
    _activeGap = null;
  }

  void _handlePlayingChanged() {
    final playing = _isPlayingListenable?.value ?? false;
    if (playing == _isPlaying) return;
    _isPlaying = playing;
    _anchorPosition = _positionListenable?.value ?? _anchorPosition;
    _smoothPosition.value = _anchorPosition;
    _updateClockRunning();
  }

  void _handlePositionChanged() {
    if (!mounted || widget.previewOnly || _positionListenable == null) return;
    final reported = _positionListenable!.value;

    if (!_isPlaying || !(_ticker?.isActive ?? false)) {
      _anchorPosition = reported;
      _smoothPosition.value = reported;
    } else {
      final current = _anchorPosition + _stopwatch.elapsed;
      final drift = (reported - current).abs();
      // Re-anchor on forward progress or large drift (seeks) to avoid backward micro-jitter.
      if (reported >= current || drift > _resyncDriftThreshold) {
        _anchorPosition = reported;
        _stopwatch
          ..reset()
          ..start();
        _smoothPosition.value = reported;
      }
    }

    _applyResolvedPosition(_smoothPosition.value);
  }

  void _applyResolvedPosition(Duration position, {bool notify = true}) {
    final resolved = widget.document.resolveLinesAt(position - widget.offset);
    if (setEquals(resolved.active, _activeIndices) &&
        resolved.lastStarted == _lastStartedIndex &&
        resolved.gap == _activeGap) {
      return;
    }

    final prevPrimary = _primaryActiveIndex;
    final prevGapIndex = _activeGap?.beforeLineIndex;
    if (notify) {
      setState(() {
        _activeIndices = resolved.active;
        _lastStartedIndex = resolved.lastStarted;
        _activeGap = resolved.gap;
      });
    } else {
      _activeIndices = resolved.active;
      _lastStartedIndex = resolved.lastStarted;
      _activeGap = resolved.gap;
    }
    _updateClockRunning();

    if (!_userScrolling) {
      final nextPrimary = _primaryActiveIndex;
      if (nextPrimary >= 0 && nextPrimary != prevPrimary) {
        _scrollToIndex(nextPrimary);
      } else if (nextPrimary < 0 &&
          resolved.gap != null &&
          resolved.gap!.beforeLineIndex != prevGapIndex) {
        _scrollToGap(resolved.gap!.beforeLineIndex);
      }
    }
  }

  void _updateClockRunning() {
    final needsClock =
        !widget.previewOnly &&
        _isPlaying &&
        (widget.document.syncType == LyricsSyncType.word || _activeGap != null);
    if (needsClock) {
      if (!(_ticker?.isActive ?? false)) {
        _anchorPosition = _positionListenable?.value ?? _anchorPosition;
        _smoothPosition.value = _anchorPosition;
        _stopwatch
          ..reset()
          ..start();
        _ticker?.start();
      }
    } else {
      _stopClock();
    }
  }

  void _stopClock() {
    _ticker?.stop();
    _stopwatch.stop();
  }

  void _handleTick(Duration _) {
    if (!_isPlaying) return;
    final next = _anchorPosition + _stopwatch.elapsed;
    _smoothPosition.value = next;
    _applyResolvedPosition(next);
  }

  void _handleUserScrollInteraction() {
    if (widget.previewOnly) return;
    if (!_userScrolling) setState(() => _userScrolling = true);
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(_autoScrollResumeDelay, () {
      if (!mounted) return;
      setState(() => _userScrolling = false);
      _scrollToCurrentTarget();
    });
  }

  void _handleLineSeek(int index, Duration startTime) {
    if (widget.previewOnly) return;

    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = null;
    if (_userScrolling) setState(() => _userScrolling = false);

    final seekTarget = startTime + widget.offset;
    final clampedTarget = seekTarget.isNegative ? Duration.zero : seekTarget;
    _anchorPosition = clampedTarget;
    _stopwatch.reset();
    if (_isPlaying) _stopwatch.start();
    _smoothPosition.value = clampedTarget;
    _applyResolvedPosition(clampedTarget);
    _scrollToIndex(index);
    unawaited(_playback?.seek(clampedTarget));
  }

  bool _scrollToCurrentTarget() {
    final primary = _primaryActiveIndex;
    if (primary >= 0) {
      _scrollToIndex(primary);
      return true;
    }
    if (_activeGap != null) {
      _scrollToGap(_activeGap!.beforeLineIndex);
      return true;
    }
    return false;
  }

  void _scrollToGap(int beforeLineIndex) {
    final gapKey = _gapKeys[beforeLineIndex];
    final fallbackKey = (beforeLineIndex >= 0 && beforeLineIndex < _lineKeys.length)
        ? _lineKeys[beforeLineIndex]
        : null;
    _scrollToKey(gapKey ?? fallbackKey, fallbackKey: fallbackKey);
  }

  void _scrollToIndex(int index) {
    if (index < 0 || index >= _lineKeys.length) return;
    _scrollToKey(_lineKeys[index]);
  }

  void _scrollToKey(GlobalKey? key, {GlobalKey? fallbackKey}) {
    if (key == null) return;
    void scrollTo(BuildContext targetContext) {
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.5,
        duration: _scrollDuration,
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
      );
    }

    final targetContext = key.currentContext ?? fallbackKey?.currentContext;
    if (targetContext != null) {
      scrollTo(targetContext);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final deferredContext = key.currentContext ?? fallbackKey?.currentContext;
      if (deferredContext != null) scrollTo(deferredContext);
    });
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
