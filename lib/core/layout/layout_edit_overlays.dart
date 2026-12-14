import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';

/// Floating feedback pill shown under the pointer while dragging a container node.
class const ContainerDragFeedback({super.key, required final String label})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const .symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.primary,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: .min,
          children: [
            Icon(LucideIcons.move, size: 13, color: colorScheme.onPrimary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'jetbrains_mono',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colorScheme.onPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Half-plane or full-box docking overlay (`DOCK LEFT/RIGHT/TOP/BOTTOM` or `SWAP`) painted
/// over a target container during a container drag.
class const ContainerDropPreview({super.key, required final LayoutDropZone zone})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (alignment, widthFactor, heightFactor) = switch (zone) {
      LayoutDropZone.left => (Alignment.centerLeft, 0.5, 1.0),
      LayoutDropZone.right => (Alignment.centerRight, 0.5, 1.0),
      LayoutDropZone.top => (Alignment.topCenter, 1.0, 0.5),
      LayoutDropZone.bottom => (Alignment.bottomCenter, 1.0, 0.5),
      LayoutDropZone.swap => (Alignment.center, 1.0, 1.0),
    };

    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          alignment: alignment,
          child: FractionallySizedBox(
            widthFactor: widthFactor,
            heightFactor: heightFactor,
            child: Container(
              alignment: .center,
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.22),
                border: Border.all(color: colorScheme.primary, width: 2),
              ),
              child: Container(
                padding: const .symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  zone == LayoutDropZone.swap ? 'SWAP' : 'DOCK ${zone.name.toUpperCase()}',
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints either a solid or dashed rectangular/rounded outline frame with a fill tint.
///
/// Used for both outer sharp container hover outlines (`inset: 0, radius: 0`) and
/// inset rounded widget hover/selection outlines (`inset: 2.5, radius: 3.0`).
class const OutlineFramePainter({
  required final Color color,
  required final Color fillColor,
  required final bool dashed,
  final double strokeWidth = 1.5,
  final double inset = 0.0,
  final double radius = 0.0,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2) return;

    final isOuterSharp = inset <= 0.0 && radius <= 0.0;
    final double effectiveInset;
    if (isOuterSharp) {
      effectiveInset = strokeWidth / 2;
    } else {
      final minSide = math.min(size.width, size.height);
      effectiveInset = math.min(inset, math.max(0.5, (minSide - strokeWidth * 2) / 4));
    }

    final rect = Rect.fromLTWH(
      effectiveInset,
      effectiveInset,
      math.max(0.0, size.width - effectiveInset * 2),
      math.max(0.0, size.height - effectiveInset * 2),
    );
    if (rect.width <= 0 || rect.height <= 0) return;

    final fillPaint = Paint()..color = fillColor;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final double effectiveRadius;
    if (isOuterSharp) {
      effectiveRadius = 0.0;
      canvas.drawRect(Offset.zero & size, fillPaint);
      if (!dashed) {
        canvas.drawRect(rect, strokePaint);
        return;
      }
    } else {
      effectiveRadius = math.min(radius, math.min(rect.width, rect.height) / 2);
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(effectiveRadius));
      canvas.drawRRect(rrect, fillPaint);
      if (!dashed) {
        canvas.drawRRect(rrect, strokePaint);
        return;
      }
    }

    // Build all dashes into a single Path analytically instead of PathMetrics.extractPath() in a
    // loop, avoiding hundreds of Path allocations and GPU draw calls on large panels.
    canvas.drawPath(_buildDashedRectPath(rect, effectiveRadius), strokePaint);
  }

  static Path _buildDashedRectPath(Rect rect, double radius) {
    const dashLength = 4.0;
    const gapLength = 3.0;
    const step = dashLength + gapLength;

    final path = Path();

    void addHorizontalDashes(double startX, double endX, double y) {
      final length = endX - startX;
      if (length <= 0) return;
      for (var d = 0.0; d < length; d += step) {
        final next = math.min(d + dashLength, length);
        path
          ..moveTo(startX + d, y)
          ..lineTo(startX + next, y);
      }
    }

    void addVerticalDashes(double x, double startY, double endY) {
      final length = endY - startY;
      if (length <= 0) return;
      for (var d = 0.0; d < length; d += step) {
        final next = math.min(d + dashLength, length);
        path
          ..moveTo(x, startY + d)
          ..lineTo(x, startY + next);
      }
    }

    addHorizontalDashes(rect.left + radius, rect.right - radius, rect.top);
    addHorizontalDashes(rect.left + radius, rect.right - radius, rect.bottom);
    addVerticalDashes(rect.left, rect.top + radius, rect.bottom - radius);
    addVerticalDashes(rect.right, rect.top + radius, rect.bottom - radius);

    if (radius > 0.0) {
      final diameter = radius * 2;
      path
        ..arcTo(Rect.fromLTWH(rect.left, rect.top, diameter, diameter), math.pi, math.pi / 2, true)
        ..arcTo(
          Rect.fromLTWH(rect.right - diameter, rect.top, diameter, diameter),
          -math.pi / 2,
          math.pi / 2,
          true,
        )
        ..arcTo(
          Rect.fromLTWH(rect.right - diameter, rect.bottom - diameter, diameter, diameter),
          0.0,
          math.pi / 2,
          true,
        )
        ..arcTo(
          Rect.fromLTWH(rect.left, rect.bottom - diameter, diameter, diameter),
          math.pi / 2,
          math.pi / 2,
          true,
        );
    }

    return path;
  }

  @override
  bool shouldRepaint(OutlineFramePainter oldDelegate) =>
      color != oldDelegate.color ||
      fillColor != oldDelegate.fillColor ||
      dashed != oldDelegate.dashed ||
      strokeWidth != oldDelegate.strokeWidth ||
      inset != oldDelegate.inset ||
      radius != oldDelegate.radius;
}

/// Paints a 1D barbell insertion caret with circular end-caps, a contrast halo,
/// and a soft directional glow on the active drop side.
class const WidgetInsertionCaretPainter({
  required final LayoutAxis axis,
  required final bool before,
  required final bool isOuterEdge,
  required final Color color,
  required final Color haloColor,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2) return;
    final isHorizontal = axis == LayoutAxis.horizontal;
    final mainExtent = isHorizontal ? size.width : size.height;
    final crossExtent = isHorizontal ? size.height : size.width;

    final lineOffset = isOuterEdge ? math.min(4.5, mainExtent * 0.22) : 1.5;
    final pos = before ? lineOffset : (mainExtent - lineOffset);

    // Directional gradient fade on the drop side so before vs after reads immediately.
    final glowExtent = math.min(18.0, mainExtent * 0.45);
    if (glowExtent > 1.0) {
      final Rect glowRect;
      final Alignment begin;
      final Alignment end;
      if (isHorizontal) {
        final left = before ? pos : math.max(0.0, pos - glowExtent);
        final width = before ? math.min(glowExtent, size.width - pos) : pos - left;
        glowRect = Rect.fromLTWH(left, 0, width, size.height);
        begin = before ? Alignment.centerLeft : Alignment.centerRight;
        end = before ? Alignment.centerRight : Alignment.centerLeft;
      } else {
        final top = before ? pos : math.max(0.0, pos - glowExtent);
        final height = before ? math.min(glowExtent, size.height - pos) : pos - top;
        glowRect = Rect.fromLTWH(0, top, size.width, height);
        begin = before ? Alignment.topCenter : Alignment.bottomCenter;
        end = before ? Alignment.bottomCenter : Alignment.topCenter;
      }
      if (glowRect.width > 0 && glowRect.height > 0) {
        final glowPaint = Paint()
          ..shader = LinearGradient(
            begin: begin,
            end: end,
            colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.0)],
          ).createShader(glowRect);
        canvas.drawRect(glowRect, glowPaint);
      }
    }

    // Barbell caret endpoints inset cleanly along the cross axis.
    final capRadius = math.min(3.0, math.max(1.8, crossExtent * 0.16));
    final crossPad = math.min(capRadius + 1.5, crossExtent * 0.25);
    final startCross = crossPad;
    final endCross = math.max(startCross, crossExtent - crossPad);
    final p1 = isHorizontal ? Offset(pos, startCross) : Offset(startCross, pos);
    final p2 = isHorizontal ? Offset(pos, endCross) : Offset(endCross, pos);

    // Contrast halo behind the caret so it reads cleanly over icons, art, and dark surfaces.
    final haloLinePaint = Paint()
      ..color = haloColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    final haloDotPaint = Paint()..color = haloColor;
    canvas.drawLine(p1, p2, haloLinePaint);
    canvas.drawCircle(p1, capRadius + 1.2, haloDotPaint);
    canvas.drawCircle(p2, capRadius + 1.2, haloDotPaint);

    // Barbell line + circular end-caps.
    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()..color = color;
    canvas.drawLine(p1, p2, linePaint);
    canvas.drawCircle(p1, capRadius, dotPaint);
    canvas.drawCircle(p2, capRadius, dotPaint);
  }

  @override
  bool shouldRepaint(WidgetInsertionCaretPainter oldDelegate) =>
      axis != oldDelegate.axis ||
      before != oldDelegate.before ||
      isOuterEdge != oldDelegate.isOuterEdge ||
      color != oldDelegate.color ||
      haloColor != oldDelegate.haloColor;
}

