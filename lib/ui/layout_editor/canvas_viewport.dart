import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';

/// Immutable zoom and pan state for a [CanvasViewport].
@immutable
class const CanvasViewportState({final double scale = 1.0, final Offset offset = Offset.zero}) {
  bool get isTransformed => (scale - 1.0).abs() > 0.001 || offset != Offset.zero;
  bool get canZoomIn => scale < CanvasViewportController.maxScale - 0.001;
  bool get canZoomOut => scale > CanvasViewportController.minScale + 0.001;
  int get zoomPercent => (scale * 100).round();

  Matrix4 toMatrix4() =>
      Matrix4.diagonal3Values(scale, scale, 1.0)..setTranslationRaw(offset.dx, offset.dy, 0.0);

  @override
  bool operator ==(Object other) =>
      other is CanvasViewportState && other.scale == scale && other.offset == offset;

  @override
  int get hashCode => Object.hash(scale, offset);
}

/// Controller for zooming and panning an editor canvas around a focal point.
class CanvasViewportController extends ValueNotifier<CanvasViewportState> {
  CanvasViewportController() : super(const CanvasViewportState());

  static const double minScale = 0.25;
  static const double maxScale = 3.0;
  static const List<double> zoomPresets = [
    0.25,
    0.33,
    0.5,
    0.67,
    0.75,
    0.9,
    1.0,
    1.1,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
    3.0,
  ];

  Size _viewportSize = Size.zero;
  bool _disposed = false;

  double get scale => value.scale;
  Offset get offset => value.offset;
  bool get isTransformed => value.isTransformed;

  Offset get _viewportCenter => Offset(_viewportSize.width / 2, _viewportSize.height / 2);

  Offset get _centeredOffset => Offset(
    _viewportSize.width * (1.0 - value.scale) / 2.0,
    _viewportSize.height * (1.0 - value.scale) / 2.0,
  );

  /// Whether the artboard center currently aligns with the viewport center.
  bool get isCentered {
    final target = _centeredOffset;
    return (value.offset.dx - target.dx).abs() <= 0.5 && (value.offset.dy - target.dy).abs() <= 0.5;
  }

