import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';

// ====== Drag Primitives ==========================================================================

/// [Draggable] variant requiring a small pointer movement threshold (`8px`) before initiating a
/// drag, preventing 1px mouse jitter during fast clicks from starting accidental drags.
class const LayoutDraggable<T extends Object>({
  super.key,
  required super.child,
  required super.feedback,
  super.data,
  super.childWhenDragging,
  super.dragAnchorStrategy,
  super.onDragStarted,
  super.onDragCompleted,
  super.onDraggableCanceled,
}) extends Draggable<T> {
  static const double _dragThreshold = 8.0;

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      _ThresholdMultiDragGestureRecognizer(debugOwner: this)..onStart = onStart;
}

class _ThresholdMultiDragGestureRecognizer({required super.debugOwner})
    extends MultiDragGestureRecognizer {
  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _ThresholdPointerState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'threshold multidrag';
}

class _ThresholdPointerState(super.initialPosition, super.kind, super.gestureSettings)
    extends MultiDragPointerState {
  @override
  void checkForResolutionAfterMove() {
    assert(pendingDelta != null);
    final slop = math.max(LayoutDraggable._dragThreshold, computeHitSlop(kind, gestureSettings));
    if (pendingDelta!.distance > slop) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) => starter(initialPosition);
}

// ====== Drop Previews & Overlays =================================================================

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
          borderRadius: .circular(6),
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
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: .w600, color: colorScheme.onPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Half-plane or full-box docking overlay (`DOCK ...` or `SWAP WITH ...`) rendered over a
/// target container rect during a container drag.
class const ContainerBoxDropPreview({
  super.key,
  required final LayoutDropZone zone,
  required final String label,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (Alignment alignment, double widthFactor, double heightFactor) = switch (zone) {
      .left => (.centerLeft, 0.5, 1.0),
      .right => (.centerRight, 0.5, 1.0),
      .top => (.topCenter, 1.0, 0.5),
      .bottom => (.bottomCenter, 1.0, 0.5),
      .swap => (.center, 1.0, 1.0),
    };

    return IgnorePointer(
      child: Align(
        alignment: alignment,
        child: FractionallySizedBox(
          widthFactor: widthFactor,
          heightFactor: heightFactor,
          child: Container(
            alignment: .center,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.20),
              border: .all(color: colorScheme.primary, width: 2),
            ),
            child: Padding(
              padding: const .all(4),
              child: _DropLabelPill(label: label),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp 1D seam insertion line + floating pill rendered inside the root layout stack when
/// dragging a container between sibling panes of a [SplitContainer] or along a root edge.
class const ContainerSeamDropPreview({
  super.key,
  required final Rect seamRect,
  required final LayoutAxis axis,
  required final String label,
}) extends StatelessWidget {
  static const double _pillWidth = 192.0;
  static const double _pillHeight = 22.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isVerticalLine = axis == .horizontal;

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final canvasSize = constraints.biggest;
          final halfWidth = math.min(_pillWidth / 2, canvasSize.width / 2);
          final halfHeight = math.min(_pillHeight / 2, canvasSize.height / 2);
          final pillCenterX = seamRect.center.dx.clamp(
            halfWidth,
            math.max(halfWidth, canvasSize.width - halfWidth),
          );
          final pillCenterY = seamRect.center.dy.clamp(
            halfHeight,
            math.max(halfHeight, canvasSize.height - halfHeight),
          );

          return Stack(
            clipBehavior: .none,
            children: [
              Positioned.fromRect(
                rect: seamRect,
                child: CustomPaint(
                  painter: _SeamLinePainter(
                    isVertical: isVerticalLine,
                    color: colorScheme.primary,
                    haloColor: colorScheme.surface.withValues(alpha: 0.9),
                  ),
                ),
              ),
              Positioned(
                left: pillCenterX - _pillWidth / 2,
                top: pillCenterY - _pillHeight / 2,
                width: _pillWidth,
                height: _pillHeight,
                child: Center(child: _DropLabelPill(label: label)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class const _DropLabelPill({required final String label}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const .symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: .circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: .ellipsis,
        style: TextStyle(
          fontFamily: 'jetbrains_mono',
          fontSize: 9.5,
          fontWeight: .w700,
          color: colorScheme.onPrimary,
        ),
      ),
    );
  }
}

class const _SeamLinePainter({
  required final bool isVertical,
  required final Color color,
  required final Color haloColor,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const capRadius = 3.5;
    final p1 = isVertical ? Offset(size.width / 2, capRadius) : Offset(capRadius, size.height / 2);
    final p2 = isVertical
        ? Offset(size.width / 2, math.max(capRadius, size.height - capRadius))
        : Offset(math.max(capRadius, size.width - capRadius), size.height / 2);

    final haloLine = Paint()
      ..color = haloColor
      ..style = .stroke
      ..strokeWidth = 5.5
      ..strokeCap = .round;
    final haloDot = Paint()..color = haloColor;
    canvas.drawLine(p1, p2, haloLine);
    canvas.drawCircle(p1, capRadius + 1.5, haloDot);
    canvas.drawCircle(p2, capRadius + 1.5, haloDot);

    final line = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 3.0
      ..strokeCap = .round;
    final dot = Paint()..color = color;
    canvas.drawLine(p1, p2, line);
    canvas.drawCircle(p1, capRadius, dot);
    canvas.drawCircle(p2, capRadius, dot);
  }

  @override
  bool shouldRepaint(_SeamLinePainter oldDelegate) =>
      isVertical != oldDelegate.isVertical ||
      color != oldDelegate.color ||
      haloColor != oldDelegate.haloColor;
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
      ..style = .stroke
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
      final rrect = RRect.fromRectAndRadius(rect, .circular(effectiveRadius));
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
        ..arcTo(.fromLTWH(rect.left, rect.top, diameter, diameter), math.pi, math.pi / 2, true)
        ..arcTo(
          .fromLTWH(rect.right - diameter, rect.top, diameter, diameter),
          -math.pi / 2,
          math.pi / 2,
          true,
        )
        ..arcTo(
          .fromLTWH(rect.right - diameter, rect.bottom - diameter, diameter, diameter),
          0.0,
          math.pi / 2,
          true,
        )
        ..arcTo(
          .fromLTWH(rect.left, rect.bottom - diameter, diameter, diameter),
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
    final isHorizontal = axis == .horizontal;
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
        glowRect = .fromLTWH(left, 0, width, size.height);
        begin = before ? .centerLeft : .centerRight;
        end = before ? .centerRight : .centerLeft;
      } else {
        final top = before ? pos : math.max(0.0, pos - glowExtent);
        final height = before ? math.min(glowExtent, size.height - pos) : pos - top;
        glowRect = .fromLTWH(0, top, size.width, height);
        begin = before ? .topCenter : .bottomCenter;
        end = before ? .bottomCenter : .topCenter;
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
      ..style = .stroke
      ..strokeWidth = 4.5
      ..strokeCap = .round;
    final haloDotPaint = Paint()..color = haloColor;
    canvas.drawLine(p1, p2, haloLinePaint);
    canvas.drawCircle(p1, capRadius + 1.2, haloDotPaint);
    canvas.drawCircle(p2, capRadius + 1.2, haloDotPaint);

    // Barbell line + circular end-caps.
    final linePaint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 2.5
      ..strokeCap = .round;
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
