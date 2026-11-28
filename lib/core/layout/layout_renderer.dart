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

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
class const LayoutTreeView({
  super.key,
  required final LayoutNode root,
  required final LayoutWidgetBuilder widgetBuilder,
  required final LayoutDragFeedbackBuilder dragFeedbackBuilder,
  final LayoutEditController? editController,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
}) extends StatefulWidget {
  @override
  State<LayoutTreeView> createState() => _LayoutTreeViewState();
}

class _LayoutTreeViewState extends State<LayoutTreeView> {
  bool _isDraggingContainer = false;
  MouseCursor? _activeCursor;

  void _setActiveCursor(MouseCursor? cursor) {
    if (_activeCursor == cursor) return;
    widget.onCursorOverrideChanged?.call(cursor);
    if (mounted) {
      setState(() => _activeCursor = cursor);
    } else {
      _activeCursor = cursor;
    }
  }

  void _setDraggingContainer(bool dragging) {
    _setActiveCursor(dragging ? SystemMouseCursors.grabbing : null);
    if (_isDraggingContainer != dragging && mounted) {
      setState(() => _isDraggingContainer = dragging);
    }
  }

  @override
  void dispose() {
    if (_activeCursor != null) {
      widget.onCursorOverrideChanged?.call(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.editController;
    final rootNodeView = LayoutBuilder(
      builder: (context, constraints) => _LayoutNodeView(
        node: widget.root,
        isRoot: true,
        hasBoundedWidth: constraints.hasBoundedWidth,
        hasBoundedHeight: constraints.hasBoundedHeight,
      ),
    );

    if (controller == null) {
      return _LayoutTreeScope(
        widgetBuilder: widget.widgetBuilder,
        dragFeedbackBuilder: widget.dragFeedbackBuilder,
        editController: null,
        selectedNodeId: null,
        activeCursorOverride: null,
        onCursorOverrideChanged: _setActiveCursor,
        onContainerDragStateChanged: null,
        child: rootNodeView,
      );
    }

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final activeController = editState.isEditing ? controller : null;
        final content = (!editState.isEditing || !_isDraggingContainer)
            ? rootNodeView
            : Stack(
                fit: StackFit.passthrough,
                clipBehavior: Clip.none,
                children: [
                  rootNodeView,
                  _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.top),
                  _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.bottom),
                  _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.left),
                  _RootEdgeDropStrip(rootId: widget.root.id, zone: LayoutDropZone.right),
                ],
              );