  /// Records the current viewport size so zoom focal points and pan clamping stay accurate.
  void attachViewportSize(Size size) {
    if (_viewportSize == size) return;
    final wasCentered = isCentered;
    _viewportSize = size;
    if (wasCentered != isCentered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && hasListeners) notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Zooms to [targetScale], keeping [focalPoint] (in viewport coordinates) stationary.
  void zoomTo(double targetScale, {Offset? focalPoint}) {
    final nextScale = targetScale.clamp(minScale, maxScale).toDouble();
    final oldScale = value.scale;
    if ((nextScale - oldScale).abs() < 0.0001) return;

    final focal = focalPoint ?? _viewportCenter;
    final ratio = nextScale / oldScale;
    final rawOffset = focal - (focal - value.offset) * ratio;
    value = CanvasViewportState(scale: nextScale, offset: _clampOffset(rawOffset, nextScale));
  }

  /// Multiplies the current scale by [factor] around [focalPoint].
  void zoomBy(double factor, {Offset? focalPoint}) {
    if (factor <= 0 || !factor.isFinite) return;
    zoomTo(value.scale * factor, focalPoint: focalPoint);
  }

  /// Steps up to the next preset zoom level above the current scale.
  void zoomIn({Offset? focalPoint}) {
    final next = zoomPresets.firstWhere(
      (preset) => preset > value.scale + 0.001,
      orElse: () => maxScale,
    );
    zoomTo(next, focalPoint: focalPoint);
  }

  /// Steps down to the next preset zoom level below the current scale.
  void zoomOut({Offset? focalPoint}) {
    final next = zoomPresets.lastWhere(
      (preset) => preset < value.scale - 0.001,
      orElse: () => minScale,
    );
    zoomTo(next, focalPoint: focalPoint);
  }

  /// Translates the canvas by [delta] viewport pixels, clamped to keep the artboard reachable.
  void panBy(Offset delta) {
    if (delta == Offset.zero) return;
    final nextOffset = _clampOffset(value.offset + delta, value.scale);
    if (nextOffset == value.offset) return;
    value = CanvasViewportState(scale: value.scale, offset: nextOffset);
  }

  /// Recenters the artboard in the viewport while preserving the current zoom level.
  void center() {
    if (isCentered) return;
    value = CanvasViewportState(scale: value.scale, offset: _centeredOffset);
  }

  /// Resets zoom to 100% and pan to origin.
  void reset() {
    if (!value.isTransformed) return;
    value = const CanvasViewportState();
  }

  Offset _clampOffset(Offset raw, double scale) {
    if (_viewportSize.isEmpty) return raw;
    final scaledW = _viewportSize.width * scale;
    final scaledH = _viewportSize.height * scale;
    final marginX = math.min(80.0, scaledW * 0.5);
    final marginY = math.min(80.0, scaledH * 0.5);
    return Offset(
      raw.dx.clamp(marginX - scaledW, _viewportSize.width - marginX).toDouble(),
      raw.dy.clamp(marginY - scaledH, _viewportSize.height - marginY).toDouble(),
    );
  }
}

/// Interactive zoom & pan viewport for [EditorCanvas].
///
/// Supports:
/// - `Ctrl + Mouse Wheel` or trackpad pinch to zoom toward the pointer
/// - Mouse wheel (`Shift` for horizontal), trackpad two-finger pan, middle-mouse drag, or
///   `Space + Left-Drag` to pan without interfering with left-click selection or dragging
class const CanvasViewport({
  super.key,
  required final CanvasViewportController controller,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  final bool frameChildWhenTransformed = false,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<CanvasViewport> createState() => _CanvasViewportState();
}

class _CanvasViewportState extends State<CanvasViewport> {
  final _DotGridBuffers _gridBuffers = _DotGridBuffers();

  bool _pointerInside = false;
  bool _spacePressed = false;
  int? _panPointerId;
  Offset? _lastPanPosition;
  double _lastPanZoomScale = 1.0;

  bool get _isPanning => _panPointerId != null;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void didUpdateWidget(CanvasViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller && _isPanning) {
      _panPointerId = null;
      _lastPanPosition = null;
      _clearGlobalCursorPostFrame(oldWidget.onCursorOverrideChanged);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    if (_isPanning) {
      _clearGlobalCursorPostFrame(widget.onCursorOverrideChanged);
    }
    super.dispose();
  }

  void _clearGlobalCursorPostFrame(ValueChanged<MouseCursor?> onCursorOverrideChanged) {
    WidgetsBinding.instance.addPostFrameCallback((_) => onCursorOverrideChanged(null));
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space) return false;

    if (event is KeyDownEvent) {
      if (_pointerInside && !_spacePressed && !isEditableTextFocused()) {
        setState(() => _spacePressed = true);
        return true;
      }
      return false;
    }

    if (event is KeyUpEvent && _spacePressed) {
      setState(() => _spacePressed = false);
      return true;
    }

    return false;
  }

  void _startPan(int pointerId, Offset position) {
    setState(() {
      _panPointerId = pointerId;
      _lastPanPosition = position;
    });
    widget.onCursorOverrideChanged(SystemMouseCursors.grabbing);
  }

  void _endPan() {
    if (_panPointerId == null) return;
    setState(() {
      _panPointerId = null;
      _lastPanPosition = null;
      if (!_pointerInside) _spacePressed = false;
    });
    widget.onCursorOverrideChanged(null);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        if (HardwareKeyboard.instance.isControlPressed) {
          final dy = event.scrollDelta.dy;
          if (dy == 0) return;
          final clampedDelta = dy.clamp(-240.0, 240.0);
          final factor = math.exp(-clampedDelta * 0.0018);
          widget.controller.zoomBy(factor, focalPoint: event.localPosition);
        } else {
          final delta = HardwareKeyboard.instance.isShiftPressed && event.scrollDelta.dx == 0
              ? Offset(-event.scrollDelta.dy, 0)
              : Offset(-event.scrollDelta.dx, -event.scrollDelta.dy);
          widget.controller.panBy(delta);
        }
      });
    } else if (event is PointerScaleEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        widget.controller.zoomBy(event.scale, focalPoint: event.localPosition);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dotColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.24);
    final cachedArtboard = RepaintBoundary(child: widget.child);

    return MouseRegion(
      onEnter: (_) => _pointerInside = true,
      onExit: (_) {
        _pointerInside = false;
        if (_spacePressed && !_isPanning) {
          setState(() => _spacePressed = false);
        }
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: _handlePointerSignal,
        onPointerPanZoomStart: (_) => _lastPanZoomScale = 1.0,
        onPointerPanZoomUpdate: (event) {
          if (event.panDelta != Offset.zero) {
            widget.controller.panBy(event.panDelta);
          }
          if (event.scale > 0 && (event.scale - _lastPanZoomScale).abs() > 0.0001) {
            final ratio = event.scale / _lastPanZoomScale;
            _lastPanZoomScale = event.scale;
            widget.controller.zoomBy(ratio, focalPoint: event.localPosition);
          }
        },
        onPointerPanZoomEnd: (_) => _lastPanZoomScale = 1.0,
        onPointerDown: (event) {
          final isMiddle = (event.buttons & kMiddleMouseButton) != 0;
          final isSpacePrimary = _spacePressed && (event.buttons & kPrimaryMouseButton) != 0;
          if (isMiddle || isSpacePrimary) {
            _startPan(event.pointer, event.localPosition);
          }
        },
        onPointerMove: (event) {
          if (event.pointer != _panPointerId || _lastPanPosition == null) return;
          final delta = event.localPosition - _lastPanPosition!;
          _lastPanPosition = event.localPosition;
          widget.controller.panBy(delta);
        },
        onPointerUp: (event) {
          if (event.pointer == _panPointerId) _endPan();
        },
        onPointerCancel: (event) {
          if (event.pointer == _panPointerId) _endPan();
        },
        child: ClipRect(
          child: ColoredBox(
            color: colorScheme.surfaceContainerLowest,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _DotGridPainter(
                      controller: widget.controller,
                      dotColor: dotColor,
                      buffers: _gridBuffers,
                    ),
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final viewportSize = constraints.biggest;
                    widget.controller.attachViewportSize(viewportSize);

                    return ValueListenableBuilder<CanvasViewportState>(
                      valueListenable: widget.controller,
                      child: cachedArtboard,
                      builder: (context, state, artboard) {
                        final content = widget.frameChildWhenTransformed
                            ? DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colorScheme.surface,
                                  border: state.isTransformed
                                      ? Border.all(color: colorScheme.outlineVariant)
                                      : null,
                                  boxShadow: state.isTransformed
                                      ? [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.16),
                                            blurRadius: 20,
                                            offset: const Offset(0, 6),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: artboard,
                              )
                            : artboard;

                        return Transform(
                          transform: state.toMatrix4(),
                          alignment: Alignment.topLeft,
                          child: SizedBox.fromSize(size: viewportSize, child: content),
                        );
                      },
                    );
                  },
                ),
                if (_spacePressed || _isPanning)
                  MouseRegion(
                    cursor: _isPanning ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
                    child: const AbsorbPointer(child: ColoredBox(color: Colors.transparent)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable scratch coordinate buffers so [_DotGridPainter] does zero allocations per frame.
class _DotGridBuffers {
  final List<Float32List> _slots = [Float32List(0), Float32List(0)];

  Float32List acquire(int slot, int floatCount) {
    final buf = _slots[slot];
    if (buf.length >= floatCount) return buf;
    return _slots[slot] = Float32List(floatCount);
  }
}

/// Renders a zoom- and pan-aligned architectural dot grid directly from [CanvasViewportController].
///
/// Uses `super(repaint: controller)` to bypass widget rebuilds during continuous pan/zoom,
/// smooth power-of-2 LOD stepping to bound dot density when zoomed out, and batched
/// `Canvas.drawRawPoints` with reusable [Float32List] buffers (1–2 GPU draw calls per frame).
class _DotGridPainter extends CustomPainter {
  _DotGridPainter({required this.controller, required this.dotColor, required this.buffers})
    : super(repaint: controller);

  static const double _baseSpacing = 24.0;
  static const double _minScreenStep = 12.0;
  static const double _dotDiameter = 2.0;

  final CanvasViewportController controller;
  final Color dotColor;
  final _DotGridBuffers buffers;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final state = controller.value;
    final scale = state.scale;
    final offset = state.offset;

    var step = _baseSpacing * scale;
    var secondaryAlpha = 0.0;
    if (scale < 1.0) {
      // Power-of-2 LOD: keep step in [_minScreenStep, 2 * _minScreenStep) and smoothly fade
      // non-coarse dots from full opacity down to 0 as step approaches _minScreenStep.
      while (step < _minScreenStep) {
        step *= 2.0;
      }
      final fineT = ((step - _minScreenStep) / _minScreenStep).clamp(0.0, 1.0);
      if (fineT <= 0.02) {
        step *= 2.0;
      } else {
        secondaryAlpha = fineT;
      }
    }

    final firstIx = (-offset.dx / step).ceil();
    final lastIx = ((size.width - offset.dx) / step).floor();
    final firstIy = (-offset.dy / step).ceil();
    final lastIy = ((size.height - offset.dy) / step).floor();
    if (lastIx < firstIx || lastIy < firstIy) return;

    final floatCount = (lastIx - firstIx + 1) * (lastIy - firstIy + 1) * 2;
    final primaryBuf = buffers.acquire(0, floatCount);
    final paint = Paint()
      ..color = dotColor
      ..strokeWidth = _dotDiameter
      ..strokeCap = StrokeCap.square;

    if (secondaryAlpha == 0.0) {
      var idx = 0;
      for (var iy = firstIy; iy <= lastIy; iy++) {
        final y = iy * step + offset.dy;
        for (var ix = firstIx; ix <= lastIx; ix++) {
          primaryBuf[idx++] = ix * step + offset.dx;
          primaryBuf[idx++] = y;
        }
      }
      _drawPoints(canvas, primaryBuf, idx, paint);
      return;
    }

    final secondaryBuf = buffers.acquire(1, floatCount);
    var pIdx = 0;
    var sIdx = 0;
    for (var iy = firstIy; iy <= lastIy; iy++) {
      final y = iy * step + offset.dy;
      final evenY = (iy & 1) == 0;
      for (var ix = firstIx; ix <= lastIx; ix++) {
        final x = ix * step + offset.dx;
        if (evenY && (ix & 1) == 0) {
          primaryBuf[pIdx++] = x;
          primaryBuf[pIdx++] = y;
        } else {
          secondaryBuf[sIdx++] = x;
          secondaryBuf[sIdx++] = y;
        }
      }
    }

    _drawPoints(canvas, primaryBuf, pIdx, paint);
    paint.color = dotColor.withValues(alpha: dotColor.a * secondaryAlpha);
    _drawPoints(canvas, secondaryBuf, sIdx, paint);
  }

  void _drawPoints(Canvas canvas, Float32List buffer, int count, Paint paint) {
    if (count == 0) return;
    canvas.drawRawPoints(PointMode.points, Float32List.sublistView(buffer, 0, count), paint);
  }

  @override
  bool shouldRepaint(_DotGridPainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.dotColor != dotColor ||
      oldDelegate.buffers != buffers;
}

/// Floating zoom controls pill anchored to the canvas corner.
class const CanvasZoomHud({super.key, required final CanvasViewportController controller})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<CanvasViewportState>(
      valueListenable: controller,
      builder: (context, state, _) {
        return Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ZoomHudIconButton(
                icon: LucideIcons.minus,
                tooltip: 'Zoom out (Ctrl+-)',
                onPressed: state.canZoomOut ? controller.zoomOut : null,
              ),
              Tooltip(
                message: state.isTransformed ? 'Reset view (Ctrl+0)' : 'Zoom level (Ctrl+0)',
                waitDuration: const Duration(milliseconds: 400),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                  child: InkWell(
                    onTap: state.isTransformed ? controller.reset : null,
                    borderRadius: BorderRadius.circular(4),
                    hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
                    splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 44),
                      height: 22,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${state.zoomPercent}%',
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 10.5,
                          fontWeight: state.isTransformed ? FontWeight.w600 : FontWeight.w500,
                          color: state.isTransformed
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _ZoomHudIconButton(
                icon: LucideIcons.plus,
                tooltip: 'Zoom in (Ctrl++)',
                onPressed: state.canZoomIn ? controller.zoomIn : null,
              ),
              Container(
                width: 1,
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                color: colorScheme.outlineVariant,
              ),
              _ZoomHudIconButton(
                icon: LucideIcons.locateFixed,
                tooltip: 'Center view',
                onPressed: controller.isCentered ? null : controller.center,
              ),
            ],
          ),
        );
      },
    );
  }
}

class const _ZoomHudIconButton({
  required final IconData icon,
  required final String tooltip,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
          child: SizedBox(
            width: 22,
            height: 22,
            child: Icon(
              icon,
              size: 13,
              color: enabled
                  ? colorScheme.onSurface
                  : colorScheme.onSurface.withValues(alpha: 0.32),
            ),
          ),
        ),
      ),
    );
  }
}
