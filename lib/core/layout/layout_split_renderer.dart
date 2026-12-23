import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';

/// Parent data attached to children of [RenderSplitLayout], tagging each child as either
/// a layout pane (`isHandle == false`) or an overlaid divider handle (`isHandle == true`).
class SplitParentData extends ContainerBoxParentData<RenderBox> {
  bool isHandle = false;
  int index = 0;
  LayoutSize paneSize = const FlexSize(1.0);
}

/// Marks a child of [SplitLayoutBox] as a layout pane at [index] with sizing spec [paneSize].
class const SplitPaneSlot({
  super.key,
  required final int index,
  required final LayoutSize paneSize,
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

/// Multi-child widget backing [SplitContainer], laying out panes and overlaid resize handles
/// via [RenderSplitLayout].
class const SplitLayoutBox({
  super.key,
  required final LayoutAxis axis,
  final LayoutAlign mainAlignment = LayoutAlign.start,
  required final double spacing,
  final Color? dividerColor,
  final double dividerThickness = 1.0,
  required super.children,
}) extends MultiChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderSplitLayout(
      axis: axis,
      mainAlignment: mainAlignment,
      spacing: spacing,
      dividerColor: dividerColor,
      dividerThickness: dividerThickness,
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderSplitLayout renderObject) {
    renderObject
      ..axis = axis
      ..mainAlignment = mainAlignment
      ..spacing = spacing
      ..dividerColor = dividerColor
      ..dividerThickness = dividerThickness;
  }
}

/// Custom [RenderBox] for [SplitContainer] that lays out panes via [solveSplitExtents] and
/// overlays resize handles directly on pane seams with zero layout shift between runtime and
/// edit modes.
///
/// Layout runs in 5 passes for bounded main axes:
/// 1. Measure [FitContentSize] panes with loose main constraints.
/// 2. Solve exact pixel extents for every pane via [solveSplitExtents].
/// 3. Lay out remaining (or resized) panes with tight solved extents.
/// 4. Position panes sequentially with [spacing] and [mainAlignment].
/// 5. Position overlaid resize handles centered on inter-pane seams.
class RenderSplitLayout({
  required LayoutAxis axis,
  LayoutAlign mainAlignment = LayoutAlign.start,
  required double spacing,
  Color? dividerColor,
  double dividerThickness = 1.0,
}) extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, SplitParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, SplitParentData> {
  static const double _handleHitThickness = 10.0;

  LayoutAxis _axis = axis;
  set axis(LayoutAxis value) {
    if (_axis == value) return;
    _axis = value;
    markNeedsLayout();
  }

  LayoutAlign _mainAlignment = mainAlignment;
  set mainAlignment(LayoutAlign value) {
    if (_mainAlignment == value) return;
    _mainAlignment = value;
    markNeedsLayout();
  }

  double _spacing = spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  Color? _dividerColor = dividerColor;
  set dividerColor(Color? value) {
    if (_dividerColor == value) return;
    _dividerColor = value;
    markNeedsPaint();
  }

  double _dividerThickness = dividerThickness;
  set dividerThickness(double value) {
    if (_dividerThickness == value) return;
    _dividerThickness = value;
    markNeedsPaint();
  }

  List<double> _lastPaneExtents = const [];
  List<double> _seamOffsets = const [];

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

    final isHorizontal = _axis == LayoutAxis.horizontal;
    final maxMain = isHorizontal ? constraints.maxWidth : constraints.maxHeight;
    final maxCross = isHorizontal ? constraints.maxHeight : constraints.maxWidth;
    final totalSpacing = panes.length > 1 ? _spacing * (panes.length - 1) : 0.0;

    late final List<double> extents;
    late final double usedMain;
    late final double resolvedMain;
    late final double resolvedCross;

    if (!maxMain.isFinite) {
      // Unbounded main axis (e.g. nested inside a FitContent parent): size to intrinsic sum.
      extents = List<double>.filled(panes.length, 0.0);
      var crossMax = 0.0;
      for (var i = 0; i < panes.length; i++) {
        final pane = panes[i];
        final paneConstraints = isHorizontal
            ? BoxConstraints(
                minHeight: maxCross.isFinite ? maxCross : 0.0,
                maxHeight: maxCross.isFinite ? maxCross : double.infinity,
              )
            : BoxConstraints(
                minWidth: maxCross.isFinite ? maxCross : 0.0,
                maxWidth: maxCross.isFinite ? maxCross : double.infinity,
              );
        pane.layout(paneConstraints, parentUsesSize: true);
        extents[i] = isHorizontal ? pane.size.width : pane.size.height;
        crossMax = math.max(crossMax, isHorizontal ? pane.size.height : pane.size.width);
      }
      usedMain = extents.fold<double>(0.0, (a, b) => a + b) + totalSpacing;
      resolvedMain = usedMain;
      resolvedCross = maxCross.isFinite ? maxCross : crossMax;
    } else {
      final available = math.max(0.0, maxMain - totalSpacing);
      final sizes = <LayoutSize>[];
      final fitExtents = List<double?>.filled(panes.length, null);
      var measuredCrossMax = 0.0;

      // Pass 1: Measure FitContentSize panes to obtain their exact intrinsic extent.
      for (var i = 0; i < panes.length; i++) {
        final pane = panes[i];
        final spec = (pane.parentData! as SplitParentData).paneSize;
        sizes.add(spec);
        if (spec is FitContentSize) {
          final looseConstraints = isHorizontal
              ? BoxConstraints(
                  minWidth: 0.0,
                  maxWidth: available,
                  minHeight: maxCross.isFinite ? maxCross : 0.0,
                  maxHeight: maxCross.isFinite ? maxCross : double.infinity,
                )
              : BoxConstraints(
                  minWidth: maxCross.isFinite ? maxCross : 0.0,
                  maxWidth: maxCross.isFinite ? maxCross : double.infinity,
                  minHeight: 0.0,
                  maxHeight: available,
                );
          pane.layout(looseConstraints, parentUsesSize: true);
          fitExtents[i] = isHorizontal ? pane.size.width : pane.size.height;
          measuredCrossMax = math.max(
            measuredCrossMax,
            isHorizontal ? pane.size.height : pane.size.width,
          );
        }
      }

      // Pass 2: Solve exact pixel extents for all panes.
      extents = solveSplitExtents(availableExtent: available, sizes: sizes, fitExtents: fitExtents);

      // Pass 3: Lay out all panes with exact solved extents.
      for (var i = 0; i < panes.length; i++) {
        final pane = panes[i];
        // Skip re-layout if FitContentSize already laid out at this exact extent.
        if (sizes[i] is FitContentSize && fitExtents[i] == extents[i]) continue;
        final paneConstraints = isHorizontal
            ? BoxConstraints(
                minWidth: extents[i],
                maxWidth: extents[i],
                minHeight: maxCross.isFinite ? maxCross : 0.0,
                maxHeight: maxCross.isFinite ? maxCross : double.infinity,
              )
            : BoxConstraints(
                minWidth: maxCross.isFinite ? maxCross : 0.0,
                maxWidth: maxCross.isFinite ? maxCross : double.infinity,
                minHeight: extents[i],
                maxHeight: extents[i],
              );
        pane.layout(paneConstraints, parentUsesSize: true);
        if (!maxCross.isFinite) {
          measuredCrossMax = math.max(
            measuredCrossMax,
            isHorizontal ? pane.size.height : pane.size.width,
          );
        }
      }

      final minMain = isHorizontal ? constraints.minWidth : constraints.minHeight;
      final hasFlexChild = sizes.any((s) => s is FlexSize);
      usedMain = extents.fold<double>(0.0, (a, b) => a + b) + totalSpacing;
      // Shrink-wrap nested FitContentSize splits when no child requests flex space.
      resolvedMain = (minMain < maxMain && !hasFlexChild)
          ? math.max(minMain, math.min(maxMain, usedMain))
          : maxMain;
      resolvedCross = maxCross.isFinite ? maxCross : measuredCrossMax;
    }

    _lastPaneExtents = extents;
    size = constraints.constrain(
      isHorizontal ? Size(resolvedMain, resolvedCross) : Size(resolvedCross, resolvedMain),
    );

    // Pass 4: Position panes at their exact offsets honoring mainAlignment.
    final freeSpace = math.max(0.0, resolvedMain - usedMain);
    final (:startOffset, :gap) = _resolveMainAxisPlacement(
      freeSpace: freeSpace,
      paneCount: panes.length,
    );

    final paneOffsets = List<double>.filled(panes.length, 0.0);
    var cursor = startOffset;
    for (var i = 0; i < panes.length; i++) {
      paneOffsets[i] = cursor;
      final pd = panes[i].parentData! as SplitParentData;
      pd.offset = isHorizontal ? Offset(cursor, 0.0) : Offset(0.0, cursor);
      cursor += extents[i] + gap;
    }
    _seamOffsets = [
      for (var i = 0; i < panes.length - 1; i++) paneOffsets[i] + extents[i] + (gap / 2),
    ];

    // Pass 5: Position overlaid resize handles directly on top of pane seams (zero shift!).
    for (final handle in handles) {
      final pd = handle.parentData! as SplitParentData;
      final idx = pd.index;
      if (idx < 0 || idx >= panes.length - 1) {
        handle.layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
        pd.offset = Offset.zero;
        continue;
      }

      final seam = paneOffsets[idx] + extents[idx] + (gap / 2);
      final handleConstraints = isHorizontal
          ? BoxConstraints.tightFor(width: _handleHitThickness, height: size.height)
          : BoxConstraints.tightFor(width: size.width, height: _handleHitThickness);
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

  ({double startOffset, double gap}) _resolveMainAxisPlacement({
    required double freeSpace,
    required int paneCount,
  }) => switch (_mainAlignment) {
    LayoutAlign.start => (startOffset: 0.0, gap: _spacing),
    LayoutAlign.center => (startOffset: freeSpace / 2, gap: _spacing),
    LayoutAlign.end => (startOffset: freeSpace, gap: _spacing),
    LayoutAlign.spaceBetween => (
      startOffset: 0.0,
      gap: paneCount > 1 ? _spacing + (freeSpace / (paneCount - 1)) : _spacing,
    ),
  };

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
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

    // Paint optional split dividers snapped to crisp pixel boundaries on inter-pane seams.
    final color = _dividerColor;
    if (color != null && _dividerThickness > 0 && _seamOffsets.isNotEmpty) {
      final paint = Paint()
        ..color = color
        ..isAntiAlias = false;
      final isHorizontal = _axis == LayoutAxis.horizontal;
      final half = _dividerThickness / 2;
      for (final seam in _seamOffsets) {
        final pos = (seam - half).roundToDouble();
        final rect = isHorizontal
            ? Rect.fromLTWH(offset.dx + pos, offset.dy, _dividerThickness, size.height)
            : Rect.fromLTWH(offset.dx, offset.dy + pos, size.width, _dividerThickness);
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
}
