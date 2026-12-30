import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Resolves horizontal alignment for [voice] relative to the user's chosen [baseAlign].
TextAlign resolveVoiceAlign(TextAlign baseAlign, LyricsVoice voice) => switch ((baseAlign, voice)) {
  (TextAlign.left, LyricsVoice.opposite) => TextAlign.right,
  (TextAlign.right, LyricsVoice.opposite) => TextAlign.left,
  (final align, _) => align,
};

/// Constrains primary/opposite duet lines to an 80% lane when not centered.
Widget wrapDuetLane({
  required Widget child,
  required bool hasDuet,
  required TextAlign baseAlign,
  required TextAlign effectiveAlign,
  required LyricsVoice voice,
}) {
  if (!hasDuet || baseAlign == TextAlign.center || voice == LyricsVoice.group) {
    return child;
  }
  return Align(
    alignment: effectiveAlign == TextAlign.right ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(widthFactor: 0.80, child: child),
  );
}

/// Fixed-height 3-dot countdown slot shown during qualifying instrumental gaps.
class const InstrumentalDotsSlot({
  super.key,
  required final LyricsInstrumentalGap gap,
  required final bool visible,
  required final ValueListenable<Duration> positionListenable,
  required final Duration offset,
  required final TextAlign textAlign,
  required final LyricsLine upcomingLine,
  required final bool hasDuet,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final effectiveTextAlign = resolveVoiceAlign(textAlign, upcomingLine.voice);
    final dotColor = Theme.of(context).colorScheme.onSurface;

    final content = SizedBox(
      height: 36,
      child: visible
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: CustomPaint(
                painter: _InstrumentalDotsPainter(
                  gap: gap,
                  positionListenable: positionListenable,
                  offset: offset,
                  textAlign: effectiveTextAlign,
                  color: dotColor,
                ),
                child: const SizedBox.expand(),
              ),
            )
          : null,
    );

    return wrapDuetLane(
      child: content,
      hasDuet: hasDuet,
      baseAlign: textAlign,
      effectiveAlign: effectiveTextAlign,
      voice: upcomingLine.voice,
    );
  }
}

class _InstrumentalDotsPainter extends CustomPainter {
  _InstrumentalDotsPainter({
    required this.gap,
    required this.positionListenable,
    required this.offset,
    required this.textAlign,
    required this.color,
  }) : super(repaint: positionListenable);

  static const int _dotCount = 3;
  static const double _baseRadius = 4.5;
  static const double _dotGap = 11.0;
  static const Duration _entryWindow = Duration(milliseconds: 250);
  static const Duration _exitWindow = Duration(milliseconds: 350);

  final LyricsInstrumentalGap gap;
  final ValueListenable<Duration> positionListenable;
  final Duration offset;
  final TextAlign textAlign;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final now = positionListenable.value - offset;
    final totalMicros = (gap.endTime - gap.startTime).inMicroseconds;
    if (totalMicros <= 0) return;

    final elapsed = now - gap.startTime;
    final remaining = gap.endTime - now;
    if (elapsed.isNegative || remaining.isNegative) return;

    final progress = (elapsed.inMicroseconds / totalMicros).clamp(0.0, 1.0);
    final entryScale = elapsed < _entryWindow
        ? (elapsed.inMicroseconds / _entryWindow.inMicroseconds).clamp(0.0, 1.0)
        : 1.0;
    final exitScale = remaining < _exitWindow
        ? (remaining.inMicroseconds / _exitWindow.inMicroseconds).clamp(0.0, 1.0)
        : 1.0;
    final fadeScale = entryScale < exitScale ? entryScale : exitScale;
    if (fadeScale <= 0.0) return;

    final totalWidth = _dotCount * (_baseRadius * 2) + (_dotCount - 1) * _dotGap;
    final startX = switch (textAlign) {
      TextAlign.right => size.width - totalWidth + _baseRadius,
      TextAlign.center => (size.width - totalWidth) / 2 + _baseRadius,
      _ => _baseRadius,
    };
    final centerY = size.height / 2;
    final paint = Paint()..isAntiAlias = true;