        return _LayoutTreeScope(
          widgetBuilder: widget.widgetBuilder,
          dragFeedbackBuilder: widget.dragFeedbackBuilder,
          editController: activeController,
          selectedNodeId: editState.isEditing ? editState.selectedNode?.id : null,
          activeCursorOverride: _activeCursor,
          onCursorOverrideChanged: _setActiveCursor,
          onContainerDragStateChanged: editState.isEditing ? _setDraggingContainer : null,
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
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  required final ValueChanged<bool>? onContainerDragStateChanged,
  required super.child,
}) extends InheritedWidget {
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
      onCursorOverrideChanged != oldWidget.onCursorOverrideChanged ||
      onContainerDragStateChanged != oldWidget.onContainerDragStateChanged;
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
      SplitContainer() => _SplitContainerView(
        split: node as SplitContainer,
        hasBoundedWidth: hasBoundedWidth,
        hasBoundedHeight: hasBoundedHeight,
      ),
      GroupContainer() => _GroupContainerView(
        group: node as GroupContainer,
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
  bool _dragging = false;

  double? _startPointer;
  LayoutSize? _startFirstSize;
  LayoutSize? _startSecondSize;
  double? _startFirstExtent;
  double? _startSecondExtent;
  LayoutEditController? _dragEdit;
  ValueChanged<MouseCursor?>? _dragCursorSetter;

  bool get _isHorizontal => widget.axis == LayoutAxis.horizontal;

  void _onDragStart(Offset globalPosition) {
    final scope = _LayoutTreeScope.read(context);
    final edit = scope?.editController;
    final firstExtent = widget.readPaneExtent(widget.dividerIndex);
    final secondExtent = widget.readPaneExtent(widget.dividerIndex + 1);
    if (edit == null || firstExtent == null || secondExtent == null) return;

    _dragging = true;
    _startPointer = _isHorizontal ? globalPosition.dx : globalPosition.dy;
    _startFirstSize = widget.firstSize;
    _startSecondSize = widget.secondSize;
    _startFirstExtent = firstExtent;
    _startSecondExtent = secondExtent;
    _dragEdit = edit;
    _dragCursorSetter = scope!.onCursorOverrideChanged;

    edit.beginResize();
    _dragCursorSetter!(
      _isHorizontal ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown,
    );
    setState(() {});
  }

  void _onDragUpdate(Offset globalPosition) {
    if (_startPointer == null ||
        _startFirstSize == null ||
        _startSecondSize == null ||
        _startFirstExtent == null ||
        _startSecondExtent == null) {
      return;
    }

    final current = _isHorizontal ? globalPosition.dx : globalPosition.dy;
    _dragEdit?.updateResize(
      splitId: widget.splitId,
      dividerIndex: widget.dividerIndex,
      firstStartSize: _startFirstSize!,
      secondStartSize: _startSecondSize!,
      firstStartExtent: _startFirstExtent!,
      secondStartExtent: _startSecondExtent!,
      deltaPixels: current - _startPointer!,
    );
  }

  void _onDragEnd() {
    _dragging = false;
    _startPointer = null;
    _startFirstSize = null;
    _startSecondSize = null;
    _startFirstExtent = null;
    _startSecondExtent = null;
    _dragEdit?.endResize();
    _dragCursorSetter?.call(null);
    _dragEdit = null;
    _dragCursorSetter = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_dragging) {
      _dragEdit?.endResize();
      _dragCursorSetter?.call(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final active = _hovered || _dragging;
    final cursor = scope.activeCursorOverride != null
        ? MouseCursor.defer
        : (_isHorizontal ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown);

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
              width: _isHorizontal ? (active ? 4 : 2.5) : (active ? 30 : 20),
              height: _isHorizontal ? (active ? 30 : 20) : (active ? 4 : 2.5),
              decoration: BoxDecoration(
                color: active
                    ? colorScheme.primary
                    : colorScheme.outlineVariant.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(2),
                boxShadow: active
                    ? [BoxShadow(color: colorScheme.primary.withValues(alpha: 0.45), blurRadius: 6)]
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
  LayoutDropZone? _nodeDropZone;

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

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final group = widget.group;
    final edit = scope.editController;
    final isEditing = edit != null;
    final isSelected = isEditing && scope.selectedNodeId == group.id;
    final isHorizontal = group.axis == LayoutAxis.horizontal;
    final hasBoundedMain = isHorizontal ? widget.hasBoundedWidth : widget.hasBoundedHeight;
    final hasBoundedCross = isHorizontal ? widget.hasBoundedHeight : widget.hasBoundedWidth;
    final effectiveCrossAlign =
        (group.crossAlignment == LayoutCrossAlign.stretch && !hasBoundedCross)
        ? CrossAxisAlignment.center
        : group.crossAlignment.crossAxis;
    final colorScheme = Theme.of(context).colorScheme;

    final renderContext = LayoutWidgetRenderContext(
      group: group,
      isEditing: isEditing,
      hasBoundedWidth: widget.hasBoundedWidth,
      hasBoundedHeight: widget.hasBoundedHeight,
    );

    Widget buildFlexContent() {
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

    if (!isEditing) {
      return group.items.isEmpty ? const SizedBox.shrink() : buildFlexContent();
    }

    // Edit mode: exact same content geometry + overlaid border/badge + full-group fallback drop target.
    final tag = '${isHorizontal ? 'Row' : 'Col'} · ${group.size.shortLabel}';
    final canDragContainer = !widget.isRoot;

    Widget buildTagBadge() {
      final badge = Container(
        padding: const .symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: isSelected ? colorScheme.primary : colorScheme.surfaceContainerHigh,
          borderRadius: const BorderRadius.only(bottomRight: Radius.circular(4)),
        ),
        child: Row(
          mainAxisSize: .min,
          children: [
            if (canDragContainer) ...[
              Icon(
                LucideIcons.gripVertical,
                size: 9,
                color: isSelected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 2),
            ],
            Text(
              tag,
              style: TextStyle(
                fontFamily: 'jetbrains_mono',
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: isSelected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );

      if (!canDragContainer) {
        return IgnorePointer(child: badge);
      }

      final onDragStateChanged = scope.onContainerDragStateChanged;
      return Draggable<LayoutNodeDragPayload>(
        data: LayoutNodeDragPayload(nodeId: group.id, label: tag),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () => onDragStateChanged?.call(true),
        onDragCompleted: () => onDragStateChanged?.call(false),
        onDragEnd: (_) => onDragStateChanged?.call(false),
        onDraggableCanceled: (_, _) => onDragStateChanged?.call(false),
        feedback: _ContainerDragFeedback(label: '${group.id} · $tag'),
        child: MouseRegion(
          cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.grab,
          child: badge,
        ),
      );
    }

    Widget buildGroupBody({required bool isWidgetDropHover, required LayoutDropZone? nodeZone}) {
      return Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          if (group.items.isEmpty)
            Center(
              child: Text(
                isWidgetDropHover ? 'Drop widget here' : 'Empty ${isHorizontal ? 'Row' : 'Col'}',
                maxLines: 1,
                overflow: .ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  color: isWidgetDropHover || isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            )
          else
            buildFlexContent(),

          // Overlaid selection / hover / drop chrome — zero layout shift!
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                decoration: BoxDecoration(
                  color: isWidgetDropHover
                      ? colorScheme.primary.withValues(alpha: 0.12)
                      : isSelected
                      ? colorScheme.primary.withValues(alpha: 0.06)
                      : Colors.transparent,
                  border: Border.all(
                    color: isWidgetDropHover || isSelected
                        ? colorScheme.primary.withValues(alpha: 0.9)
                        : _hovered
                        ? colorScheme.primary.withValues(alpha: 0.45)
                        : colorScheme.outlineVariant.withValues(alpha: 0.35),
                    width: isWidgetDropHover || isSelected ? 1.5 : 1.0,
                  ),
                ),
              ),
            ),
          ),

          if (nodeZone != null) _ContainerDropPreview(zone: nodeZone),

          if (isSelected || _hovered || canDragContainer)
            Positioned(top: 0, left: 0, child: buildTagBadge()),
        ],
      );
    }

    Widget dropWrapped = DragTarget<LayoutWidgetDragPayload>(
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
          builder: (context, nodeCandidates, _) => buildGroupBody(
            isWidgetDropHover: isWidgetDropHover,
            nodeZone: nodeCandidates.isNotEmpty ? _nodeDropZone : null,
          ),
        );
      },
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => edit.select(group.id),
        child: dropWrapped,
      ),
    );
  }
}