/// Progressive top-left badge on a [GroupContainer] in edit mode:
/// shows full `Row · fit`, short `Row`, or grip-only depending on [availableWidth],
/// supports click-to-select, and serves as the container drag handle when [canDrag] is true.
class const ContainerTagBadge({
  super.key,
  required final GroupContainer group,
  required final bool isSelected,
  required final bool isHovered,
  required final bool canDrag,
  required final double availableWidth,
  required final bool hasCursorOverride,
  required final VoidCallback onSelect,
  required final ValueChanged<bool> onHoverChanged,
  required final VoidCallback onDragStarted,
  required final VoidCallback onDragEnded,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isHorizontal = group.axis == LayoutAxis.horizontal;
    final shortTag = isHorizontal ? 'Row' : 'Col';
    final fullTag = '$shortTag · ${group.size.shortLabel}';
    final fullDescriptor = (group.name != null && group.name!.isNotEmpty)
        ? '${group.name} · $fullTag'
        : fullTag;

    final baseWidth = canDrag ? 21.0 : 10.0;
    final estimatedFullWidth = baseWidth + fullTag.length * 5.8 + 4.0;
    final estimatedShortWidth = baseWidth + shortTag.length * 5.8 + 4.0;

    final String? displayLabel;
    if (availableWidth >= estimatedFullWidth) {
      displayLabel = fullTag;
    } else if (availableWidth >= estimatedShortWidth || !canDrag) {
      displayLabel = shortTag;
    } else {
      displayLabel = null;
    }

    final badgeBg = isSelected
        ? colorScheme.primary
        : isHovered
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHigh;
    final badgeFg = isSelected
        ? colorScheme.onPrimary
        : isHovered
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;

    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      padding: displayLabel == null
          ? const .symmetric(horizontal: 3, vertical: 3)
          : const .symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: const BorderRadius.only(bottomRight: Radius.circular(4)),
        border: isHovered && !isSelected
            ? Border(
                right: BorderSide(color: colorScheme.primary.withValues(alpha: 0.75)),
                bottom: BorderSide(color: colorScheme.primary.withValues(alpha: 0.75)),
              )
            : null,
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          if (canDrag) ...[
            Icon(LucideIcons.gripVertical, size: 9, color: badgeFg),
            if (displayLabel != null) const SizedBox(width: 2),
          ],
          if (displayLabel != null)
            Flexible(
              child: Text(
                displayLabel,
                maxLines: 1,
                softWrap: false,
                overflow: .ellipsis,
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: badgeFg,
                ),
              ),
            ),
        ],
      ),
    );

    final interactiveBadge = MouseRegion(
      cursor: hasCursorOverride
          ? MouseCursor.defer
          : (canDrag ? SystemMouseCursors.grab : SystemMouseCursors.click),
      onEnter: (_) => onHoverChanged(true),
      onExit: (_) => onHoverChanged(false),
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onSelect, child: badge),
    );

    if (!canDrag) {
      return Tooltip(
        message: '$fullDescriptor — Click to select container',
        waitDuration: const Duration(milliseconds: 500),
        child: interactiveBadge,
      );
    }

    return Tooltip(
      message: '$fullDescriptor — Click to select · Drag to move or swap',
      waitDuration: const Duration(milliseconds: 500),
      child: Draggable<LayoutNodeDragPayload>(
        data: LayoutNodeDragPayload(nodeId: group.id, label: fullTag),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: onDragStarted,
        // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
        onDragCompleted: onDragEnded,
        onDraggableCanceled: (_, _) => onDragEnded(),
        feedback: ContainerDragFeedback(label: fullDescriptor),
        child: interactiveBadge,
      ),
    );
  }
}