    for (var i = 0; i < _dotCount; i++) {
      final slotStart = i / _dotCount;
      final dotProgress = ((progress - slotStart) * _dotCount).clamp(0.0, 1.0);
      final alpha = (0.24 + (0.68 * dotProgress)) * fadeScale;

      paint.color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
      canvas.drawCircle(
        Offset(startX + i * (_baseRadius * 2 + _dotGap), centerY),
        _baseRadius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_InstrumentalDotsPainter oldDelegate) =>
      oldDelegate.gap != gap ||
      oldDelegate.positionListenable != positionListenable ||
      oldDelegate.offset != offset ||
      oldDelegate.textAlign != textAlign ||
      oldDelegate.color != color;
}

// ====== Bottom Bar ===============================================================================

class const LyricsBottomBar({
  super.key,
  required final bool blurEnabled,
  required final LyricsAlignment alignment,
  required final int offsetMs,
  required final ValueChanged<bool> onPopoverVisibilityChanged,
  required final ValueChanged<int>? onAdjustOffset,
  required final VoidCallback? onResetOffset,
  required final VoidCallback? onScrollToActive,
  required final ValueChanged<LyricsAlignment> onAlignmentChanged,
  required final VoidCallback onToggleBlur,
  final PopoverController? offsetPopoverController,
  final PopoverController? sourcePopoverController,
  required final Widget Function(BuildContext context, PopoverController controller)?
  sourcePopoverBuilder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final disabledColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.35);
    final popoverButtonStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    const popoverButtonConstraints = BoxConstraints.tightFor(width: 28, height: 28);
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
            padding: const EdgeInsets.all(4),
            onVisibilityChanged: onPopoverVisibilityChanged,
            anchorBuilder: (_, controller, _) => IconButton(
              onPressed: controller.toggle,
              color: controller.isShowing ? colorScheme.primary : colorScheme.onSurfaceVariant,
              icon: Icon(alignmentIcon),
              iconSize: 16,
              tooltip: 'Lyrics alignment',
              visualDensity: .compact,
            ),
            popoverBuilder: (_, _) => Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                for (final (value, icon, tooltip) in const [
                  (LyricsAlignment.left, LucideIcons.alignLeft, 'Align left'),
                  (LyricsAlignment.center, LucideIcons.alignCenter, 'Align center'),
                  (LyricsAlignment.right, LucideIcons.alignRight, 'Align right'),
                ])
                  IconButton(
                    onPressed: () => onAlignmentChanged(value),
                    color: alignment == value ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    icon: Icon(icon),
                    iconSize: 16,
                    tooltip: tooltip,
                    padding: EdgeInsets.zero,
                    constraints: popoverButtonConstraints,
                    style: popoverButtonStyle,
                  ),
              ],
            ),
          ),
          Popover(
            controller: offsetPopoverController,
            preferredAlignment: .center,
            preferAbove: true,
            padding: const EdgeInsets.all(4),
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
              spacing: 2,
              children: [
                IconButton(
                  onPressed: onAdjustOffset == null ? null : () => onAdjustOffset!(-100),
                  color: colorScheme.onSurfaceVariant,
                  disabledColor: disabledColor,
                  icon: const Icon(LucideIcons.minus),
                  iconSize: 14,
                  tooltip: 'Show 0.1s earlier',
                  padding: EdgeInsets.zero,
                  constraints: popoverButtonConstraints,
                  style: popoverButtonStyle,
                ),
                offsetReadout,
                IconButton(
                  onPressed: onAdjustOffset == null ? null : () => onAdjustOffset!(100),
                  color: colorScheme.onSurfaceVariant,
                  disabledColor: disabledColor,
                  icon: const Icon(LucideIcons.plus),
                  iconSize: 14,
                  tooltip: 'Delay by 0.1s',
                  padding: EdgeInsets.zero,
                  constraints: popoverButtonConstraints,
                  style: popoverButtonStyle,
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
          Popover(
            controller: sourcePopoverController,
            preferredAlignment: .center,
            preferAbove: true,
            padding: const EdgeInsets.all(8),
            onVisibilityChanged: onPopoverVisibilityChanged,
            anchorBuilder: (_, controller, _) => IconButton(
              onPressed: sourcePopoverBuilder == null ? null : controller.toggle,
              color: controller.isShowing ? colorScheme.primary : colorScheme.onSurfaceVariant,
              disabledColor: disabledColor,
              icon: const Icon(LucideIcons.fileText),
              iconSize: 16,
              tooltip: 'Lyrics source',
              visualDensity: .compact,
            ),
            popoverBuilder: sourcePopoverBuilder ?? (_, _) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

// ====== Empty / Status State =====================================================================

class const LyricsMessageState({
  super.key,
  required final String message,
  final String? actionLabel,
  final VoidCallback? onAction,
}) extends StatelessWidget {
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
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onAction,
              icon: const Icon(LucideIcons.search, size: 15),
              label: Text(actionLabel!),
              style: TextButton.styleFrom(visualDensity: .compact),
            ),
          ],
        ],
      ),
    );
  }
}