class const _ContainerDragFeedback({required final String label}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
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
    final onCursorOverrideChanged = scope.onCursorOverrideChanged;
    final colorScheme = Theme.of(context).colorScheme;

    final draggable = Draggable<LayoutWidgetDragPayload>(
      data: LayoutWidgetDragPayload(widgetType: widget.item.type, sourceItemId: widget.item.id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => onCursorOverrideChanged(SystemMouseCursors.grabbing),
      onDragCompleted: () => onCursorOverrideChanged(null),
      onDragEnd: (_) => onCursorOverrideChanged(null),
      onDraggableCanceled: (_, _) => onCursorOverrideChanged(null),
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
          final before = _insertBefore ?? true;

          return Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              draggable,

              // Overlaid hover highlight border
              if (_hovered)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.7)),
                      ),
                    ),
                  ),
                ),

              // Overlaid drop insertion bar
              if (showInsert)
                Positioned(
                  left: _isHorizontal ? (before ? -1.5 : null) : 0,
                  right: _isHorizontal ? (before ? null : -1.5) : 0,
                  top: _isHorizontal ? 0 : (before ? -1.5 : null),
                  bottom: _isHorizontal ? 0 : (before ? null : -1.5),
                  child: IgnorePointer(
                    child: Container(
                      width: _isHorizontal ? 3 : null,
                      height: _isHorizontal ? null : 3,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Quick-remove badge on hover
              if (_hovered)
                Positioned(
                  top: -5,
                  right: -5,
                  child: GestureDetector(
                    onTap: () => editController.removeWidget(widget.item.id),
                    child: MouseRegion(
                      cursor: scope.activeCursorOverride != null
                          ? MouseCursor.defer
                          : SystemMouseCursors.click,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: colorScheme.error,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 4),
                          ],
                        ),
                        child: Icon(LucideIcons.x, size: 10, color: colorScheme.onError),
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
