import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

/// Preferred horizontal alignment of the popover relative to its anchor.
enum PopoverAlignment {
  /// Aligns the leading edge of the popover with the anchor's leading edge.
  /// Flips to [end] if crowded on the trailing side, and clamps within the viewport.
  start,

  /// Centers the popover horizontally relative to the anchor widget.
  /// Clamps within the viewport if too close to either screen boundary.
  center,

  /// Aligns the trailing edge of the popover with the anchor's trailing edge.
  /// Flips to [start] if crowded on the leading side, and clamps within the viewport.
  end,
}

/// A lightweight handle to programmatically open, close, or toggle a [Popover].
///
/// If no controller is provided to [Popover], an internal instance is automatically
/// created and forwarded to both [Popover.anchorBuilder] and [Popover.popoverBuilder]
/// so triggers and popover content can inspect or dismiss the popover without extra boilerplate.
class PopoverController {
  _PopoverState? _state;

  void _attach(_PopoverState state) {
    assert(
      _state == null || _state == state,
      'A PopoverController cannot be attached to multiple Popover widgets at the same time.',
    );
    _state = state;
  }

  void _detach(_PopoverState state) {
    if (_state == state) {
      _state = null;
    }
  }

  /// Whether the popover is currently open (returns `false` once dismissed, including during
  /// the exit animation).
  bool get isShowing => _state?._isShown ?? false;

  /// Opens the popover.
  void show() => _state?._show();

  /// Closes the popover.
  void hide() => _state?._hide();

  /// Toggles between shown and hidden.
  void toggle() => _state?._toggle();
}

/// A popover widget anchored to [anchorWidget] or [anchorBuilder].
///
/// [Popover] renders floating content inside an [AdaptiveSurface] via Flutter's
/// root [OverlayPortal], automatically flipping and clamping within viewport bounds
/// based on the popover's measured size.
///
/// ### Basic Usage (Non-Interactive Anchor):
/// Pass a non-interactive [anchorWidget] and a [popoverBuilder]. Tapping [anchorWidget]
/// automatically toggles the popover:
/// ```dart
/// Popover(
///   anchorWidget: const Icon(Icons.more_vert),
///   popoverBuilder: (context, controller) => Column(
///     mainAxisSize: MainAxisSize.min,
///     children: [
///       ListTile(
///         title: const Text('Add to Queue'),
///         onTap: () {
///           addToQueue();
///           controller.hide();
///         },
///       ),
///     ],
///   ),
/// )
/// ```
///
/// ### Interactive Trigger (Buttons / Open-State Styling):
/// Use [anchorBuilder] when the trigger is itself interactive (such as an [IconButton])
/// or needs reactive access to [PopoverController.isShowing]:
/// ```dart
/// Popover(
///   anchorBuilder: (context, controller, child) => IconButton(
///     icon: const Icon(Icons.tune),
///     isSelected: controller.isShowing,
///     onPressed: controller.toggle,
///   ),
///   popoverBuilder: (context, controller) => const EqualizerPanel(),
/// )
/// ```
class const Popover({
  super.key,

  /// Optional external controller to programmatically open/close this popover.
  final PopoverController? controller,

  /// The anchor widget.
  ///
  /// When provided without [anchorBuilder], tapping it automatically toggles the popover.
  /// For interactive widgets that handle their own taps (such as [IconButton]), use
  /// [anchorBuilder] instead.
  ///
  /// When used alongside [anchorBuilder], this widget is forwarded as the `anchorWidget`
  /// argument so an expensive static subtree doesn't need to be rebuilt when the popover opens
  /// or closes.
  final Widget? anchorWidget,

  /// Builder for dynamic or interactive triggers that need direct access to [PopoverController]
  /// (e.g. to call `controller.toggle()` or style the trigger based on `controller.isShowing`).
  final Widget Function(BuildContext context, PopoverController controller, Widget? anchorWidget)?
  anchorBuilder,

  /// Preferred horizontal alignment relative to the anchor widget.
  /// Automatically flips and clamps to keep the popover within viewport bounds.
  final PopoverAlignment preferredAlignment = PopoverAlignment.start,

  /// Whether to prefer placing the popover above the anchor instead of below.
  ///
  /// Falls back below only when there is insufficient room above and more room below.
  final bool preferAbove = false,

  /// Called when the popover opens (`true`) or begins closing (`false`).
  final ValueChanged<bool>? onVisibilityChanged,

  /// Offset applied to the popover relative to the anchor edge.
  ///
  /// When flipped above the target, [Offset.dy] is inverted automatically; when flipped
  /// horizontally, [Offset.dx] is mirrored automatically.
  final Offset offset = const Offset(0, 6),

  /// Minimum clearance kept between the popover and the edges of the root overlay.
  final double viewportMargin = 8.0,

  /// The corner radius of the popover's [AdaptiveSurface].
  final double cornerRadius = 8.0,

  /// Padding applied inside the popover's [AdaptiveSurface].
  final EdgeInsetsGeometry padding = const EdgeInsets.all(0.0),

  /// Whether to disable the entrance and exit animations.
  /// Defaults to `false` (animations enabled).
  final bool disableAnimation = false,

  /// Builds the floating popup content.
  /// Receives the [PopoverController] so actions inside can call `controller.hide()`.
  required final Widget Function(BuildContext context, PopoverController controller) popoverBuilder,
}) extends StatefulWidget {
  this
    : assert(
        anchorWidget != null || anchorBuilder != null,
        'Popover requires either an anchorWidget or an anchorBuilder to serve as its trigger anchor.',
      ),
      assert(viewportMargin >= 0.0, 'viewportMargin must be non-negative.');

  @override
  State<Popover> createState() => _PopoverState();
}

