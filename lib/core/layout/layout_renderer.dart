import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';

// ====== Public API & Tree Scope =================================================================

/// Context passed to a zone's widget builder when rendering a [LayoutWidgetItem].
@immutable
class const LayoutWidgetRenderContext({
  required final GroupContainer group,
  required final bool isEditing,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) {
  bool get isHorizontalGroup => group.axis == LayoutAxis.horizontal;
  bool get isFitContent => group.size is FitContentSize;
}

typedef LayoutWidgetBuilder = Widget Function(
  BuildContext context,
  LayoutWidgetItem item,
  LayoutWidgetRenderContext renderContext,
);

typedef LayoutDragFeedbackBuilder = Widget Function(BuildContext context, String widgetType);

enum _DragKind { container, widget }

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
class const LayoutTreeView({
  super.key,
  required final LayoutNode root,
  required final LayoutWidgetBuilder widgetBuilder,
  required final LayoutDragFeedbackBuilder dragFeedbackBuilder,
  final LayoutEditController? editController,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  final ValueChanged<bool>? onWidgetDragChanged,
}) extends StatefulWidget {
  @override
  State<LayoutTreeView> createState() => _LayoutTreeViewState();
}

class _LayoutTreeViewState extends State<LayoutTreeView> {
  _DragKind? _activeDrag;
  MouseCursor? _activeCursor;

  Widget? _cachedRootView;
  LayoutNode? _cachedRoot;
  bool? _cachedBoundedWidth;
  bool? _cachedBoundedHeight;

  void _setActiveCursor(MouseCursor? cursor) {
    if (_activeCursor == cursor) return;
    widget.onCursorOverrideChanged?.call(cursor);
    if (mounted) {
      setState(() => _activeCursor = cursor);
    } else {
      _activeCursor = cursor;
    }
  }

  void _setActiveDrag(_DragKind? kind) {
    _setActiveCursor(kind != null ? SystemMouseCursors.grabbing : null);
    if (_activeDrag != kind) {
      final wasWidget = _activeDrag == _DragKind.widget;
      final isWidget = kind == _DragKind.widget;
      if (mounted) {
        setState(() => _activeDrag = kind);
      } else {
        _activeDrag = kind;
      }
      if (wasWidget != isWidget) {
        widget.onWidgetDragChanged?.call(isWidget);
      }
    }
  }

  @override
  void dispose() {
    if (_activeDrag == _DragKind.widget) {
      widget.onWidgetDragChanged?.call(false);
    }
    if (_activeCursor != null) {
      widget.onCursorOverrideChanged?.call(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.editController;
    final rootNodeView = LayoutBuilder(
      builder: (context, constraints) {
        final boundedW = constraints.hasBoundedWidth;
        final boundedH = constraints.hasBoundedHeight;
        if (_cachedRootView == null ||
            !identical(_cachedRoot, widget.root) ||
            _cachedBoundedWidth != boundedW ||
            _cachedBoundedHeight != boundedH) {
          _cachedRoot = widget.root;
          _cachedBoundedWidth = boundedW;
          _cachedBoundedHeight = boundedH;
          _cachedRootView = _LayoutNodeView(
            node: widget.root,
            isRoot: true,
            hasBoundedWidth: boundedW,
            hasBoundedHeight: boundedH,
          );
        }
        return _cachedRootView!;
      },
    );

    if (controller == null) {
      return _LayoutTreeScope(
        widgetBuilder: widget.widgetBuilder,
        dragFeedbackBuilder: widget.dragFeedbackBuilder,
        editController: null,
        selectedNodeId: null,
        activeCursorOverride: null,
        activeDrag: null,
        onCursorOverrideChanged: _setActiveCursor,
        onDragKindChanged: null,
        child: rootNodeView,
      );
    }

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final activeController = editState.isEditing ? controller : null;
        // Always keep Stack mounted while editing so starting a container drag
        // doesn't swap element types and unmount the active Draggable subtree.
        final content = !editState.isEditing
            ? rootNodeView
            : Stack(
                fit: StackFit.passthrough,
                clipBehavior: Clip.none,
                children: [
                  rootNodeView,
                  if (_activeDrag == _DragKind.container) ...[
                    _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.top),
                    _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.bottom),
                    _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.left),
                    _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.right),
                  ],
                ],
              );

        return _LayoutTreeScope(
          widgetBuilder: widget.widgetBuilder,
          dragFeedbackBuilder: widget.dragFeedbackBuilder,
          editController: activeController,
          selectedNodeId: editState.isEditing ? editState.selectedNode?.id : null,
          activeCursorOverride: _activeCursor,
          activeDrag: editState.isEditing ? _activeDrag : null,
          onCursorOverrideChanged: _setActiveCursor,
          onDragKindChanged: editState.isEditing ? _setActiveDrag : null,
          child: MouseRegion(cursor: _activeCursor ?? MouseCursor.defer, child: content),
        );
      },
    );
  }
}