// ====== Scroll Container & Viewport Culling ======================================================

/// Scrollable lyrics container with hidden scrollbars and a responsive top/bottom fade mask.
///
/// Applies matching vertical scroll padding so the first and last lines can scroll clear of the
/// fade zone, while forwarding [child] unchanged through [LayoutBuilder] so viewport resizes never
/// rebuild the lyrics subtree.
class const LyricsScrollView({
  super.key,
  final ScrollController? controller,
  final double horizontalPadding = 12.0,
  required final Widget child,
}) extends StatelessWidget {
  static const double _fraction = 0.1;
  static const double _minHeight = 16.0;
  static const double _maxHeight = 128.0;

  static double _fadeHeightFor(double height) {
    if (!height.isFinite || height <= 0) return _minHeight;
    return (height * _fraction)
        .clamp(_minHeight, _maxHeight)
        .clamp(0.0, height * 0.45)
        .floorToDouble();
  }

  static Shader _createFadeShader(Rect bounds) {
    final fadeHeight = _fadeHeightFor(bounds.height);
    final stop = bounds.height > 0 ? (fadeHeight / bounds.height).clamp(0.0, 0.45) : 0.0;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
      stops: [0.0, stop, 1.0 - stop, 1.0],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: _createFadeShader,
        child: LayoutBuilder(
          builder: (_, constraints) => SingleChildScrollView(
            controller: controller,
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: _fadeHeightFor(constraints.maxHeight),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Vertical full-width column for [SingleChildScrollView] that keeps every child mounted and laid
/// out (preserving [Scrollable.ensureVisible] targets) while skipping painting children outside
/// the visible viewport plus [cacheExtent].
class const ViewportCulledColumn({
  super.key,
  final double cacheExtent = 128.0,
  required super.children,
}) extends MultiChildRenderObjectWidget {
  @override
  RenderFlex createRenderObject(BuildContext context) {
    return _RenderViewportCulledColumn(cacheExtent: cacheExtent);
  }

  @override
  void updateRenderObject(BuildContext context, RenderFlex renderObject) {
    (renderObject as _RenderViewportCulledColumn).cacheExtent = cacheExtent;
  }
}

class _RenderViewportCulledColumn({required var double _cacheExtent}) extends RenderFlex {
  this : super(direction: Axis.vertical, crossAxisAlignment: CrossAxisAlignment.stretch);

  set cacheExtent(double value) {
    if (_cacheExtent == value) return;
    _cacheExtent = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final clipRect = context.estimatedBounds;
    if (!clipRect.top.isFinite || !clipRect.bottom.isFinite) {
      super.paint(context, offset);
      return;
    }

    final visibleTop = clipRect.top - offset.dy - _cacheExtent;
    final visibleBottom = clipRect.bottom - offset.dy + _cacheExtent;

    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as FlexParentData;
      final childTop = pd.offset.dy;
      if (childTop + child.size.height >= visibleTop) {
        if (childTop > visibleBottom) break;
        context.paintChild(child, pd.offset + offset);
      }
      child = pd.nextSibling;
    }
  }
}