class _PopoverState extends State<Popover> with SingleTickerProviderStateMixin {
  final GlobalKey _anchorKey = GlobalKey(debugLabel: 'popover_anchor');
  final OverlayPortalController _overlayPortalController = OverlayPortalController();
  final FocusScopeNode _popoverFocusScopeNode = FocusScopeNode(debugLabel: 'PopoverFocusScope');
  final ValueNotifier<Rect?> _anchorRectNotifier = ValueNotifier<Rect?>(null);

  // Anchor and popover share the same TapRegion groupId so tapping the anchor does not
  // trigger onTapOutside before the anchor's own toggle handler runs.
  final Object _regionGroupId = Object();

  late final AnimationController _animationController;
  late final CurvedAnimation _curve;
  late final Animation<double> _scale;

  late PopoverController _popoverController;

  bool _isShown = false;
  FocusNode? _previousFocusNode;
  ScrollPosition? _scrollPosition;
  bool _postFrameSyncScheduled = false;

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
    _scale = Tween<double>(begin: 0.95, end: 1.0).animate(_curve);
    _popoverController = widget.controller ?? PopoverController();
    _popoverController._attach(this);
  }

  @override
  void didUpdateWidget(Popover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _popoverController._detach(this);
      _popoverController = widget.controller ?? PopoverController();
      _popoverController._attach(this);
    }
    if (widget.disableAnimation != oldWidget.disableAnimation && widget.disableAnimation) {
      if (_isShown) {
        _animationController.value = 1.0;
      } else if (_overlayPortalController.isShowing) {
        _animationController.value = 0.0;
        _overlayPortalController.hide();
      }
    }
  }

  @override
  void dispose() {
    _setScrollPosition(null);
    _popoverController._detach(this);
    _popoverFocusScopeNode.dispose();
    _anchorRectNotifier.dispose();
    _curve.dispose();
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_overlayPortalController.isShowing) {
      _schedulePostFrameAnchorSync();
    }

    final Widget triggerWidget;
    if (widget.anchorBuilder != null) {
      triggerWidget = widget.anchorBuilder!(context, _popoverController, widget.anchorWidget);
    } else if (widget.anchorWidget != null) {
      triggerWidget = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _popoverController.toggle,
          child: widget.anchorWidget!,
        ),
      );
    } else {
      triggerWidget = const SizedBox.shrink();
    }

    return OverlayPortal(
      controller: _overlayPortalController,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (overlayContext) {
        final viewportSize = MediaQuery.sizeOf(overlayContext);
        final textDirection = Directionality.of(overlayContext);
        _schedulePostFrameAnchorSync();

        final scaleAlignment = _estimateScaleAlignment(
          _anchorRectNotifier.value,
          viewportSize,
          textDirection,
        );

        final popover = AdaptiveSurface(
          elevation: SurfaceElevation.high,
          cornerRadius: widget.cornerRadius,
          showShadow: true,
          alwaysBlur: true,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: widget.padding,
              child: widget.popoverBuilder(overlayContext, _popoverController),
            ),
          ),
        );

        return CustomSingleChildLayout(
          delegate: _PopoverLayoutDelegate(
            anchorRectListenable: _anchorRectNotifier,
            preferredAlignment: widget.preferredAlignment,
            preferAbove: widget.preferAbove,
            offset: widget.offset,
            textDirection: textDirection,
            viewportMargin: widget.viewportMargin,
          ),
          child: TapRegion(
            enabled: _isShown,
            groupId: _regionGroupId,
            onTapOutside: (_) => _hide(restoreFocus: false),
            child: FocusScope(
              node: _popoverFocusScopeNode,
              autofocus: true,
              onKeyEvent: (node, event) {
                if (_isShown &&
                    event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _hide();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: IgnorePointer(
                ignoring: !_isShown,
                child: widget.disableAnimation
                    ? popover
                    : FadeTransition(
                        opacity: _curve,
                        child: ScaleTransition(
                          scale: _scale,
                          alignment: scaleAlignment,
                          child: popover,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
      child: TapRegion(key: _anchorKey, groupId: _regionGroupId, child: triggerWidget),
    );
  }

  void _setScrollPosition(ScrollPosition? next) {
    if (_scrollPosition == next) return;
    _scrollPosition?.removeListener(_syncAnchorRect);
    _scrollPosition = next;
    _scrollPosition?.addListener(_syncAnchorRect);
  }

  void _syncAnchorRect() {
    if (!mounted || !_overlayPortalController.isShowing) return;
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

  void _requestPopoverFocus() {
    if (!mounted || !_isShown) return;
    if (_popoverFocusScopeNode.context != null && !_popoverFocusScopeNode.hasFocus) {
      _popoverFocusScopeNode.requestFocus();
    }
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

  void _show() {
    if (_isShown) return;
    _previousFocusNode = FocusManager.instance.primaryFocus;
    _setScrollPosition(Scrollable.maybeOf(context)?.position);
    _anchorRectNotifier.value = _resolveAnchorRect();
    setState(() => _isShown = true);
    widget.onVisibilityChanged?.call(true);

    if (!_overlayPortalController.isShowing) {
      _overlayPortalController.show();
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestPopoverFocus());
    } else {
      _requestPopoverFocus();
    }
    if (widget.disableAnimation) {
      _animationController.value = 1.0;
    } else {
      _animationController.forward();
    }
  }

  void _hide({bool restoreFocus = true}) {
    if (!_isShown) return;
    _setScrollPosition(null);
    setState(() => _isShown = false);
    widget.onVisibilityChanged?.call(false);

    if (_popoverFocusScopeNode.hasFocus) {
      final previous = _previousFocusNode;
      if (restoreFocus &&
          previous != null &&
          previous.canRequestFocus &&
          previous.context != null) {
        previous.requestFocus();
      } else {
        _popoverFocusScopeNode.unfocus();
      }
    }
    _previousFocusNode = null;

    if (widget.disableAnimation) {
      _animationController.value = 0.0;
      _overlayPortalController.hide();
    } else {
      _animationController.reverse().then((_) {
        if (mounted && !_isShown) {
          _overlayPortalController.hide();
        }
      });
    }
  }

  void _toggle() {
    if (_isShown) {
      _hide();
    } else {
      _show();
    }
  }

  Alignment _estimateScaleAlignment(
    Rect? anchorRect,
    Size viewportSize,
    TextDirection textDirection,
  ) {
    if (anchorRect == null) {
      return AlignmentDirectional.topStart.resolve(textDirection);
    }

    final spaceBelow = viewportSize.height - anchorRect.bottom - widget.offset.dy;
    final spaceAbove = anchorRect.top - widget.offset.dy;
    final preferAbove = widget.preferAbove
        ? (spaceAbove >= 200 || spaceAbove >= spaceBelow)
        : (spaceBelow < 200 && spaceAbove > spaceBelow);

    final isRtl = textDirection == TextDirection.rtl;
    final spaceLeading = isRtl ? viewportSize.width - anchorRect.left : anchorRect.right;
    final spaceTrailing = isRtl ? anchorRect.right : viewportSize.width - anchorRect.left;

    final double horizontalStart = switch (widget.preferredAlignment) {
      PopoverAlignment.center => 0.0,
      PopoverAlignment.start => (spaceTrailing < 200 && spaceLeading > spaceTrailing) ? 1.0 : -1.0,
      PopoverAlignment.end => (spaceLeading < 200 && spaceTrailing > spaceLeading) ? -1.0 : 1.0,
    };

    return AlignmentDirectional(horizontalStart, preferAbove ? 1.0 : -1.0).resolve(textDirection);
  }
}

class _PopoverLayoutDelegate extends SingleChildLayoutDelegate {
  _PopoverLayoutDelegate({
    required this.anchorRectListenable,
    required this.preferredAlignment,
    required this.preferAbove,
    required this.offset,
    required this.textDirection,
    required this.viewportMargin,
  }) : super(relayout: anchorRectListenable);

  final ValueListenable<Rect?> anchorRectListenable;
  final PopoverAlignment preferredAlignment;
  final bool preferAbove;
  final Offset offset;
  final TextDirection textDirection;
  final double viewportMargin;

  ({double x, double y}) _margins(Size size) {
    final safeMargin = math.max(0.0, viewportMargin);
    return (x: math.min(safeMargin, size.width / 2), y: math.min(safeMargin, size.height / 2));
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final margin = _margins(size);
    final maxWidth = math.max(0.0, size.width - margin.x * 2);
    final usableHeight = math.max(0.0, size.height - margin.y * 2);

    final anchorRect = anchorRectListenable.value;
    final maxHeight = anchorRect == null
        ? usableHeight
        : math.min(
            usableHeight,
            math.max(
              math.max(0.0, (size.height - margin.y) - (anchorRect.bottom + offset.dy)),
              math.max(0.0, (anchorRect.top - offset.dy) - margin.y),
            ),
          );

    return BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final margin = _margins(size);
    final minX = margin.x;
    final maxX = math.max(minX, size.width - margin.x - childSize.width);
    final minY = margin.y;
    final maxY = math.max(minY, size.height - margin.y - childSize.height);

    final anchorRect = anchorRectListenable.value;
    if (anchorRect == null) {
      return Offset(minX, minY);
    }

    // Vertical placement: prefer below; flip above if it doesn't fit below and above has more room.
    final belowY = anchorRect.bottom + offset.dy;
    final aboveY = anchorRect.top - offset.dy - childSize.height;
    final spaceBelow = (size.height - margin.y) - belowY;
    final spaceAbove = (anchorRect.top - offset.dy) - margin.y;

    final placeAbove = preferAbove
        ? (childSize.height <= spaceAbove || spaceAbove >= spaceBelow)
        : (childSize.height > spaceBelow && spaceAbove > spaceBelow);
    final y = (placeAbove ? aboveY : belowY).clamp(minY, maxY);

    // Horizontal placement: respect TextDirection, flip start<->end if crowded, always clamp.
    final isRtl = textDirection == TextDirection.rtl;
    final dx = isRtl ? -offset.dx : offset.dx;

    double resolveEdgeAlignment({required bool alignToStart}) {
      final alignLeft = isRtl ? !alignToStart : alignToStart;
      final leftAligned = anchorRect.left + (alignLeft ? dx : -dx);
      final rightAligned = anchorRect.right - childSize.width + (alignLeft ? -dx : dx);
      final (primary, flipped) = alignLeft
          ? (leftAligned, rightAligned)
          : (rightAligned, leftAligned);

      if (primary >= minX && primary <= maxX) return primary;
      if (flipped >= minX && flipped <= maxX) return flipped;

      final spaceRight = size.width - margin.x - anchorRect.left;
      final spaceLeft = anchorRect.right - margin.x;
      final moreRoomOnFlipped = alignLeft ? spaceLeft > spaceRight : spaceRight > spaceLeft;
      return moreRoomOnFlipped ? flipped : primary;
    }

    final rawX = switch (preferredAlignment) {
      PopoverAlignment.center => anchorRect.center.dx - (childSize.width / 2) + dx,
      PopoverAlignment.start => resolveEdgeAlignment(alignToStart: true),
      PopoverAlignment.end => resolveEdgeAlignment(alignToStart: false),
    };

    return Offset(rawX.clamp(minX, maxX), y);
  }

  @override
  bool shouldRelayout(_PopoverLayoutDelegate oldDelegate) {
    return oldDelegate.anchorRectListenable != anchorRectListenable ||
        oldDelegate.preferredAlignment != preferredAlignment ||
        oldDelegate.preferAbove != preferAbove ||
        oldDelegate.offset != offset ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.viewportMargin != viewportMargin;
  }
}