class const _LayoutTreeScope({
  required final LayoutWidgetBuilder widgetBuilder,
  required final LayoutDragFeedbackBuilder dragFeedbackBuilder,
  required final LayoutEditController? editController,
  required final String? selectedNodeId,
  required final MouseCursor? activeCursorOverride,
  required final _DragKind? activeDrag,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  required final ValueChanged<_DragKind?>? onDragKindChanged,
  required super.child,
}) extends InheritedWidget {
  bool get isDraggingWidget => activeDrag == _DragKind.widget;

  static _LayoutTreeScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LayoutTreeScope>()!;

  static _LayoutTreeScope? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_LayoutTreeScope>();

  @override
  bool updateShouldNotify(_LayoutTreeScope oldWidget) =>
      widgetBuilder != oldWidget.widgetBuilder ||
      dragFeedbackBuilder != oldWidget.dragFeedbackBuilder ||
      editController != oldWidget.editController ||
      selectedNodeId != oldWidget.selectedNodeId ||
      activeCursorOverride != oldWidget.activeCursorOverride ||
      activeDrag != oldWidget.activeDrag ||
      onCursorOverrideChanged != oldWidget.onCursorOverrideChanged ||
      onDragKindChanged != oldWidget.onDragKindChanged;
}

// ====== Node Dispatch ===========================================================================

class const _LayoutNodeView({
  super.key,
  required final LayoutNode node,
  required final bool isRoot,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return switch (node) {
      final SplitContainer split => _SplitContainerView(
        split: split,
        hasBoundedWidth: hasBoundedWidth,
        hasBoundedHeight: hasBoundedHeight,
      ),
      final GroupContainer group => _GroupContainerView(
        group: group,
        isRoot: isRoot,
        hasBoundedWidth: hasBoundedWidth,
        hasBoundedHeight: hasBoundedHeight,
      ),
    };
  }
}

// ====== Split Container & Resize Handles ========================================================

