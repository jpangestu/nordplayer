import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyrics_widgets.dart';

enum LyricLineState { passed, active, upcoming }

class const LyricLine({
  super.key,
  required final LyricsLine line,
  required final LyricLineState state,
  required final double blurSigma,
  required final bool interactive,
  required final TextAlign textAlign,
  required final bool hasDuet,
  required final ValueListenable<Duration> positionListenable,
  required final Duration offset,
  required final bool previewOnly,
  required final ValueChanged<Duration> onSeek,
}) extends StatefulWidget {
  @override
  State<LyricLine> createState() => _LyricLineState();
}

class _LyricLineState extends State<LyricLine> with SingleTickerProviderStateMixin {
  static const Duration _transitionDuration = Duration(milliseconds: 380);
  // Below this sigma, crossfade a sharp copy with a blurred copy so ImageFilterLayer's integer
  // pixel snapping does not cause glyphs to shift on blur <-> unblur transitions.
  static const double _blurCrossfadeSigma = 0.8;

  // Splits alpha across two stacked layers so Porter-Duff srcOver matches totalAlpha with no dip.
  static double _splitAlpha(double totalAlpha, double weight) {
    if (weight <= 0.0 || totalAlpha <= 0.0) return 0.0;
    if (weight >= 1.0) return totalAlpha;
    final clamped = totalAlpha.clamp(0.0, 0.98);
    return 1.0 - math.pow(1.0 - clamped, weight).toDouble();
  }

  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late Tween<double> _litAlphaTween;
  late Tween<double> _dimmedAlphaTween;
  late Tween<double> _blurTween;

  bool _hovered = false;
  bool _showingWordTiming = false;
  Duration? _frozenPosition;

  double get _targetLitAlpha => switch (widget.state) {
    LyricLineState.active => 1.0,
    _ when _hovered => 0.92,
    LyricLineState.passed => 0.32,
    LyricLineState.upcoming => 0.50,
  };

  double get _targetDimmedAlpha => switch (widget.state) {
    LyricLineState.active => 0.50,
    _ when _hovered => 0.92,
    LyricLineState.passed => 0.32,
    LyricLineState.upcoming => 0.50,
  };

  bool get _hasAnyWordTiming =>
      widget.line.hasWordTiming || widget.line.backgroundLines.any((b) => b.hasWordTiming);

  double get _targetBlur => _hovered ? 0.0 : widget.blurSigma;

