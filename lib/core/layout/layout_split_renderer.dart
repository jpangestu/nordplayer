import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';

// ====== Split Layout Widget & Slots ==============================================================

/// Multi-child widget backing [SplitContainer], laying out panes and overlaid resize handles
/// via [RenderSplitLayout].
class const SplitLayoutBox({
  super.key,
  required final LayoutAxis axis,
  final LayoutAlign mainAlignment = .start,
  final LayoutCrossAlign crossAlignment = .stretch,
  required final double spacing,
  final Color? dividerColor,
  required super.children,
}) extends MultiChildRenderObjectWidget {
  @override
  RenderSplitLayout createRenderObject(BuildContext context) {
    return RenderSplitLayout(
      axis: axis,
      mainAlignment: mainAlignment,
      crossAlignment: crossAlignment,
      spacing: spacing,
      dividerColor: dividerColor,
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderSplitLayout renderObject) {
    renderObject
      ..axis = axis
      ..mainAlignment = mainAlignment
      ..crossAlignment = crossAlignment
      ..spacing = spacing
      ..dividerColor = dividerColor;
  }
}

/// Marks a child of [SplitLayoutBox] as a layout pane at [index] with sizing spec [paneSize]
/// and optional 2D [paneBounds].
class const SplitPaneSlot({
  super.key,
  required final int index,
  required final LayoutSize paneSize,
  final LayoutBounds paneBounds = .none,
  required super.child,
}) extends ParentDataWidget<SplitParentData> {
  @override
  void applyParentData(RenderObject renderObject) {
    final pd = renderObject.parentData! as SplitParentData;
    var needsLayout = false;
    if (pd.isHandle) {
      pd.isHandle = false;
      needsLayout = true;
    }
    if (pd.index != index) {
      pd.index = index;
      needsLayout = true;
    }
    if (pd.paneSize != paneSize) {
      pd.paneSize = paneSize;
      needsLayout = true;
    }
    if (pd.paneBounds != paneBounds) {
      pd.paneBounds = paneBounds;
      needsLayout = true;
    }
    if (needsLayout) {
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => SplitLayoutBox;
}

/// Marks a child of [SplitLayoutBox] as an overlaid resize handle on seam [dividerIndex].
class const SplitHandleSlot({super.key, required final int dividerIndex, required super.child})
    extends ParentDataWidget<SplitParentData> {
  @override
  void applyParentData(RenderObject renderObject) {
    final pd = renderObject.parentData! as SplitParentData;
    var needsLayout = false;
    if (!pd.isHandle) {
      pd.isHandle = true;
      needsLayout = true;
    }
    if (pd.index != dividerIndex) {
      pd.index = dividerIndex;
      needsLayout = true;
    }
    if (needsLayout) {
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => SplitLayoutBox;
}

// ====== Render Object ============================================================================

/// Parent data attached to children of [RenderSplitLayout], tagging each child as either
/// a layout pane (`isHandle == false`) or an overlaid divider handle (`isHandle == true`).
class SplitParentData extends ContainerBoxParentData<RenderBox> {
  bool isHandle = false;
  int index = 0;
  LayoutSize paneSize = const FlexSize(1.0);
  LayoutBounds paneBounds = .none;
}

typedef _SplitSolveMetrics = ({
  List<double> extents,
  double usedMain,
  double resolvedMain,
  double resolvedCross,
});

/// Custom [RenderBox] for [SplitContainer] that lays out panes via [solveSplitExtents] and
/// overlays resize handles directly on pane seams with zero layout shift between runtime and
/// edit modes.
///
/// Layout runs in 5 passes for bounded main axes:
/// 1. Measure [FitContentSize] panes with loose main constraints.
/// 2. Solve exact pixel extents for every pane via [solveSplitExtents].
/// 3. Lay out remaining (or resized) panes with tight solved extents.
/// 4. Position panes sequentially with [spacing], [mainAlignment], and [crossAlignment].
/// 5. Position overlaid resize handles centered on inter-pane seams.
class RenderSplitLayout({
  required var LayoutAxis _axis,
  var LayoutAlign _mainAlignment = .start,
  var LayoutCrossAlign _crossAlignment = .stretch,
  required var double _spacing,
  var Color? _dividerColor,
}) extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, SplitParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, SplitParentData> {
  static const double _handleHitThickness = 10.0;
  static const double _dividerThickness = 1.0;

  List<double> _lastPaneExtents = const [];
  List<double> _seamOffsets = const [];

  set axis(LayoutAxis value) {
    if (_axis == value) return;
    _axis = value;
    markNeedsLayout();
  }

  set mainAlignment(LayoutAlign value) {
    if (_mainAlignment == value) return;
    _mainAlignment = value;
    markNeedsLayout();
  }

  set crossAlignment(LayoutCrossAlign value) {
    if (_crossAlignment == value) return;
    _crossAlignment = value;
    markNeedsLayout();
  }

  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  set dividerColor(Color? value) {
    if (_dividerColor == value) return;
    _dividerColor = value;
    markNeedsPaint();
  }

  double? extentOfPane(int index) {
    if (index < 0 || index >= _lastPaneExtents.length) return null;
    return _lastPaneExtents[index];
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! SplitParentData) {
      child.parentData = SplitParentData();
    }
  }

  @override
  void performLayout() {
    final panes = <RenderBox>[];
    final handles = <RenderBox>[];

    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as SplitParentData;
      if (pd.isHandle) {
        handles.add(child);
      } else {
        panes.add(child);
      }
      child = pd.nextSibling;
    }

    if (panes.isEmpty) {
      _lastPaneExtents = const [];
      _seamOffsets = const [];
      size = constraints.smallest;
      return;
    }

    final isHorizontal = _axis == .horizontal;
    final minMain = isHorizontal ? constraints.minWidth : constraints.minHeight;
    final maxMain = isHorizontal ? constraints.maxWidth : constraints.maxHeight;
    final minCross = isHorizontal ? constraints.minHeight : constraints.minWidth;
    final maxCross = isHorizontal ? constraints.maxHeight : constraints.maxWidth;
    final totalSpacing = panes.length > 1 ? _spacing * (panes.length - 1) : 0.0;

    final metrics = maxMain.isFinite
        ? _layoutBounded(
            panes,
            minMain: minMain,
            maxMain: maxMain,
            minCross: minCross,
            maxCross: maxCross,
            totalSpacing: totalSpacing,
          )
        : _layoutUnbounded(
            panes,
            minCross: minCross,
            maxCross: maxCross,
            totalSpacing: totalSpacing,
          );

    _lastPaneExtents = metrics.extents;
    size = constraints.constrain(
      isHorizontal
          ? Size(metrics.resolvedMain, metrics.resolvedCross)
          : Size(metrics.resolvedCross, metrics.resolvedMain),
    );

    // Pass 4: Position panes honoring mainAlignment and crossAlignment.
    final freeSpace = math.max(0.0, metrics.resolvedMain - metrics.usedMain);
    final (:startOffset, :gap) = _resolveMainAxisPlacement(
      freeSpace: freeSpace,
      paneCount: panes.length,
    );
    final paneOffsets = _positionPanes(
      panes,
      extents: metrics.extents,
      startOffset: startOffset,
      gap: gap,
      resolvedCross: metrics.resolvedCross,
    );

    // Pass 5: Position overlaid resize handles directly on inter-pane seams (zero shift).
    _layoutHandles(
      handles,
      paneCount: panes.length,
      paneOffsets: paneOffsets,
      extents: metrics.extents,
      gap: gap,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    // defaultHitTestChildren walks children back-to-front; this relies on SplitHandleSlot
    // children being appended after SplitPaneSlot children so overlaid handles win hits.
    return defaultHitTestChildren(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Paint panes first.
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as SplitParentData;
      if (!pd.isHandle) {
        context.paintChild(child, pd.offset + offset);
      }
      child = pd.nextSibling;
    }

    // Paint optional 1px split dividers snapped to crisp pixel boundaries on inter-pane seams.
    final color = _dividerColor;
    if (color != null && _seamOffsets.isNotEmpty) {
      final paint = Paint()
        ..color = color
        ..isAntiAlias = false;
      final isHorizontal = _axis == .horizontal;
      const half = _dividerThickness / 2;
      for (final seam in _seamOffsets) {
        final pos = (seam - half).roundToDouble();
        final Rect rect = isHorizontal
            ? .fromLTWH(offset.dx + pos, offset.dy, _dividerThickness, size.height)
            : .fromLTWH(offset.dx, offset.dy + pos, size.width, _dividerThickness);
        context.canvas.drawRect(rect, paint);
      }
    }

    // Paint overlaid resize handles above panes and dividers.
    child = firstChild;
    while (child != null) {
      final pd = child.parentData! as SplitParentData;
      if (pd.isHandle) {
        context.paintChild(child, pd.offset + offset);
      }
      child = pd.nextSibling;
    }
  }

  // Unbounded main axis (e.g. nested inside a FitContent parent): size to intrinsic sum.
  _SplitSolveMetrics _layoutUnbounded(
    List<RenderBox> panes, {
    required double minCross,
    required double maxCross,
    required double totalSpacing,
  }) {
    final extents = List<double>.filled(panes.length, 0.0);
    var crossMax = 0.0;
    for (var i = 0; i < panes.length; i++) {
      final pane = panes[i];
      final pd = pane.parentData! as SplitParentData;
      final paneMain = switch (pd.paneSize) {
        FixedSize(:final pixels) => _tightRange(pd.paneBounds.clampExtent(pixels, _axis)),
        _ => pd.paneBounds.resolveAxisRange(_axis),
      };
      pane.layout(
        _makePaneConstraints(
          main: paneMain,
          cross: _resolvePaneCrossConstraints(pd.paneBounds, maxCross),
        ),
        parentUsesSize: true,
      );
      extents[i] = _mainOf(pane.size);
      crossMax = math.max(crossMax, _crossOf(pane.size));
    }
    final usedMain = extents.fold<double>(0.0, (a, b) => a + b) + totalSpacing;
    return (
      extents: extents,
      usedMain: usedMain,
      resolvedMain: usedMain,
      resolvedCross: _resolveCrossExtent(crossMax, minCross: minCross, maxCross: maxCross),
    );
  }

  _SplitSolveMetrics _layoutBounded(
    List<RenderBox> panes, {
    required double minMain,
    required double maxMain,
    required double minCross,
    required double maxCross,
    required double totalSpacing,
  }) {
    final available = math.max(0.0, maxMain - totalSpacing);
    final sizes = <LayoutSize>[];
    final bounds = <LayoutBounds>[];
    final fitExtents = List<double?>.filled(panes.length, null);

    // Pass 1: Measure FitContentSize panes to obtain their exact intrinsic extent.
    for (var i = 0; i < panes.length; i++) {
      final pane = panes[i];
      final pd = pane.parentData! as SplitParentData;
      final spec = pd.paneSize;
      final paneBounds = pd.paneBounds;
      sizes.add(spec);
      bounds.add(paneBounds);
      if (spec is FitContentSize) {
        pane.layout(
          _makePaneConstraints(
            main: paneBounds.resolveAxisRange(_axis, limit: available),
            cross: _resolvePaneCrossConstraints(paneBounds, maxCross),
          ),
          parentUsesSize: true,
        );
        fitExtents[i] = _mainOf(pane.size);
      }
    }

    // Pass 2: Solve exact pixel extents for all panes.
    final extents = solveSplitExtents(
      availableExtent: available,
      axis: _axis,
      sizes: sizes,
      bounds: bounds,
      fitExtents: fitExtents,
    );

    // Pass 3: Lay out all panes with exact solved extents.
    for (var i = 0; i < panes.length; i++) {
      final pane = panes[i];
      // Skip re-layout if FitContentSize already laid out at this exact extent.
      if (sizes[i] is FitContentSize && fitExtents[i] == extents[i]) continue;
      pane.layout(
        _makePaneConstraints(
          main: _tightRange(extents[i]),
          cross: _resolvePaneCrossConstraints(bounds[i], maxCross),
        ),
        parentUsesSize: true,
      );
    }

    var measuredCrossMax = 0.0;
    for (final pane in panes) {
      measuredCrossMax = math.max(measuredCrossMax, _crossOf(pane.size));
    }

    final hasFlexChild = sizes.any((s) => s is FlexSize);
    final usedMain = extents.fold<double>(0.0, (a, b) => a + b) + totalSpacing;
    // Shrink-wrap nested FitContentSize splits when no child requests flex space.
    final resolvedMain = (minMain < maxMain && !hasFlexChild)
        ? usedMain.clamp(minMain, maxMain).toDouble()
        : maxMain;
    return (
      extents: extents,
      usedMain: usedMain,
      resolvedMain: resolvedMain,
      resolvedCross: _resolveCrossExtent(measuredCrossMax, minCross: minCross, maxCross: maxCross),
    );
  }

  List<double> _positionPanes(
    List<RenderBox> panes, {
    required List<double> extents,
    required double startOffset,
    required double gap,
    required double resolvedCross,
  }) {
    final isHorizontal = _axis == .horizontal;
    final paneOffsets = List<double>.filled(panes.length, 0.0);
    var cursor = startOffset;
    for (var i = 0; i < panes.length; i++) {
      paneOffsets[i] = cursor;
      final pane = panes[i];
      final pd = pane.parentData! as SplitParentData;
      final crossOffset = _resolveCrossOffset(
        resolvedCross: resolvedCross,
        childCross: _crossOf(pane.size),
      );
      pd.offset = isHorizontal ? Offset(cursor, crossOffset) : Offset(crossOffset, cursor);
      cursor += extents[i] + gap;
    }
    _seamOffsets = [
      for (var i = 0; i < panes.length - 1; i++) paneOffsets[i] + extents[i] + (gap / 2),
    ];
    return paneOffsets;
  }

  void _layoutHandles(
    List<RenderBox> handles, {
    required int paneCount,
    required List<double> paneOffsets,
    required List<double> extents,
    required double gap,
  }) {
    final isHorizontal = _axis == .horizontal;
    for (final handle in handles) {
      final pd = handle.parentData! as SplitParentData;
      final idx = pd.index;
      if (idx < 0 || idx >= paneCount - 1) {
        handle.layout(BoxConstraints.tight(.zero), parentUsesSize: true);
        pd.offset = .zero;
        continue;
      }

      final seam = paneOffsets[idx] + extents[idx] + (gap / 2);
      final BoxConstraints handleConstraints = isHorizontal
          ? .tightFor(width: _handleHitThickness, height: size.height)
          : .tightFor(width: size.width, height: _handleHitThickness);
      handle.layout(handleConstraints, parentUsesSize: true);

      if (isHorizontal) {
        final maxLeft = math.max(0.0, size.width - _handleHitThickness);
        pd.offset = Offset((seam - _handleHitThickness / 2).clamp(0.0, maxLeft), 0.0);
      } else {
        final maxTop = math.max(0.0, size.height - _handleHitThickness);
        pd.offset = Offset(0.0, (seam - _handleHitThickness / 2).clamp(0.0, maxTop));
      }
    }
  }

  double _mainOf(Size s) => _axis == .horizontal ? s.width : s.height;
  double _crossOf(Size s) => _axis == .horizontal ? s.height : s.width;
  ({double min, double max}) _tightRange(double value) => (min: value, max: value);

  ({double min, double max}) _resolvePaneCrossConstraints(
    LayoutBounds paneBounds,
    double maxCross,
  ) {
    final range = paneBounds.resolveAxisRange(_axis.opposite, limit: maxCross);
    if (maxCross.isFinite && _crossAlignment == .stretch) {
      return (min: range.max, max: range.max);
    }
    return range;
  }

  BoxConstraints _makePaneConstraints({
    required ({double min, double max}) main,
    required ({double min, double max}) cross,
  }) => _axis == .horizontal
      ? BoxConstraints(
          minWidth: main.min,
          maxWidth: main.max,
          minHeight: cross.min,
          maxHeight: cross.max,
        )
      : BoxConstraints(
          minWidth: cross.min,
          maxWidth: cross.max,
          minHeight: main.min,
          maxHeight: main.max,
        );

  double _resolveCrossExtent(
    double measuredCrossMax, {
    required double minCross,
    required double maxCross,
  }) {
    if (maxCross.isFinite && (_crossAlignment == .stretch || minCross >= maxCross)) {
      return maxCross;
    }
    return measuredCrossMax.clamp(minCross, maxCross).toDouble();
  }

  ({double startOffset, double gap}) _resolveMainAxisPlacement({
    required double freeSpace,
    required int paneCount,
  }) => switch (_mainAlignment) {
    .start => (startOffset: 0.0, gap: _spacing),
    .center => (startOffset: freeSpace / 2, gap: _spacing),
    .end => (startOffset: freeSpace, gap: _spacing),
    .spaceBetween => (
      startOffset: 0.0,
      gap: paneCount > 1 ? _spacing + (freeSpace / (paneCount - 1)) : _spacing,
    ),
  };

  double _resolveCrossOffset({required double resolvedCross, required double childCross}) =>
      switch (_crossAlignment) {
        .start => 0.0,
        .center || .stretch => math.max(0.0, (resolvedCross - childCross) / 2),
        .end => math.max(0.0, resolvedCross - childCross),
      };
}