class const _SplitContainerView({
  required final SplitContainer split,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatefulWidget {
  @override
  State<_SplitContainerView> createState() => _SplitContainerViewState();
}

class _SplitContainerViewState extends State<_SplitContainerView> {
  final GlobalKey _splitBoxKey = GlobalKey();

  double? _extentOfPane(int index) {
    final renderObj = _splitBoxKey.currentContext?.findRenderObject();
    if (renderObj is _RenderSplitLayout) {
      return renderObj.extentOfPane(index);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final split = widget.split;
    final isEditing = scope.editController != null;
    final isSelected = isEditing && scope.selectedNodeId == split.id;
    final isHorizontal = split.axis == LayoutAxis.horizontal;
    final colorScheme = Theme.of(context).colorScheme;

    final slotChildren = <Widget>[];

    // Pane children (always identical geometry in normal & edit modes).
    for (var i = 0; i < split.children.length; i++) {
      final child = split.children[i];
      final childIsFit = child.size is FitContentSize;
      final childHasBoundedWidth = isHorizontal
          ? (!childIsFit && widget.hasBoundedWidth)
          : widget.hasBoundedWidth;
      final childHasBoundedHeight = isHorizontal
          ? widget.hasBoundedHeight
          : (!childIsFit && widget.hasBoundedHeight);

      slotChildren.add(
        _SplitPaneSlot(
          key: ValueKey('pane_${child.id}'),
          index: i,
          paneSize: child.size,
          child: _LayoutNodeView(
            key: ValueKey(child.id),
            node: child,
            isRoot: false,
            hasBoundedWidth: childHasBoundedWidth,
            hasBoundedHeight: childHasBoundedHeight,
          ),
        ),
      );
    }

    // Overlaid resize handles (only added in edit mode; zero effect on pane positions).
    if (isEditing) {
      for (var i = 0; i < split.children.length - 1; i++) {
        final first = split.children[i];
        final second = split.children[i + 1];
        if (!canResizeDivider(first.size, second.size)) continue;

        slotChildren.add(
          _SplitHandleSlot(
            key: ValueKey('handle_${split.id}_$i'),
            dividerIndex: i,
            child: _OverlayResizeHandle(
              splitId: split.id,
              dividerIndex: i,
              axis: split.axis,
              firstSize: first.size,
              secondSize: second.size,
              readPaneExtent: _extentOfPane,
            ),
          ),
        );
      }
    }

    final splitBox = Padding(
      padding: split.padding,
      child: _SplitLayoutBox(
        key: _splitBoxKey,
        axis: split.axis,
        spacing: split.spacing,
        children: slotChildren,
      ),
    );

    if (!isEditing) return splitBox;

    // Subtle selection outline when a SplitContainer itself is selected.
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        splitBox,
        if (isSelected)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.primary.withValues(alpha: 0.9), width: 1.5),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class const _ActiveResize({
  required final double startPointer,
  required final LayoutSize firstStartSize,
  required final LayoutSize secondStartSize,
  required final double firstStartExtent,
  required final double secondStartExtent,
  required final LayoutEditController edit,
  required final ValueChanged<MouseCursor?> setCursor,
});

class const _OverlayResizeHandle({
  required final String splitId,
  required final int dividerIndex,
  required final LayoutAxis axis,
  required final LayoutSize firstSize,
  required final LayoutSize secondSize,
  required final double? Function(int paneIndex) readPaneExtent,
}) extends StatefulWidget {
  @override
  State<_OverlayResizeHandle> createState() => _OverlayResizeHandleState();
}

class _OverlayResizeHandleState extends State<_OverlayResizeHandle> {
  bool _hovered = false;
  _ActiveResize? _drag;

  bool get _dragging => _drag != null;
  bool get _isHorizontal => widget.axis == LayoutAxis.horizontal;

  void _onDragStart(Offset globalPosition) {
    final scope = _LayoutTreeScope.read(context);
    final edit = scope?.editController;
    final firstExtent = widget.readPaneExtent(widget.dividerIndex);
    final secondExtent = widget.readPaneExtent(widget.dividerIndex + 1);
    if (edit == null || firstExtent == null || secondExtent == null) return;

    final setCursor = scope!.onCursorOverrideChanged;
    _drag = _ActiveResize(
      startPointer: _isHorizontal ? globalPosition.dx : globalPosition.dy,
      firstStartSize: widget.firstSize,
      secondStartSize: widget.secondSize,
      firstStartExtent: firstExtent,
      secondStartExtent: secondExtent,
      edit: edit,
      setCursor: setCursor,
    );

    edit.beginResize();
    setCursor(_isHorizontal ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown);
    setState(() {});
  }

  void _onDragUpdate(Offset globalPosition) {
    final drag = _drag;
    if (drag == null) return;

    final current = _isHorizontal ? globalPosition.dx : globalPosition.dy;
    drag.edit.updateResize(
      splitId: widget.splitId,
      dividerIndex: widget.dividerIndex,
      firstStartSize: drag.firstStartSize,
      secondStartSize: drag.secondStartSize,
      firstStartExtent: drag.firstStartExtent,
      secondStartExtent: drag.secondStartExtent,
      deltaPixels: current - drag.startPointer,
    );
  }

  void _onDragEnd() {
    final drag = _drag;
    _drag = null;
    drag?.edit.endResize();
    drag?.setCursor(null);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final drag = _drag;
    if (drag != null) {
      drag.edit.endResize();
      drag.setCursor(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final cursor = scope.activeCursorOverride != null
        ? MouseCursor.defer
        : (_isHorizontal ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown);
    final thickness = _dragging
        ? 2.5
        : _hovered
        ? 2.0
        : 0.0;

    return MouseRegion(
      cursor: cursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: _isHorizontal ? (d) => _onDragStart(d.globalPosition) : null,
        onHorizontalDragUpdate: _isHorizontal ? (d) => _onDragUpdate(d.globalPosition) : null,
        onHorizontalDragEnd: _isHorizontal ? (_) => _onDragEnd() : null,
        onHorizontalDragCancel: _isHorizontal ? _onDragEnd : null,
        onVerticalDragStart: !_isHorizontal ? (d) => _onDragStart(d.globalPosition) : null,
        onVerticalDragUpdate: !_isHorizontal ? (d) => _onDragUpdate(d.globalPosition) : null,
        onVerticalDragEnd: !_isHorizontal ? (_) => _onDragEnd() : null,
        onVerticalDragCancel: !_isHorizontal ? _onDragEnd : null,
        child: Tooltip(
          message: 'Drag to resize',
          waitDuration: const Duration(milliseconds: 500),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: _isHorizontal ? thickness : double.infinity,
              height: _isHorizontal ? double.infinity : thickness,
              decoration: BoxDecoration(
                color: _dragging
                    ? colorScheme.onSurface.withValues(alpha: 0.90)
                    : _hovered
                    ? colorScheme.onSurface.withValues(alpha: 0.55)
                    : Colors.transparent,
                boxShadow: _dragging
                    ? [
                        BoxShadow(
                          color: colorScheme.onSurface.withValues(alpha: 0.25),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ====== Split RenderBox =========================================================================

class _SplitParentData extends ContainerBoxParentData<RenderBox> {
  bool isHandle = false;
  int index = 0;
  LayoutSize paneSize = const FlexSize(1.0);
}

class const _SplitPaneSlot({
  super.key,
  required final int index,
  required final LayoutSize paneSize,
  required super.child,
}) extends ParentDataWidget<_SplitParentData> {
  @override
  void applyParentData(RenderObject renderObject) {
    final pd = renderObject.parentData! as _SplitParentData;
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
  Type get debugTypicalAncestorWidgetClass => _SplitLayoutBox;
}

class const _SplitHandleSlot({super.key, required final int dividerIndex, required super.child})
    extends ParentDataWidget<_SplitParentData> {
  @override
  void applyParentData(RenderObject renderObject) {
    final pd = renderObject.parentData! as _SplitParentData;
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
  Type get debugTypicalAncestorWidgetClass => _SplitLayoutBox;
}

class const _SplitLayoutBox({
  super.key,
  required final LayoutAxis axis,
  required final double spacing,
  required super.children,
}) extends MultiChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSplitLayout(axis: axis, spacing: spacing);
  }

  @override
  void updateRenderObject(BuildContext context, _RenderSplitLayout renderObject) {
    renderObject
      ..axis = axis
      ..spacing = spacing;
  }
}

class _RenderSplitLayout({required LayoutAxis axis, required double spacing})
    extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SplitParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SplitParentData> {
  static const double _handleHitThickness = 10.0;

  LayoutAxis _axis = axis;
  set axis(LayoutAxis value) {
    if (_axis == value) return;
    _axis = value;
    markNeedsLayout();
  }

  double _spacing = spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  List<double> _lastPaneExtents = const [];

  double? extentOfPane(int index) {
    if (index < 0 || index >= _lastPaneExtents.length) return null;
    return _lastPaneExtents[index];
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SplitParentData) {
      child.parentData = _SplitParentData();
    }
  }

  @override
  void performLayout() {
    final panes = <RenderBox>[];
    final handles = <RenderBox>[];

    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _SplitParentData;
      if (pd.isHandle) {
        handles.add(child);
      } else {
        panes.add(child);
      }
      child = pd.nextSibling;
    }

    if (panes.isEmpty) {
      _lastPaneExtents = const [];
      size = constraints.smallest;
      return;
    }

    final isHorizontal = _axis == LayoutAxis.horizontal;
    final maxMain = isHorizontal ? constraints.maxWidth : constraints.maxHeight;
    final maxCross = isHorizontal ? constraints.maxHeight : constraints.maxWidth;
    final totalSpacing = panes.length > 1 ? _spacing * (panes.length - 1) : 0.0;

    late final List<double> extents;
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
      resolvedMain = extents.fold<double>(0.0, (a, b) => a + b) + totalSpacing;
      resolvedCross = maxCross.isFinite ? maxCross : crossMax;
    } else {
      final available = math.max(0.0, maxMain - totalSpacing);
      final sizes = <LayoutSize>[];
      final fitExtents = List<double?>.filled(panes.length, null);
      var measuredCrossMax = 0.0;

      // Pass 1: Measure FitContentSize panes to obtain their exact intrinsic extent.
      for (var i = 0; i < panes.length; i++) {
        final pane = panes[i];
        final spec = (pane.parentData! as _SplitParentData).paneSize;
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

      resolvedMain = maxMain;
      resolvedCross = maxCross.isFinite ? maxCross : measuredCrossMax;
    }

    _lastPaneExtents = extents;
    size = constraints.constrain(
      isHorizontal ? Size(resolvedMain, resolvedCross) : Size(resolvedCross, resolvedMain),
    );

    // Pass 4: Position panes at their exact offsets.
    final paneOffsets = List<double>.filled(panes.length, 0.0);
    var cursor = 0.0;
    for (var i = 0; i < panes.length; i++) {
      paneOffsets[i] = cursor;
      final pd = panes[i].parentData! as _SplitParentData;
      pd.offset = isHorizontal ? Offset(cursor, 0.0) : Offset(0.0, cursor);
      cursor += extents[i] + _spacing;
    }

    // Pass 5: Position overlaid resize handles directly on top of pane seams (zero shift!).
    for (final handle in handles) {
      final pd = handle.parentData! as _SplitParentData;
      final idx = pd.index;
      if (idx < 0 || idx >= panes.length - 1) {
        handle.layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
        pd.offset = Offset.zero;
        continue;
      }

      final seam = paneOffsets[idx] + extents[idx] + (_spacing / 2);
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

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }
}

// ====== Group Container & Container Drag/Drop ===================================================

class const _GroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatefulWidget {
  @override
  State<_GroupContainerView> createState() => _GroupContainerViewState();
}

class _GroupContainerViewState extends State<_GroupContainerView> {
  bool _hovered = false;
  bool _badgeHovered = false;
  LayoutDropZone? _nodeDropZone;

  bool get _isHorizontal => widget.group.axis == LayoutAxis.horizontal;

  void _updateNodeDropZone(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.width <= 0 || box.size.height <= 0) return;
    final local = box.globalToLocal(globalOffset);
    final nx = (local.dx / box.size.width).clamp(0.0, 1.0);
    final ny = (local.dy / box.size.height).clamp(0.0, 1.0);

    final dLeft = nx;
    final dRight = 1.0 - nx;
    final dTop = ny;
    final dBottom = 1.0 - ny;
    final minEdge = math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));

    final LayoutDropZone nextZone;
    if (minEdge >= 0.28) {
      nextZone = LayoutDropZone.swap;
    } else if (minEdge == dLeft) {
      nextZone = LayoutDropZone.left;
    } else if (minEdge == dRight) {
      nextZone = LayoutDropZone.right;
    } else if (minEdge == dTop) {
      nextZone = LayoutDropZone.top;
    } else {
      nextZone = LayoutDropZone.bottom;
    }

    if (_nodeDropZone != nextZone) {
      setState(() => _nodeDropZone = nextZone);
    }
  }

  Widget _buildFlexContent(
    BuildContext context,
    _LayoutTreeScope scope, {
    required bool isEditing,
  }) {
    final group = widget.group;
    final isHorizontal = _isHorizontal;
    final hasBoundedMain = isHorizontal ? widget.hasBoundedWidth : widget.hasBoundedHeight;
    final hasBoundedCross = isHorizontal ? widget.hasBoundedHeight : widget.hasBoundedWidth;
    final effectiveCrossAlign =
        (group.crossAlignment == LayoutCrossAlign.stretch && !hasBoundedCross)
        ? CrossAxisAlignment.center
        : group.crossAlignment.crossAxis;

    final renderContext = LayoutWidgetRenderContext(
      group: group,
      isEditing: isEditing,
      hasBoundedWidth: widget.hasBoundedWidth,
      hasBoundedHeight: widget.hasBoundedHeight,
    );

    final children = <Widget>[];
    for (var i = 0; i < group.items.length; i++) {
      if (i > 0 && group.gap > 0 && group.mainAlignment != LayoutAlign.spaceBetween) {
        children.add(isHorizontal ? SizedBox(width: group.gap) : SizedBox(height: group.gap));
      }

      final item = group.items[i];
      final built = scope.widgetBuilder(context, item, renderContext);

      if (!isEditing) {
        children.add(built);
      } else {
        // If the host builder wrapped an expanding widget in Expanded/Flexible, lift that
        // Flex ParentDataWidget outside _EditableGroupWidget so it stays a direct Flex child.
        if (built is Flexible) {
          children.add(
            Flexible(
              flex: built.flex,
              fit: built.fit,
              child: _EditableGroupWidget(
                item: item,
                index: i,
                groupId: group.id,
                axis: group.axis,
                suppressHover: _badgeHovered,
                child: built.child,
              ),
            ),
          );
        } else {
          children.add(
            _EditableGroupWidget(
              item: item,
              index: i,
              groupId: group.id,
              axis: group.axis,
              suppressHover: _badgeHovered,
              child: built,
            ),
          );
        }
      }
    }

    return Padding(
      padding: group.padding,
      child: Flex(
        direction: isHorizontal ? Axis.horizontal : Axis.vertical,
        mainAxisAlignment: group.mainAlignment.mainAxis,
        mainAxisSize: hasBoundedMain ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: effectiveCrossAlign,
        children: children,
      ),
    );
  }

  Widget _buildTagBadge(
    BuildContext context,
    _LayoutTreeScope scope, {
    required bool isSelected,
    required bool canDragContainer,
  }) {
    final group = widget.group;
    final colorScheme = Theme.of(context).colorScheme;
    final tag = '${_isHorizontal ? 'Row' : 'Col'} · ${group.size.shortLabel}';

    final badgeBg = isSelected
        ? colorScheme.primary
        : _badgeHovered
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHigh;
    final badgeFg = isSelected
        ? colorScheme.onPrimary
        : _badgeHovered
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;

    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      padding: const .symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: const BorderRadius.only(bottomRight: Radius.circular(4)),
        border: _badgeHovered && !isSelected
            ? Border(
                right: BorderSide(color: colorScheme.primary.withValues(alpha: 0.75)),
                bottom: BorderSide(color: colorScheme.primary.withValues(alpha: 0.75)),
              )
            : null,
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          if (canDragContainer) ...[
            Icon(LucideIcons.gripVertical, size: 9, color: badgeFg),
            const SizedBox(width: 2),
          ],
          Text(
            tag,
            style: TextStyle(
              fontFamily: 'jetbrains_mono',
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: badgeFg,
            ),
          ),
        ],
      ),
    );

    if (!canDragContainer) {
      return IgnorePointer(child: badge);
    }

    final onDragKindChanged = scope.onDragKindChanged;
    return Tooltip(
      message: 'Drag container to move or swap',
      waitDuration: const Duration(milliseconds: 500),
      child: Draggable<LayoutNodeDragPayload>(
        data: LayoutNodeDragPayload(nodeId: group.id, label: tag),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () {
          if (_badgeHovered) setState(() => _badgeHovered = false);
          onDragKindChanged?.call(_DragKind.container);
        },
        // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
        onDragCompleted: () => onDragKindChanged?.call(null),
        onDraggableCanceled: (_, _) => onDragKindChanged?.call(null),
        feedback: _ContainerDragFeedback(label: group.name != null ? '${group.name} · $tag' : tag),
        child: MouseRegion(
          cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.grab,
          onEnter: (_) => setState(() => _badgeHovered = true),
          onExit: (_) => setState(() => _badgeHovered = false),
          child: badge,
        ),
      ),
    );
  }

  Widget _buildGroupBody(
    BuildContext context,
    _LayoutTreeScope scope, {
    required bool isSelected,
    required bool isWidgetDropHover,
    required LayoutDropZone? nodeZone,
  }) {
    final group = widget.group;
    final colorScheme = Theme.of(context).colorScheme;
    final canDragContainer = !widget.isRoot;
    final dimSelection = scope.isDraggingWidget;
    final emphasizeContainer = (isSelected || _badgeHovered) && !dimSelection;

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (group.items.isEmpty)
          Center(
            child: Text(
              isWidgetDropHover ? 'Drop widget here' : 'Empty ${_isHorizontal ? 'Row' : 'Col'}',
              maxLines: 1,
              overflow: .ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: isWidgetDropHover
                    ? colorScheme.tertiary
                    : emphasizeContainer
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          )
        else
          _buildFlexContent(context, scope, isEditing: true),

        // Overlaid selection / hover / drop chrome — zero layout shift!
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              decoration: BoxDecoration(
                color: isWidgetDropHover
                    ? colorScheme.tertiary.withValues(alpha: 0.10)
                    : emphasizeContainer
                    ? colorScheme.primary.withValues(alpha: 0.06)
                    : Colors.transparent,
                border: Border.all(
                  color: isWidgetDropHover
                      ? colorScheme.tertiary.withValues(alpha: 0.9)
                      : isSelected
                      ? (dimSelection
                            ? colorScheme.primary.withValues(alpha: 0.30)
                            : colorScheme.primary)
                      : _badgeHovered
                      ? colorScheme.primary.withValues(alpha: 0.85)
                      : (_hovered && !dimSelection)
                      ? colorScheme.onSurfaceVariant.withValues(alpha: 0.45)
                      : colorScheme.outlineVariant.withValues(alpha: 0.30),
                  width: isWidgetDropHover || emphasizeContainer ? 2.0 : 1.0,
                ),
              ),
            ),
          ),
        ),

        if (nodeZone != null) _ContainerDropPreview(zone: nodeZone),

        if (isSelected || _hovered || canDragContainer)
          Positioned(
            top: 0,
            left: 0,
            child: AnimatedOpacity(
              opacity: dimSelection ? 0.35 : 1.0,
              duration: const Duration(milliseconds: 110),
              child: _buildTagBadge(
                context,
                scope,
                isSelected: isSelected,
                canDragContainer: canDragContainer,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final group = widget.group;
    final edit = scope.editController;

    if (edit == null) {
      return group.items.isEmpty
          ? const SizedBox.shrink()
          : _buildFlexContent(context, scope, isEditing: false);
    }

    final isSelected = scope.selectedNodeId == group.id;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => edit.select(group.id),
        child: DragTarget<LayoutWidgetDragPayload>(
          onWillAcceptWithDetails: (_) => true,
          onAcceptWithDetails: (details) => edit.placeWidget(
            payload: details.data,
            targetGroupId: group.id,
            targetIndex: group.items.length,
          ),
          builder: (context, widgetCandidates, _) {
            final isWidgetDropHover = widgetCandidates.isNotEmpty;
            return DragTarget<LayoutNodeDragPayload>(
              onWillAcceptWithDetails: (d) => d.data.nodeId != group.id,
              onMove: (details) => _updateNodeDropZone(details.offset),
              onLeave: (_) {
                if (_nodeDropZone != null) setState(() => _nodeDropZone = null);
              },
              onAcceptWithDetails: (details) {
                final zone = _nodeDropZone ?? LayoutDropZone.swap;
                setState(() => _nodeDropZone = null);
                edit.moveNode(sourceId: details.data.nodeId, targetId: group.id, zone: zone);
              },
              builder: (context, nodeCandidates, _) => _buildGroupBody(
                context,
                scope,
                isSelected: isSelected,
                isWidgetDropHover: isWidgetDropHover,
                nodeZone: nodeCandidates.isNotEmpty ? _nodeDropZone : null,
              ),
            );
          },
        ),
      ),
    );
  }
}

class const _ContainerDragFeedback({required final String label}) extends StatelessWidget {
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

class const _ContainerDropPreview({required final LayoutDropZone zone}) extends StatelessWidget {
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

class const _RootEdgeDropStrip({required final String rootId, required final LayoutDropZone zone})
    extends StatelessWidget {
  static const double _stripThickness = 12.0;

  @override
  Widget build(BuildContext context) {
    final editController = _LayoutTreeScope.of(context).editController!;
    final colorScheme = Theme.of(context).colorScheme;
    final isTop = zone == LayoutDropZone.top;
    final isBottom = zone == LayoutDropZone.bottom;
    final isLeft = zone == LayoutDropZone.left;
    final isRight = zone == LayoutDropZone.right;

    return Positioned(
      top: isBottom ? null : 0,
      bottom: isTop ? null : 0,
      left: isRight ? null : 0,
      right: isLeft ? null : 0,
      height: (isTop || isBottom) ? _stripThickness : null,
      width: (isLeft || isRight) ? _stripThickness : null,
      child: DragTarget<LayoutNodeDragPayload>(
        onWillAcceptWithDetails: (d) => d.data.nodeId != rootId,
        onAcceptWithDetails: (d) => editController.moveNode(
          sourceId: d.data.nodeId,
          targetId: rootId,
          zone: zone,
          dockToRoot: true,
        ),
        builder: (context, candidates, _) {
          if (candidates.isEmpty) return const SizedBox.expand();
          return IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.45),
                border: Border.all(color: colorScheme.primary, width: 1.5),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ====== Editable Group Widget ===================================================================

/// Editable widget wrapper:
/// - Wraps the real widget in [IgnorePointer] so drags move the item instead of clicking/seeking.
/// - Detects leading-half vs trailing-half pointer hover during drag and overlays an insertion line.
class const _EditableGroupWidget({
  required final LayoutWidgetItem item,
  required final int index,
  required final String groupId,
  required final LayoutAxis axis,
  final bool suppressHover = false,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_EditableGroupWidget> createState() => _EditableGroupWidgetState();
}

class _EditableGroupWidgetState extends State<_EditableGroupWidget> {
  bool _hovered = false;
  bool? _insertBefore; // null = no drag over; true = leading edge; false = trailing edge

  bool get _isHorizontal => widget.axis == LayoutAxis.horizontal;

  void _updateSide(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalOffset);
    final before = _isHorizontal ? local.dx < box.size.width / 2 : local.dy < box.size.height / 2;
    if (_insertBefore != before) {
      setState(() => _insertBefore = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final editController = scope.editController!;
    final onDragKindChanged = scope.onDragKindChanged;
    final colorScheme = Theme.of(context).colorScheme;

    final draggable = Draggable<LayoutWidgetDragPayload>(
      data: LayoutWidgetDragPayload(widgetType: widget.item.type, sourceItemId: widget.item.id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => onDragKindChanged?.call(_DragKind.widget),
      // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
      onDragCompleted: () => onDragKindChanged?.call(null),
      onDraggableCanceled: (_, _) => onDragKindChanged?.call(null),
      feedback: scope.dragFeedbackBuilder(context, widget.item.type),
      childWhenDragging: Opacity(opacity: 0.25, child: IgnorePointer(child: widget.child)),
      child: MouseRegion(
        cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.grab,
        child: IgnorePointer(child: widget.child),
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DragTarget<LayoutWidgetDragPayload>(
        onWillAcceptWithDetails: (details) => details.data.sourceItemId != widget.item.id,
        onMove: (details) => _updateSide(details.offset),
        onLeave: (_) {
          if (_insertBefore != null) setState(() => _insertBefore = null);
        },
        onAcceptWithDetails: (details) {
          final targetIdx = (_insertBefore ?? true) ? widget.index : widget.index + 1;
          setState(() => _insertBefore = null);
          editController.placeWidget(
            payload: details.data,
            targetGroupId: widget.groupId,
            targetIndex: targetIdx,
          );
        },
        builder: (context, candidateData, _) {
          final showInsert = candidateData.isNotEmpty && _insertBefore != null;
          final showWidgetHover =
              _hovered && !widget.suppressHover && scope.activeCursorOverride == null;
          final before = _insertBefore ?? true;

          return Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              draggable,

              // Inset widget hover outline + corner remove button
              if (showWidgetHover) ...[
                Positioned.fill(
                  child: IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colorScheme.tertiary.withValues(alpha: 0.07),
                          border: Border.all(
                            color: colorScheme.tertiary.withValues(alpha: 0.85),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: _WidgetRemoveButton(
                    onPressed: () => editController.removeWidget(widget.item.id),
                  ),
                ),
              ],

              // Inset drop insertion bar
              if (showInsert)
                Positioned(
                  left: _isHorizontal ? (before ? 4.0 : null) : 6.0,
                  right: _isHorizontal ? (before ? null : 4.0) : 6.0,
                  top: _isHorizontal ? 6.0 : (before ? 4.0 : null),
                  bottom: _isHorizontal ? 6.0 : (before ? null : 4.0),
                  child: IgnorePointer(
                    child: Container(
                      width: _isHorizontal ? 3.0 : null,
                      height: _isHorizontal ? null : 3.0,
                      decoration: BoxDecoration(
                        color: colorScheme.tertiary,
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.tertiary.withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class const _WidgetRemoveButton({required final VoidCallback onPressed}) extends StatefulWidget {
  @override
  State<_WidgetRemoveButton> createState() => _WidgetRemoveButtonState();
}

class _WidgetRemoveButtonState extends State<_WidgetRemoveButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: 'Remove widget',
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: _hovered ? colorScheme.error : colorScheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(4)),
              border: Border(
                left: BorderSide(
                  color: _hovered
                      ? colorScheme.error
                      : colorScheme.tertiary.withValues(alpha: 0.85),
                  width: 1.5,
                ),
                bottom: BorderSide(
                  color: _hovered
                      ? colorScheme.error
                      : colorScheme.tertiary.withValues(alpha: 0.85),
                  width: 1.5,
                ),
              ),
            ),
            child: Icon(
              LucideIcons.x,
              size: 11,
              color: _hovered ? colorScheme.onError : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