  @override
  void initState() {
    super.initState();
    _showingWordTiming = widget.state == LyricLineState.active && _hasAnyWordTiming;
    _controller = AnimationController(vsync: this, duration: _transitionDuration, value: 1.0)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            widget.state != LyricLineState.active &&
            _showingWordTiming) {
          setState(() {
            _showingWordTiming = false;
            _frozenPosition = null;
          });
        }
      });
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
    _snapTweensToTargets();
  }

  @override
  void didUpdateWidget(LyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.line != oldWidget.line) {
      _showingWordTiming = widget.state == LyricLineState.active && _hasAnyWordTiming;
      _frozenPosition = null;
      _snapTweensToTargets();
      _controller.value = 1.0;
    } else if (widget.state != oldWidget.state || widget.blurSigma != oldWidget.blurSigma) {
      _animateToCurrentTargets(previousState: oldWidget.state);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final effectiveTextAlign = resolveVoiceAlign(widget.textAlign, widget.line.voice);

    Widget buildCard(LyricsLine target) {
      final textStyle =
          (target.isBackground ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
              ?.copyWith(height: 1.35, fontWeight: FontWeight.w700, color: onSurface);
      final align = resolveVoiceAlign(widget.textAlign, target.voice);
      final content = Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: target.isBackground ? 4 : 8),
        child: AnimatedBuilder(
          animation: _curve,
          builder: (_, _) {
            final litAlpha = _litAlphaTween.evaluate(_curve);
            final dimmedAlpha = _dimmedAlphaTween.evaluate(_curve);
            final sigma = _blurTween.evaluate(_curve);

            if (_showingWordTiming && target.hasWordTiming && textStyle != null) {
              return ImageFiltered(
                enabled: sigma > 0.01,
                imageFilter: ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: TileMode.decal,
                ),
                child: _WordTimedText(
                  line: target,
                  style: textStyle,
                  textAlign: align,
                  positionListenable: widget.positionListenable,
                  offset: widget.offset,
                  previewOnly: widget.previewOnly,
                  litAlpha: litAlpha,
                  dimmedAlpha: dimmedAlpha,
                  frozenPosition: _frozenPosition,
                ),
              );
            }

            Text buildText(double alpha) => Text(
              target.text,
              textAlign: align,
              style: textStyle?.copyWith(color: onSurface.withValues(alpha: alpha)),
            );

            if (sigma <= 0.001) return buildText(litAlpha);
            if (sigma >= _blurCrossfadeSigma) {
              return ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: TileMode.decal,
                ),
                child: buildText(litAlpha),
              );
            }

            final blurWeight = sigma / _blurCrossfadeSigma;
            return Stack(
              fit: StackFit.passthrough,
              clipBehavior: Clip.none,
              children: [
                ImageFiltered(
                  imageFilter: ImageFilter.blur(
                    sigmaX: _blurCrossfadeSigma,
                    sigmaY: _blurCrossfadeSigma,
                    tileMode: TileMode.decal,
                  ),
                  child: buildText(_splitAlpha(litAlpha, blurWeight)),
                ),
                buildText(_splitAlpha(litAlpha, 1.0 - blurWeight)),
              ],
            );
          },
        ),
      );
      if (!widget.interactive || target.startTime == null) return content;

      return Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onSeek(target.startTime!),
          hoverColor: onSurface.withValues(alpha: 0.06),
          highlightColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: content,
        ),
      );
    }

    final bgLines = widget.line.backgroundLines;
    final mainCard = buildCard(widget.line);
    final Widget group = bgLines.isEmpty
        ? mainCard
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [mainCard, for (final bg in bgLines) buildCard(bg)],
          );

    final interactiveGroup = widget.interactive
        ? MouseRegion(
            onEnter: (_) {
              if (!_hovered) {
                _hovered = true;
                _animateToCurrentTargets();
              }
            },
            onExit: (_) {
              if (_hovered) {
                _hovered = false;
                _animateToCurrentTargets();
              }
            },
            child: group,
          )
        : group;

    return wrapDuetLane(
      child: interactiveGroup,
      hasDuet: widget.hasDuet,
      baseAlign: widget.textAlign,
      effectiveAlign: effectiveTextAlign,
      voice: widget.line.voice,
    );
  }

  void _snapTweensToTargets() {
    final lit = _targetLitAlpha;
    final dimmed = _targetDimmedAlpha;
    final blur = _targetBlur;
    _litAlphaTween = Tween(begin: lit, end: lit);
    _dimmedAlphaTween = Tween(begin: dimmed, end: dimmed);
    _blurTween = Tween(begin: blur, end: blur);
  }

  void _animateToCurrentTargets({LyricLineState? previousState}) {
    final prev = previousState ?? widget.state;
    final currentLit = _litAlphaTween.evaluate(_curve);
    final currentDimmed = _dimmedAlphaTween.evaluate(_curve);
    final currentBlur = _blurTween.evaluate(_curve);

    final enteringWordTiming =
        _hasAnyWordTiming && widget.state == LyricLineState.active && prev != LyricLineState.active;
    final leavingWordTiming =
        _hasAnyWordTiming && widget.state != LyricLineState.active && prev == LyricLineState.active;

    if (enteringWordTiming) {
      _showingWordTiming = true;
      _frozenPosition = null;
    } else if (leavingWordTiming) {
      _showingWordTiming = true;
      _frozenPosition = widget.positionListenable.value;
    }

    final targetLit = _targetLitAlpha;
    final targetDimmed = _targetDimmedAlpha;
    final targetBlur = _targetBlur;

    var litBegin = currentLit;
    if (enteringWordTiming &&
        widget.line.hasWordTiming &&
        prev == LyricLineState.upcoming &&
        !widget.previewOnly) {
      final linePosition = widget.positionListenable.value - widget.offset;
      if (linePosition <= widget.line.words.first.startTime + const Duration(milliseconds: 120)) {
        litBegin = targetLit;
      }
    }

    _litAlphaTween = Tween(begin: litBegin, end: targetLit);
    _dimmedAlphaTween = Tween(begin: currentDimmed, end: targetDimmed);
    _blurTween = Tween(begin: currentBlur, end: targetBlur);

    final needsAnimation =
        (targetLit - litBegin).abs() > 0.001 ||
        (targetDimmed - currentDimmed).abs() > 0.001 ||
        (targetBlur - currentBlur).abs() > 0.001;
    if (needsAnimation) {
      unawaited(_controller.forward(from: 0.0));
    } else {
      _controller.value = 1.0;
      if (widget.state != LyricLineState.active) {
        _showingWordTiming = false;
        _frozenPosition = null;
      }
    }
  }
}

