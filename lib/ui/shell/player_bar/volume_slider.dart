import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

IconData _volumeIcon(double effectiveVolume) => switch (effectiveVolume) {
  <= 0 => LucideIcons.volumeOff,
  <= 50 => LucideIcons.volume1,
  _ => LucideIcons.volume2,
};

void _handleVolumeScroll(
  PointerSignalEvent event, {
  required double Function() readVolume,
  required double step,
  required ValueChanged<double> onChanged,
}) {
  if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
  GestureBinding.instance.pointerSignalResolver.register(event, (resolvedEvent) {
    if (resolvedEvent is! PointerScrollEvent) return;
    final current = readVolume();
    final delta = resolvedEvent.scrollDelta.dy < 0 ? step : -step;
    final next = (current + delta).clamp(0.0, 100.0);
    if (next != current) onChanged(next);
  });
}

class const VolumeSlider({
  super.key,
  required final double volume,
  required final bool isMuted,
  required final ValueChanged<double> onChanged,
  required final VoidCallback onMute,
  final double scrollStep = 5.0,
  final bool expandSlider = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tooltipTextStyle =
        theme.textTheme.labelSmall?.copyWith(
          color: colorScheme.onInverseSurface,
          fontWeight: FontWeight.bold,
          height: 1.0,
          fontFeatures: const [FontFeature.tabularFigures()],
        ) ??
        TextStyle(
          color: colorScheme.onInverseSurface,
          fontWeight: FontWeight.bold,
          height: 1.0,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

    final effectiveVolume = isMuted ? 0.0 : volume.clamp(0.0, 100.0);
    final icon = _volumeIcon(effectiveVolume);

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        padding: const .symmetric(horizontal: 6),
        trackHeight: 3,
        showValueIndicator: .onDrag,
        tickMarkShape: SliderTickMarkShape.noTickMark,
        valueIndicatorShape: const _VolumeTooltipShape(),
        valueIndicatorColor: colorScheme.inverseSurface,
        valueIndicatorTextStyle: tooltipTextStyle,
      ),
      child: Slider(
        value: effectiveVolume,
        min: 0,
        max: 100,
        divisions: 100,
        label: '${effectiveVolume.round()}',
        onChanged: onChanged,
      ),
    );

    return Listener(
      onPointerSignal: (event) => _handleVolumeScroll(
        event,
        readVolume: () => effectiveVolume,
        step: scrollStep,
        onChanged: onChanged,
      ),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final hasBoundedWidth = constraints.hasBoundedWidth;
          return Row(
            mainAxisSize: expandSlider && hasBoundedWidth ? MainAxisSize.max : MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(icon, size: 20),
                tooltip: isMuted ? 'Unmute' : 'Mute',
                onPressed: onMute,
                padding: const .all(4),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                style: const ButtonStyle(tapTargetSize: .shrinkWrap),
              ),
              if (!hasBoundedWidth)
                SizedBox(width: 120, child: slider)
              else if (expandSlider)
                Expanded(child: slider)
              else
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: slider,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _VolumeTooltipShape extends SliderComponentShape {
  const _VolumeTooltipShape();

  static const double _horizontalPadding = 8.0;
  static const double _verticalPadding = 5.5;
  static const double _triangleHeight = 5.0;
  static const double _verticalGap = 2.0;

  @override
  Size getPreferredSize(
    bool isEnabled,
    bool isDiscrete, {
    TextPainter? labelPainter,
    double? textScaleFactor,
  }) {
    if (labelPainter == null) return Size.zero;
    final scaledFontSize = labelPainter.textScaler.scale(
      labelPainter.text?.style?.fontSize ?? 11.0,
    );
    final capHeight = scaledFontSize * 0.72;
    return Size(
      labelPainter.width + _horizontalPadding * 2,
      capHeight + _verticalPadding * 2 + _triangleHeight,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final scale = activationAnimation.value;
    if (scale == 0.0) return;

    final canvas = context.canvas;
    final thumbRadius =
        (sliderTheme.thumbShape?.getPreferredSize(true, isDiscrete).shortestSide ?? 12.0) / 2;

    final baseline = labelPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final scaledFontSize = labelPainter.textScaler.scale(
      labelPainter.text?.style?.fontSize ?? 11.0,
    );
    final capHeight = scaledFontSize * 0.72;

    final bubbleWidth = labelPainter.width + _horizontalPadding * 2;
    final bubbleHeight = capHeight + _verticalPadding * 2;
    final bubbleBottom = -_verticalGap - _triangleHeight;
    final tooltipCenterY = bubbleBottom - bubbleHeight / 2;

    final tooltipRect = Rect.fromCenter(
      center: Offset(0, tooltipCenterY),
      width: bubbleWidth,
      height: bubbleHeight,
    );
    final tooltipRRect = RRect.fromRectAndRadius(tooltipRect, const Radius.circular(6));
    final bgPaint = Paint()..color = sliderTheme.valueIndicatorColor ?? Colors.black;

    final trianglePath = Path()
      ..moveTo(-5, tooltipRect.bottom - 1)
      ..lineTo(5, tooltipRect.bottom - 1)
      ..lineTo(0, tooltipRect.bottom + _triangleHeight)
      ..close();

    canvas.save();
    canvas.translate(center.dx, center.dy - thumbRadius);
    canvas.scale(scale, scale);

    canvas.drawRRect(tooltipRRect, bgPaint);
    canvas.drawPath(trianglePath, bgPaint);
    labelPainter.paint(
      canvas,
      Offset(-labelPainter.width / 2, tooltipCenterY - (baseline - capHeight / 2)),
    );

    canvas.restore();
  }
}

/// Compact volume mute/unmute button that reveals a horizontal slider pill on hover.
class const HoverVolumeButton({
  super.key,
  required final double volume,
  required final bool isMuted,
  required final ValueChanged<double> onChanged,
  required final VoidCallback onMute,
}) extends StatefulWidget {
  @override
  State<HoverVolumeButton> createState() => _HoverVolumeButtonState();
}

class _HoverVolumeButtonState extends State<HoverVolumeButton> with SingleTickerProviderStateMixin {
  static const Duration _hideDelay = Duration(milliseconds: 160);
  static const double _scrollStep = 5.0;
  static const double _popupGap = 6.0;
  static const double _viewportMargin = 8.0;
  static const double _minSpaceAbove = 48.0;

  final GlobalKey _anchorKey = GlobalKey(debugLabel: 'hover_volume_anchor');
  final OverlayPortalController _overlayController = OverlayPortalController();
  final ValueNotifier<Rect?> _anchorRectNotifier = ValueNotifier<Rect?>(null);

  late final AnimationController _animationController;
  late final CurvedAnimation _curve;
  late final Animation<double> _scale;

  Timer? _hideTimer;
  bool _isButtonHovered = false;
  bool _isPopupHovered = false;
  bool _isDragging = false;
  bool _postFrameSyncScheduled = false;

  double get _effectiveVolume => widget.isMuted ? 0.0 : widget.volume.clamp(0.0, 100.0);
  bool get _keepOpen => _isButtonHovered || _isPopupHovered || _isDragging;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 90),
    );
    _curve = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 0.92, end: 1.0).animate(_curve);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _anchorRectNotifier.dispose();
    _curve.dispose();
    _animationController.dispose();
    super.dispose();
  }

  Rect? _resolveAnchorRect() {
    final anchorObject = _anchorKey.currentContext?.findRenderObject();
    if (anchorObject is! RenderBox || !anchorObject.attached || !anchorObject.hasSize) {
      return null;
    }

    final overlayObject = Overlay.maybeOf(context, rootOverlay: true)?.context.findRenderObject();
    final overlayBox = overlayObject is RenderBox && overlayObject.attached ? overlayObject : null;
    final origin = anchorObject.localToGlobal(Offset.zero, ancestor: overlayBox);
    return origin & anchorObject.size;
  }

  void _syncAnchorRect() {
    if (!mounted || !_overlayController.isShowing) return;
    final nextRect = _resolveAnchorRect();
    if (nextRect != null && nextRect != _anchorRectNotifier.value) {
      _anchorRectNotifier.value = nextRect;
    }
  }

  void _schedulePostFrameAnchorSync() {
    if (_postFrameSyncScheduled) return;
    _postFrameSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameSyncScheduled = false;
      _syncAnchorRect();
    });
  }

  void _showPopup() {
    _hideTimer?.cancel();
    _hideTimer = null;
    _anchorRectNotifier.value = _resolveAnchorRect();
    if (!_overlayController.isShowing) {
      _overlayController.show();
    }
    _animationController.forward();
  }

  void _scheduleHide() {
    if (_keepOpen) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDelay, () {
      _hideTimer = null;
      if (!mounted || _keepOpen) return;
      _animationController.reverse().then((_) {
        if (mounted && !_keepOpen) {
          _overlayController.hide();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_overlayController.isShowing) {
      _schedulePostFrameAnchorSync();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final icon = _volumeIcon(_effectiveVolume);
    void onScroll(PointerSignalEvent event) => _handleVolumeScroll(
      event,
      readVolume: () => _effectiveVolume,
      step: _scrollStep,
      onChanged: widget.onChanged,
    );

    return OverlayPortal(
      controller: _overlayController,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (overlayContext) {
        final overlayTheme = Theme.of(overlayContext);
        final overlayColorScheme = overlayTheme.colorScheme;
        final viewportSize = MediaQuery.sizeOf(overlayContext);
        final anchorRect = _anchorRectNotifier.value;
        final currentVolume = _effectiveVolume;
        _schedulePostFrameAnchorSync();

        final placeBelow =
            anchorRect != null &&
            (anchorRect.top - _viewportMargin) < _minSpaceAbove &&
            (viewportSize.height - anchorRect.bottom) > anchorRect.top;

        return CustomSingleChildLayout(
          delegate: _HoverVolumeLayoutDelegate(
            anchorRectListenable: _anchorRectNotifier,
            placeBelow: placeBelow,
            viewportMargin: _viewportMargin,
          ),
          child: MouseRegion(
            onEnter: (_) {
              _isPopupHovered = true;
              _showPopup();
            },
            onExit: (_) {
              _isPopupHovered = false;
              _scheduleHide();
            },
            child: Listener(
              onPointerSignal: onScroll,
              // Include the 6px gap inside the hover region so moving from the button into the
              // slider never drops hover.
              child: Padding(
                padding: placeBelow
                    ? const EdgeInsets.only(top: _popupGap)
                    : const EdgeInsets.only(bottom: _popupGap),
                child: FadeTransition(
                  opacity: _curve,
                  child: ScaleTransition(
                    scale: _scale,
                    alignment: placeBelow ? Alignment.topCenter : Alignment.bottomCenter,
                    child: AdaptiveSurface(
                      elevation: .high,
                      cornerRadius: 999,
                      showShadow: true,
                      alwaysBlur: true,
                      child: Material(
                        type: MaterialType.transparency,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 112,
                                height: 28,
                                child: SliderTheme(
                                  data: SliderTheme.of(overlayContext).copyWith(
                                    padding: const .symmetric(horizontal: 6),
                                    trackHeight: 3,
                                    showValueIndicator: .never,
                                    tickMarkShape: SliderTickMarkShape.noTickMark,
                                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                  ),
                                  child: Slider(
                                    value: currentVolume,
                                    min: 0,
                                    max: 100,
                                    divisions: 100,
                                    onChangeStart: (_) {
                                      _isDragging = true;
                                      _showPopup();
                                    },
                                    onChanged: widget.onChanged,
                                    onChangeEnd: (_) {
                                      _isDragging = false;
                                      _scheduleHide();
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 24,
                                child: Text(
                                  '${currentVolume.round()}',
                                  textAlign: TextAlign.right,
                                  style: overlayTheme.textTheme.labelSmall?.copyWith(
                                    color: overlayColorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: MouseRegion(
        key: _anchorKey,
        onEnter: (_) {
          _isButtonHovered = true;
          _showPopup();
        },
        onExit: (_) {
          _isButtonHovered = false;
          _scheduleHide();
        },
        child: Listener(
          onPointerSignal: onScroll,
          child: IconButton(
            icon: Icon(icon, color: colorScheme.onSurfaceVariant),
            iconSize: 17,
            tooltip: widget.isMuted ? 'Unmute' : 'Mute',
            onPressed: widget.onMute,
            visualDensity: .compact,
          ),
        ),
      ),
    );
  }
}

class _HoverVolumeLayoutDelegate extends SingleChildLayoutDelegate {
  _HoverVolumeLayoutDelegate({
    required this.anchorRectListenable,
    required this.placeBelow,
    required this.viewportMargin,
  }) : super(relayout: anchorRectListenable);

  final ValueListenable<Rect?> anchorRectListenable;
  final bool placeBelow;
  final double viewportMargin;

  ({double x, double y}) _margins(Size size) {
    final safeMargin = math.max(0.0, viewportMargin);
    return (x: math.min(safeMargin, size.width / 2), y: math.min(safeMargin, size.height / 2));
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final margin = _margins(size);
    return BoxConstraints(
      maxWidth: math.max(0.0, size.width - margin.x * 2),
      maxHeight: math.max(0.0, size.height - margin.y * 2),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final margin = _margins(size);
    final minX = margin.x;
    final maxX = math.max(minX, size.width - margin.x - childSize.width);
    final minY = margin.y;
    final maxY = math.max(minY, size.height - margin.y - childSize.height);

    final anchorRect = anchorRectListenable.value;
    if (anchorRect == null) return Offset(minX, minY);

    final rawX = anchorRect.center.dx - (childSize.width / 2);
    final rawY = placeBelow ? anchorRect.bottom : anchorRect.top - childSize.height;
    return Offset(rawX.clamp(minX, maxX), rawY.clamp(minY, maxY));
  }

  @override
  bool shouldRelayout(_HoverVolumeLayoutDelegate oldDelegate) {
    return oldDelegate.anchorRectListenable != anchorRectListenable ||
        oldDelegate.placeBelow != placeBelow ||
        oldDelegate.viewportMargin != viewportMargin;
  }
}
