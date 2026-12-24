import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';

/// Displays plain or line-synced lyrics for the active track inside Now Playing.
class const LyricsPane({super.key, final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentTrack = ref.watch(currentTrackProvider);
    final lyricsAsync = ref.watch(currentLyricsProvider);

    if (previewOnly) {
      final live = lyricsAsync.value;
      final doc = (live != null && live.isNotEmpty) ? live : _previewSampleLyrics;
      return doc.isSynced
          ? _SyncedLyricsView(document: doc, previewOnly: true)
          : _PlainLyricsView(document: doc);
    }

    if (currentTrack == null) {
      return const _LyricsMessageState(message: 'No track playing');
    }

    if (lyricsAsync.isLoading) {
      return const Center(
        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final lyrics = lyricsAsync.value;
    if (lyrics == null || lyrics.isEmpty) {
      return const _LyricsMessageState(message: 'No lyrics available');
    }

    return lyrics.isSynced
        ? _SyncedLyricsView(document: lyrics, previewOnly: false)
        : _PlainLyricsView(document: lyrics);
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

// ====== Plain Lyrics View ========================================================================

class const _PlainLyricsView({required final LyricsDocument document}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final lineStyle = theme.textTheme.headlineMedium?.copyWith(
      height: 1.55,
      color: colorScheme.onSurface.withValues(alpha: 0.88),
    );

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in document.lines)
              if (line.isEmpty)
                const SizedBox(height: 18)
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(line.text, style: lineStyle),
                ),
          ],
        ),
      ),
    );
  }
}

// ====== Synced Lyrics View =======================================================================

class const _SyncedLyricsView({
  required final LyricsDocument document,
  required final bool previewOnly,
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
    }
  }

  @override
  void dispose() {
    _positionListenable?.removeListener(_handlePositionChanged);
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final topPad = math.max(24.0, constraints.maxHeight * 0.32);
        final bottomPad = math.max(48.0, constraints.maxHeight * 0.55);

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
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(12, topPad, 12, bottomPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < widget.document.lines.length; i++)
                      _SyncedLyricLine(
                        key: _lineKeys[i],
                        line: widget.document.lines[i],
                        state: i == _activeIndex
                            ? _LyricLineState.active
                            : i <= _passedThroughIndex
                            ? _LyricLineState.passed
                            : _LyricLineState.upcoming,
                        interactive:
                            !widget.previewOnly && widget.document.lines[i].startTime != null,
                        onTap: () => _handleLineTap(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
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
      _activeIndex = math.min(1, widget.document.lines.length - 1);
      _passedThroughIndex = _activeIndex - 1;
      return;
    }
    if (_positionListenable != null) {
      final resolved = widget.document.resolveLineAt(_positionListenable!.value);
      _activeIndex = resolved.active;
      _passedThroughIndex = resolved.passedThrough;
      return;
    }
    _activeIndex = -1;
    _passedThroughIndex = -1;
  }

  void _handlePositionChanged() {
    if (!mounted || widget.previewOnly || _positionListenable == null) return;
    final resolved = widget.document.resolveLineAt(_positionListenable!.value);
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
    _userScrolling = true;
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(_autoScrollResumeDelay, () {
      if (!mounted) return;
      _userScrolling = false;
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
    _userScrolling = false;
    final nextPassed = index - 1;
    if (_activeIndex != index || _passedThroughIndex != nextPassed) {
      setState(() {
        _activeIndex = index;
        _passedThroughIndex = nextPassed;
      });
    }
    _scrollToIndex(index);
    unawaited(_playback?.seek(startTime));
  }

  void _scrollToIndex(int index) {
    if (index < 0 || index >= _lineKeys.length) return;
    void scrollTo(BuildContext lineContext) {
      Scrollable.ensureVisible(
        lineContext,
        alignment: 0.35,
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
  required final bool interactive,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final style = theme.textTheme.titleLarge?.copyWith(
      height: 1.35,
      fontWeight: FontWeight.w700,
      color: onSurface,
    );
    final opacity = switch (state) {
      _LyricLineState.active => 1.0,
      _LyricLineState.passed => 0.32,
      _LyricLineState.upcoming => 0.50,
    };

    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        opacity: opacity,
        child: Text(line.text, style: style),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: interactive
          ? InkWell(
              onTap: onTap,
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
    LyricsLine(
      startTime: Duration(seconds: 0),
      endTime: Duration(seconds: 4),
      text: 'First line fades into view',
    ),
    LyricsLine(
      startTime: Duration(seconds: 4),
      endTime: Duration(seconds: 9),
      text: 'The active line glows in focus',
    ),
    LyricsLine(
      startTime: Duration(seconds: 9),
      endTime: Duration(seconds: 14),
      text: 'Click any line to jump right there',
    ),
    LyricsLine(
      startTime: Duration(seconds: 14),
      endTime: Duration(seconds: 19),
      text: 'Scroll freely to read ahead',
    ),
    LyricsLine(
      startTime: Duration(seconds: 19),
      endTime: Duration(seconds: 24),
      text: 'Auto-scroll resumes after a pause',
    ),
  ],
);