// ====== Word-Timed Text ==========================================================================

/// Renders an active word-timed lyric line with an Apple Music-style progressive fill sweep.
class const _WordTimedText({
  required final LyricsLine line,
  required final TextStyle style,
  required final TextAlign textAlign,
  required final ValueListenable<Duration> positionListenable,
  required final Duration offset,
  required final bool previewOnly,
  required final double litAlpha,
  required final double dimmedAlpha,
  final Duration? frozenPosition,
}) extends StatefulWidget {
  @override
  State<_WordTimedText> createState() => _WordTimedTextState();
}

class _WordTimedTextState extends State<_WordTimedText> {
  _WordTimedLayout? _layout;

  @override
  void dispose() {
    _layout?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final baseColor = widget.style.color ?? Theme.of(context).colorScheme.onSurface;
    final litColor = baseColor.withValues(alpha: widget.litAlpha);
    final dimmedColor = baseColor.withValues(alpha: widget.dimmedAlpha);
    final fixedPosition =
        widget.frozenPosition ??
        (widget.previewOnly ? _previewMidpointPosition(widget.line) : null);

    return LayoutBuilder(
      builder: (_, constraints) {
        final maxWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 10000.0;
        var layout = _layout;
        if (layout == null ||
            !layout.matches(
              line: widget.line,
              style: widget.style,
              textAlign: widget.textAlign,
              textDirection: textDirection,
              textScaler: textScaler,
              maxWidth: maxWidth,
            )) {
          layout?.dispose();
          layout = _WordTimedLayout.build(
            line: widget.line,
            style: widget.style,
            textAlign: widget.textAlign,
            textDirection: textDirection,
            textScaler: textScaler,
            maxWidth: maxWidth,
          );
          _layout = layout;
        }

        return CustomPaint(
          size: layout.size,
          painter: _WordTimedPainter(
            layout: layout,
            positionListenable: fixedPosition != null ? null : widget.positionListenable,
            fixedPosition: fixedPosition,
            offset: widget.offset,
            litColor: litColor,
            dimmedColor: dimmedColor,
          ),
        );
      },
    );
  }

  static Duration _previewMidpointPosition(LyricsLine line) {
    if (line.words.isEmpty) return line.startTime ?? Duration.zero;
    final start = line.words.first.startTime;
    final end = line.endTime ?? line.words.last.endTime ?? start;
    return start + Duration(microseconds: (end - start).inMicroseconds ~/ 2);
  }
}

class _WordTimedPainter extends CustomPainter {
  _WordTimedPainter({
    required this.layout,
    required this.positionListenable,
    required this.fixedPosition,
    required this.offset,
    required this.litColor,
    required this.dimmedColor,
  }) : super(repaint: positionListenable);

  final _WordTimedLayout layout;
  final ValueListenable<Duration>? positionListenable;
  final Duration? fixedPosition;
  final Duration offset;
  final Color litColor;
  final Color dimmedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final now = (fixedPosition ?? positionListenable?.value ?? Duration.zero) - offset;
    final bounds = Offset.zero & size;

    var allDimmed = true;
    var allLit = true;
    for (final word in layout.words) {
      if (now > word.startTime) allDimmed = false;
      if (now < word.endTime) allLit = false;
    }
    if (allDimmed || allLit) {
      final uniformColor = allDimmed ? dimmedColor : litColor;
      canvas.saveLayer(
        bounds,
        Paint()..colorFilter = ColorFilter.mode(uniformColor, BlendMode.srcIn),
      );
      layout.textPainter.paint(canvas, Offset.zero);
      canvas.restore();
      return;
    }

    final dimPaint = Paint()..color = dimmedColor;
    final litPaint = Paint()
      ..color = litColor
      ..blendMode = BlendMode.src;

