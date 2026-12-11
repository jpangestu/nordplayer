import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Simulated window dimensions for the layout editor canvas.
enum const WindowSizePreset({required final String label, required final Size? size}) {
  currentWindow(label: 'Current Window', size: null),
  minimum(label: 'Minimum', size: Size(640, 480)),
  defaultWindow(label: 'Default', size: Size(1080, 720)),
  fhd(label: '1080p', size: Size(1920, 1080)),
  qhd(label: '1440p', size: Size(2560, 1440));

  Size resolve(Size windowSize) => size ?? windowSize;
}

/// Immutable zoom and pan state for a [CanvasViewport].
@immutable
class const CanvasViewportState({final double scale = 1.0, final Offset offset = Offset.zero}) {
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

/// Controller for zooming and panning bounded layout content inside a [CanvasViewport].
///
/// Tracks [viewportSize] (visible canvas area) separately from [contentSize] (the simulated layout
/// dimensions) so fitting, centering, and pan clamping operate on the content independently of
/// editor sidebars.
class CanvasViewportController extends ChangeNotifier
    implements ValueListenable<CanvasViewportState> {
  static const double minScale = 0.15;
  static const double maxScale = 3.0;
  static const double fitHorizontalPadding = 32.0;
  static const double fitVerticalPadding = 48.0;
  static const List<double> zoomPresets = [
    0.15,
    0.2,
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

  CanvasViewportState _value = const CanvasViewportState();
  Size _viewportSize = Size.zero;
  Size _contentSize = Size.zero;
  bool _fitOnNextMetrics = true;
  bool _notifyScheduled = false;
  bool _disposed = false;

  @override
  CanvasViewportState get value => _value;

  double get scale => _value.scale;
  Offset get offset => _value.offset;
  Size get viewportSize => _viewportSize;
  Size get contentSize => _contentSize;

  Offset get _viewportCenter => Offset(_viewportSize.width / 2, _viewportSize.height / 2);

  Offset _centeredOffsetFor(double scale) => Offset(
    (_viewportSize.width - _contentSize.width * scale) / 2.0,
    (_viewportSize.height - _contentSize.height * scale) / 2.0,
  );

  CanvasViewportState _computeFitState() {
    if (_viewportSize.isEmpty || _contentSize.isEmpty) {
      return const CanvasViewportState();
    }
    final availW = math.max(1.0, _viewportSize.width - fitHorizontalPadding * 2);
    final availH = math.max(1.0, _viewportSize.height - fitVerticalPadding * 2);
    final rawScale = math.min(availW / _contentSize.width, availH / _contentSize.height);
    final fitScale = rawScale.clamp(minScale, 1.0).toDouble();
    return CanvasViewportState(scale: fitScale, offset: _centeredOffsetFor(fitScale));
  }

  /// Whether the content center currently aligns with the viewport center.
  bool get isCentered {
    final target = _centeredOffsetFor(_value.scale);
    return (_value.offset.dx - target.dx).abs() <= 0.5 &&
        (_value.offset.dy - target.dy).abs() <= 0.5;
  }

  /// Whether the viewport is currently fitted and centered to the content.
  bool get isFitted {
    final target = _computeFitState();
    return (_value.scale - target.scale).abs() <= 0.002 &&
        (_value.offset.dx - target.offset.dx).abs() <= 0.5 &&
        (_value.offset.dy - target.offset.dy).abs() <= 0.5;
  }

  /// Whether the content is currently displayed at 100% scale and centered.
  bool get isActualSize => (_value.scale - 1.0).abs() <= 0.001 && isCentered;

  /// Requests that the next layout pass fit and center the content in the viewport.
  void requestFit() {
    _fitOnNextMetrics = true;
  }

  /// Records the current [viewportSize] and [contentSize] during layout.
  ///
  /// When fitting is pending (initial layout or window size change) or the viewport was already
  /// fitted, updates the transform silently for the current frame and notifies external listeners
  /// (such as [CanvasZoomHud]) post-frame. Otherwise, clamps the pan offset so content remains
  /// reachable if the viewport shrinks.
  void attachMetrics({required Size viewportSize, required Size contentSize}) {
    final metricsChanged = _viewportSize != viewportSize || _contentSize != contentSize;
    if (!metricsChanged && !_fitOnNextMetrics) return;

    final hadValidMetrics = !_viewportSize.isEmpty && !_contentSize.isEmpty;
    final wasFitted = !_fitOnNextMetrics && hadValidMetrics && isFitted;
    final wasCentered = hadValidMetrics && isCentered;
    final wasActualSize = hadValidMetrics && isActualSize;

    _viewportSize = viewportSize;
    _contentSize = contentSize;

    if (_viewportSize.isEmpty || _contentSize.isEmpty) return;

    if (_fitOnNextMetrics || wasFitted) {
      _fitOnNextMetrics = false;
      final next = _computeFitState();
      if (_value != next) {
        _value = next;
        _schedulePostFrameNotify();
        return;
      }
    } else {
      final clampedOffset = _clampOffset(_value.offset, _value.scale);
      if (clampedOffset != _value.offset) {
        _value = CanvasViewportState(scale: _value.scale, offset: clampedOffset);
        _schedulePostFrameNotify();
        return;
      }
    }

    if (wasCentered != isCentered || wasFitted != isFitted || wasActualSize != isActualSize) {
      _schedulePostFrameNotify();
    }
  }

  void _setValue(CanvasViewportState next) {
    _fitOnNextMetrics = false;
    if (_value == next) return;
    _value = next;
    notifyListeners();
  }

  void _schedulePostFrameNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed && hasListeners) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Zooms to [targetScale], keeping [focalPoint] (in viewport coordinates) stationary.
  void zoomTo(double targetScale, {Offset? focalPoint}) {
    _fitOnNextMetrics = false;
    final nextScale = targetScale.clamp(minScale, maxScale).toDouble();
    final oldScale = _value.scale;
    if ((nextScale - oldScale).abs() < 0.0001) return;

    final focal = focalPoint ?? _viewportCenter;
    final ratio = nextScale / oldScale;
    final rawOffset = focal - (focal - _value.offset) * ratio;
    _setValue(CanvasViewportState(scale: nextScale, offset: _clampOffset(rawOffset, nextScale)));
  }

  /// Multiplies the current scale by [factor] around [focalPoint].
  void zoomBy(double factor, {Offset? focalPoint}) {
    if (factor <= 0 || !factor.isFinite) return;
    zoomTo(_value.scale * factor, focalPoint: focalPoint);
  }

  /// Steps up to the next preset zoom level above the current scale.
  void zoomIn({Offset? focalPoint}) {
    final next = zoomPresets.firstWhere(
      (preset) => preset > _value.scale + 0.001,
      orElse: () => maxScale,
    );
    zoomTo(next, focalPoint: focalPoint);
  }

  /// Steps down to the next preset zoom level below the current scale.
  void zoomOut({Offset? focalPoint}) {
    final next = zoomPresets.lastWhere(
      (preset) => preset < _value.scale - 0.001,
      orElse: () => minScale,
    );
    zoomTo(next, focalPoint: focalPoint);
  }

  /// Translates the canvas by [delta] viewport pixels, clamped to keep content reachable.
  void panBy(Offset delta) {
    _fitOnNextMetrics = false;
    if (delta == Offset.zero) return;
    final nextOffset = _clampOffset(_value.offset + delta, _value.scale);
    if (nextOffset == _value.offset) return;
    _setValue(CanvasViewportState(scale: _value.scale, offset: nextOffset));
  }

  /// Recenters the content in the viewport while preserving the current zoom level.
  void center() {
    _fitOnNextMetrics = false;
    if (isCentered) return;
    _setValue(CanvasViewportState(scale: _value.scale, offset: _centeredOffsetFor(_value.scale)));
  }

  /// Fits and centers the entire content inside the viewport (capped at 100%).
  void fitToViewport() {
    _setValue(_computeFitState());
  }

  /// Sets zoom to 100% (actual size) and centers the content in the viewport.
  void zoomToActualSize() {
    _setValue(CanvasViewportState(scale: 1.0, offset: _centeredOffsetFor(1.0)));
  }

  Offset _clampOffset(Offset raw, double scale) {
    if (_viewportSize.isEmpty || _contentSize.isEmpty) return raw;
    final scaledW = _contentSize.width * scale;
    final scaledH = _contentSize.height * scale;
    final marginX = math.min(80.0, scaledW * 0.5);
    final marginY = math.min(80.0, scaledH * 0.5);
    return Offset(
      raw.dx.clamp(marginX - scaledW, _viewportSize.width - marginX).toDouble(),
      raw.dy.clamp(marginY - scaledH, _viewportSize.height - marginY).toDouble(),
    );
  }
}

/// Interactive zoom & pan viewport hosting bounded layout content on a dot-grid canvas.
///
/// Supports:
/// - `Ctrl + Mouse Wheel` or trackpad pinch to zoom toward the pointer
/// - Mouse wheel (`Shift` for horizontal), trackpad two-finger pan, middle-mouse drag, or
///   `Space + Left-Drag` to pan without interfering with left-click selection or dragging
class const CanvasViewport({
  super.key,
  required final CanvasViewportController controller,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  final Size? contentSize,
  final String? contentLabel,
  final Color? contentBackground,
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
    final cachedContent = RepaintBoundary(child: widget.child);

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
                    final contentSize = widget.contentSize ?? viewportSize;
                    widget.controller.attachMetrics(
                      viewportSize: viewportSize,
                      contentSize: contentSize,
                    );

                    return ValueListenableBuilder<CanvasViewportState>(
                      valueListenable: widget.controller,
                      child: cachedContent,
                      builder: (context, state, content) {
                        return Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            // Positioned at exact content dimensions inside an unclipped Stack so
                            // RenderTransform hit-tests the full layout even when larger than the
                            // viewport (ClipRect above still clips painting to the viewport).
                            Positioned(
                              left: 0,
                              top: 0,
                              width: contentSize.width,
                              height: contentSize.height,
                              child: Transform(
                                transform: state.toMatrix4(),
                                alignment: Alignment.topLeft,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: widget.contentBackground ?? colorScheme.surface,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.18),
                                        blurRadius: 24,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  foregroundDecoration: BoxDecoration(
                                    border: Border.all(
                                      color: colorScheme.outlineVariant,
                                      width: 1.0 / state.scale,
                                      strokeAlign: BorderSide.strokeAlignOutside,
                                    ),
                                  ),
                                  child: content,
                                ),
                              ),
                            ),
                            if (widget.contentLabel != null)
                              Positioned(
                                left: state.offset.dx,
                                top: state.offset.dy - 22,
                                child: IgnorePointer(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.contentLabel!,
                                        style: TextStyle(
                                          fontFamily: 'inter',
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.7,
                                          color: colorScheme.onSurfaceVariant.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${contentSize.width.round()} × ${contentSize.height.round()}',
                                        style: TextStyle(
                                          fontFamily: 'jetbrains_mono',
                                          fontSize: 10.5,
                                          color: colorScheme.onSurfaceVariant.withValues(
                                            alpha: 0.65,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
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

/// Floating simulated window size selector pill anchored to the bottom-left corner of the canvas.
class const CanvasWindowSizeHud({
  super.key,
  required final WindowSizePreset preset,
  required final Size? customSize,
  required final Size windowSize,
  required final Size activeSize,
  required final double? fixedHeight,
  required final ValueChanged<WindowSizePreset> onSelectPreset,
  required final ValueChanged<Size> onCustomSizeChanged,
}) extends StatelessWidget {
  Size _resolvedOptionSize(WindowSizePreset option) {
    final base = option.resolve(windowSize);
    return fixedHeight != null ? Size(base.width, fixedHeight!) : base;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSimulated = customSize != null || preset != WindowSizePreset.currentWindow;
    final label = customSize != null ? 'Custom' : preset.label;
    final dimsText = '${activeSize.width.round()} × ${activeSize.height.round()}';

    return Popover(
      preferredAlignment: PopoverAlignment.start,
      offset: const Offset(0, 6),
      padding: const EdgeInsets.all(6),
      anchorBuilder: (context, controller, _) {
        final isOpen = controller.isShowing;
        return Tooltip(
          message: 'Simulated window size',
          waitDuration: const Duration(milliseconds: 400),
          child: Container(
            height: 28,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: isOpen ? colorScheme.primary : colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: controller.toggle,
                hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
                splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.only(left: 9, right: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.monitor,
                        size: 12.5,
                        color: isSimulated ? colorScheme.primary : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        dimsText,
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 10.5,
                          color: isSimulated ? colorScheme.primary : colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        isOpen ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                        size: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      popoverBuilder: (context, controller) {
        final baseSize = customSize ?? preset.resolve(windowSize);

        return SizedBox(
          width: 256,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                child: Text(
                  'WINDOW SIZE',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.7,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ),
              for (final option in WindowSizePreset.values)
                _WindowSizePresetRow(
                  label: option.label,
                  dimensions: _resolvedOptionSize(option),
                  isSelected: customSize == null && option == preset,
                  onTap: () {
                    controller.hide();
                    onSelectPreset(option);
                  },
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: InspectorNumberInput(
                        fieldKey: 'window_size_w',
                        label: 'W',
                        unit: null,
                        value: baseSize.width,
                        min: 640,
                        max: 3840,
                        step: 10,
                        enabled: true,
                        onCommit: (nextW, _) {
                          if (nextW == null) return;
                          onCustomSizeChanged(Size(nextW, baseSize.height));
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: InspectorNumberInput(
                        fieldKey: 'window_size_h',
                        label: 'H',
                        unit: null,
                        value: fixedHeight ?? baseSize.height,
                        min: 480,
                        max: 2160,
                        step: 10,
                        enabled: fixedHeight == null,
                        onCommit: (nextH, _) {
                          if (nextH == null) return;
                          onCustomSizeChanged(Size(baseSize.width, nextH));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class const _WindowSizePresetRow({
  required final String label,
  required final Size dimensions,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'inter',
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${dimensions.width.round()} × ${dimensions.height.round()}',
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 10.5,
                    color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(
                  width: 18,
                  child: isSelected
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: Icon(LucideIcons.check, size: 13, color: colorScheme.primary),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating zoom controls pill anchored to the bottom-right corner of the canvas.
class const CanvasZoomHud({super.key, required final CanvasViewportController controller})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<CanvasViewportState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final isActual = controller.isActualSize;
        final isFitted = controller.isFitted;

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
                message: isActual ? 'Actual size (100%)' : 'Zoom to 100% (Ctrl+1)',
                waitDuration: const Duration(milliseconds: 400),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                  child: InkWell(
                    onTap: isActual ? null : controller.zoomToActualSize,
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
                          fontWeight: !isFitted ? FontWeight.w600 : FontWeight.w400,
                          color: !isFitted ? colorScheme.primary : colorScheme.onSurfaceVariant,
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
                icon: LucideIcons.scan,
                tooltip: 'Fit to view (Ctrl+0)',
                onPressed: isFitted ? null : controller.fitToViewport,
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