    canvas.saveLayer(bounds, Paint());
    layout.textPainter.paint(canvas, Offset.zero);
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcIn);
    canvas.drawRect(bounds, dimPaint);

    for (final word in layout.words) {
      if (now <= word.startTime) continue;

      if (now >= word.endTime) {
        for (final rect in word.rects) {
          canvas.drawRect(rect, litPaint);
        }
        continue;
      }

      final spanMicros = (word.endTime - word.startTime).inMicroseconds;
      final progress = spanMicros > 0
          ? ((now - word.startTime).inMicroseconds / spanMicros).clamp(0.0, 1.0)
          : 1.0;

      if (word.totalWidth <= 0) continue;
      var cursor = 0.0;
      final targetX = word.totalWidth * progress;
      for (final rect in word.rects) {
        final w = rect.width;
        if (w <= 0) continue;
        final boxProgress = ((targetX - cursor) / w).clamp(0.0, 1.0);
        cursor += w;
        if (boxProgress <= 0.0) continue;
        if (boxProgress >= 1.0) {
          canvas.drawRect(rect, litPaint);
          continue;
        }

        final feather = math.min(22.0, math.max(8.0, w * 0.45));
        final sweepEdge = rect.left + (w + feather) * boxProgress;
        final litStop = ((sweepEdge - feather - rect.left) / w).clamp(0.0, 1.0);
        final fadeStop = ((sweepEdge - rect.left) / w).clamp(0.0, 1.0);

        final sweepPaint = Paint()
          ..blendMode = BlendMode.src
          ..shader = LinearGradient(
            colors: [litColor, litColor, dimmedColor],
            stops: [0.0, litStop, fadeStop],
          ).createShader(rect);
        canvas.drawRect(rect, sweepPaint);
      }
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WordTimedPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.positionListenable != positionListenable ||
      oldDelegate.fixedPosition != fixedPosition ||
      oldDelegate.offset != offset ||
      oldDelegate.litColor != litColor ||
      oldDelegate.dimmedColor != dimmedColor;
}

typedef _CachedWordBox = ({
  Duration startTime,
  Duration endTime,
  List<Rect> rects,
  double totalWidth,
});

final class _WordTimedLayout {
  _WordTimedLayout._({
    required this.line,
    required this.style,
    required this.textAlign,
    required this.textDirection,
    required this.textScaler,
    required this.maxWidth,
    required this.textPainter,
    required this.words,
  });

  factory _WordTimedLayout.build({
    required LyricsLine line,
    required TextStyle style,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: line.text,
        style: style.copyWith(color: Colors.white),
      ),
      textAlign: textAlign,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout(minWidth: maxWidth, maxWidth: maxWidth);

    final words = <_CachedWordBox>[];
    var charOffset = 0;
    for (final word in line.words) {
      final charStart = charOffset;
      final charEnd = (charStart + word.text.length).clamp(0, line.text.length);
      charOffset = charEnd;

      final boxes = textPainter.getBoxesForSelection(
        TextSelection(baseOffset: charStart, extentOffset: charEnd),
      );
      final rects = <Rect>[];
      var totalWidth = 0.0;
      for (final box in boxes) {
        final rect = Rect.fromLTRB(box.left - 0.5, box.top - 2, box.right + 0.5, box.bottom + 2);
        if (rect.width > 0 && rect.height > 0) {
          rects.add(rect);
          totalWidth += rect.width;
        }
      }

      final fallbackDuration = Duration(
        milliseconds: (word.text.trim().length * 90).clamp(280, 900),
      );
      final endTime = word.endTime ?? (word.startTime + fallbackDuration);

      words.add((
        startTime: word.startTime,
        endTime: endTime > word.startTime ? endTime : word.startTime + fallbackDuration,
        rects: rects,
        totalWidth: totalWidth,
      ));
    }

    return _WordTimedLayout._(
      line: line,
      style: style,
      textAlign: textAlign,
      textDirection: textDirection,
      textScaler: textScaler,
      maxWidth: maxWidth,
      textPainter: textPainter,
      words: words,
    );
  }

  final LyricsLine line;
  final TextStyle style;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final double maxWidth;
  final TextPainter textPainter;
  final List<_CachedWordBox> words;

  Size get size => textPainter.size;

  bool matches({
    required LyricsLine line,
    required TextStyle style,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    return this.line == line &&
        this.style == style &&
        this.textAlign == textAlign &&
        this.textDirection == textDirection &&
        this.textScaler == textScaler &&
        (this.maxWidth - maxWidth).abs() < 0.01;
  }

  void dispose() => textPainter.dispose();
}
