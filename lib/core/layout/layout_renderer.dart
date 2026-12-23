import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/core/layout/layout_edit_overlays.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';
import 'package:nordplayer/core/layout/layout_split_renderer.dart';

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

/// Builds the live UI widget for a [LayoutWidgetItem] inside a [GroupContainer].
///
/// May return an [Expanded] or [Flexible] wrapper; in edit mode the renderer lifts that
/// [Flexible] outside the edit wrapper so flex parent data stays valid.
typedef LayoutWidgetBuilder = Widget Function(
  BuildContext context,
  LayoutWidgetItem item,
  LayoutWidgetRenderContext renderContext,
);

/// Builds the floating drag feedback pill shown while dragging a widget of [widgetType].
typedef LayoutWidgetDragFeedbackBuilder = Widget Function(BuildContext context, String widgetType);

/// Maps a [LayoutWidgetItem.type] identifier to a human-readable label for editor tooltips.
typedef LayoutWidgetLabelBuilder = String Function(String widgetType);

enum _DragKind {
  container(isRemovable: true, isContainer: true),
  lockedContainer(isRemovable: false, isContainer: true),
  widget(isRemovable: true, isWidget: true),
  lockedWidget(isRemovable: false, isWidget: true);

  const _DragKind({required this.isRemovable, this.isContainer = false, this.isWidget = false});

  final bool isRemovable;
  final bool isContainer;
  final bool isWidget;
}

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
///
/// - When [editController] is `null` (or not editing), renders in stateless runtime mode with
///   no editor overlays or hit interceptors.
/// - When editing, overlays zero-shift resize handles, container hover/selection frames,
///   container docking previews, and 1D widget insertion carets.
/// - [onCursorOverrideChanged] and [onRemovableDragChanged] notify enclosing editor shells about
///   active resize/drag cursors and removable widget or container drags (e.g., to show a
///   "Drop to remove" pill).
/// - [hiddenWidgetTypes] hides matching widget types at runtime (pruning emptied containers via
///   [LayoutOps.pruneWidgetTypes]) while leaving the full tree visible during editing.
class const LayoutTreeView({
  super.key,
  required final LayoutNode root,
  required final LayoutWidgetBuilder widgetBuilder,
  required final LayoutWidgetDragFeedbackBuilder dragFeedbackBuilder,
  final LayoutWidgetLabelBuilder? widgetLabelBuilder,
  final LayoutEditController? editController,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  final ValueChanged<bool>? onRemovableDragChanged,
  final Color? splitDividerColor,
  final double splitDividerThickness = 1.0,
  final Set<String> hiddenWidgetTypes = const {},
}) extends StatefulWidget {
  @override
  State<LayoutTreeView> createState() => _LayoutTreeViewState();
}

class _LayoutTreeViewState extends State<LayoutTreeView> {
  _DragKind? _activeDrag;
  MouseCursor? _activeCursor;

  Widget? _cachedRootView;
  LayoutNode? _cachedPrunedRoot;
  LayoutNode? _cachedRoot;
  Set<String> _cachedHiddenTypes = const {};
  bool? _cachedBoundedWidth;
  bool? _cachedBoundedHeight;

  Widget _buildRootNodeView({required bool isEditing}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boundedW = constraints.hasBoundedWidth;
        final boundedH = constraints.hasBoundedHeight;
        final hiddenTypes = isEditing ? const <String>{} : widget.hiddenWidgetTypes;
        final cacheHit =
            _cachedRootView != null &&
            identical(_cachedRoot, widget.root) &&
            setEquals(_cachedHiddenTypes, hiddenTypes) &&
            _cachedBoundedWidth == boundedW &&
            _cachedBoundedHeight == boundedH;

        if (!cacheHit) {
          _cachedRoot = widget.root;
          _cachedHiddenTypes = hiddenTypes.isEmpty ? const {} : Set.of(hiddenTypes);
          _cachedBoundedWidth = boundedW;
          _cachedBoundedHeight = boundedH;

          final prunedRoot = hiddenTypes.isEmpty
              ? widget.root
              : LayoutOps.pruneWidgetTypes(widget.root, hiddenTypes);
          _cachedPrunedRoot = prunedRoot;
          _cachedRootView = prunedRoot == null
              ? const SizedBox.shrink()
              : _LayoutNodeView(
                  node: prunedRoot,
                  isRoot: true,
                  hasBoundedWidth: boundedW || prunedRoot.bounds.maxWidth != null,
                  hasBoundedHeight: boundedH || prunedRoot.bounds.maxHeight != null,
                );
        }

        final pruned = _cachedPrunedRoot;
        if (pruned != null && !pruned.bounds.isEmpty) {
          return Center(
            child: ConstrainedBox(
              constraints: pruned.bounds.resolveBoxConstraints(constraints),
              child: _cachedRootView!,
            ),
          );
        }
        return _cachedRootView!;
      },
    );
  }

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
      final wasRemovable = _activeDrag?.isRemovable ?? false;
      final isRemovable = kind?.isRemovable ?? false;
      if (mounted) {
        setState(() => _activeDrag = kind);
      } else {
        _activeDrag = kind;
      }
      if (wasRemovable != isRemovable) {
        widget.onRemovableDragChanged?.call(isRemovable);
      }
    }
  }

  @override
  void dispose() {
    if (_activeDrag?.isRemovable ?? false) {
      widget.onRemovableDragChanged?.call(false);
    }
    if (_activeCursor != null) {
      widget.onCursorOverrideChanged?.call(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.editController;

    if (controller == null) {
      return _LayoutTreeScope(
        widgetBuilder: widget.widgetBuilder,
        dragFeedbackBuilder: widget.dragFeedbackBuilder,
        widgetLabelBuilder: widget.widgetLabelBuilder,
        editController: null,
        selectedNodeId: null,
        selectedWidgetId: null,
        activeCursorOverride: null,
        activeDrag: null,
        onCursorOverrideChanged: _setActiveCursor,
        onDragKindChanged: null,
        splitDividerColor: widget.splitDividerColor,
        splitDividerThickness: widget.splitDividerThickness,
        child: _buildRootNodeView(isEditing: false),
      );
    }

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final activeController = editState.isEditing ? controller : null;
        final rootNodeView = _buildRootNodeView(isEditing: editState.isEditing);
        // Always keep Stack mounted while editing so starting a container drag
        // doesn't swap element types and unmount the active Draggable subtree.
        final content = !editState.isEditing
            ? rootNodeView
            : Stack(
                fit: StackFit.passthrough,
                clipBehavior: Clip.none,
                children: [
                  rootNodeView,
                  if (_activeDrag?.isContainer ?? false) ...[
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
          widgetLabelBuilder: widget.widgetLabelBuilder,
          editController: activeController,
          selectedNodeId: editState.isEditing ? editState.selectedNode?.id : null,
          selectedWidgetId: editState.isEditing ? editState.selectedWidgetId : null,
          activeCursorOverride: _activeCursor,
          activeDrag: editState.isEditing ? _activeDrag : null,
          onCursorOverrideChanged: _setActiveCursor,
          onDragKindChanged: editState.isEditing ? _setActiveDrag : null,
          splitDividerColor: widget.splitDividerColor,
          splitDividerThickness: widget.splitDividerThickness,
          child: MouseRegion(cursor: _activeCursor ?? MouseCursor.defer, child: content),
        );
      },
    );
  }
}

class const _LayoutTreeScope({
  required final LayoutWidgetBuilder widgetBuilder,
  required final LayoutWidgetDragFeedbackBuilder dragFeedbackBuilder,
  required final LayoutWidgetLabelBuilder? widgetLabelBuilder,
  required final LayoutEditController? editController,
  required final String? selectedNodeId,
  required final String? selectedWidgetId,
  required final MouseCursor? activeCursorOverride,
  required final _DragKind? activeDrag,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  required final ValueChanged<_DragKind?>? onDragKindChanged,
  required final Color? splitDividerColor,
  required final double splitDividerThickness,
  required super.child,
}) extends InheritedWidget {
  bool get isDraggingWidget => activeDrag?.isWidget ?? false;
  bool get isDraggingContainer => activeDrag?.isContainer ?? false;

  static _LayoutTreeScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LayoutTreeScope>()!;

  static _LayoutTreeScope? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_LayoutTreeScope>();

  @override
  bool updateShouldNotify(_LayoutTreeScope oldWidget) =>
      widgetBuilder != oldWidget.widgetBuilder ||
      dragFeedbackBuilder != oldWidget.dragFeedbackBuilder ||
      widgetLabelBuilder != oldWidget.widgetLabelBuilder ||
      editController != oldWidget.editController ||
      selectedNodeId != oldWidget.selectedNodeId ||
      selectedWidgetId != oldWidget.selectedWidgetId ||
      activeCursorOverride != oldWidget.activeCursorOverride ||
      activeDrag != oldWidget.activeDrag ||
      onCursorOverrideChanged != oldWidget.onCursorOverrideChanged ||
      onDragKindChanged != oldWidget.onDragKindChanged ||
      splitDividerColor != oldWidget.splitDividerColor ||
      splitDividerThickness != oldWidget.splitDividerThickness;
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
    if (renderObj is RenderSplitLayout) {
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
          : (widget.hasBoundedWidth || child.bounds.maxWidth != null);
      final childHasBoundedHeight = isHorizontal
          ? (widget.hasBoundedHeight || child.bounds.maxHeight != null)
          : (!childIsFit && widget.hasBoundedHeight);

      slotChildren.add(
        SplitPaneSlot(
          key: ValueKey('pane_${child.id}'),
          index: i,
          paneSize: child.size,
          paneBounds: child.bounds,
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
          SplitHandleSlot(
            key: ValueKey('handle_${split.id}_$i'),
            dividerIndex: i,
            child: _OverlayResizeHandle(
              splitId: split.id,
              dividerIndex: i,
              axis: split.axis,
              firstSize: first.size,
              secondSize: second.size,
              firstBounds: first.bounds,
              secondBounds: second.bounds,
              readPaneExtent: _extentOfPane,
            ),
          ),
        );
      }
    }

    final splitBox = Padding(
      padding: split.padding,
      child: SplitLayoutBox(
        key: _splitBoxKey,
        axis: split.axis,
        mainAlignment: split.mainAlignment,
        crossAlignment: split.crossAlignment,
        spacing: split.spacing,
        dividerColor: scope.splitDividerColor,
        dividerThickness: scope.splitDividerThickness,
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
  required final double scale,
  required final LayoutSize firstStartSize,
  required final LayoutSize secondStartSize,
  required final LayoutBounds firstBounds,
  required final LayoutBounds secondBounds,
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
  required final LayoutBounds firstBounds,
  required final LayoutBounds secondBounds,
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

    final renderBox = context.findRenderObject() as RenderBox?;
    final rawScale = renderBox?.getTransformTo(null).getMaxScaleOnAxis() ?? 1.0;
    final scale = rawScale > 0 ? rawScale : 1.0;
    final setCursor = scope!.onCursorOverrideChanged;
    _drag = _ActiveResize(
      startPointer: _isHorizontal ? globalPosition.dx : globalPosition.dy,
      scale: scale,
      firstStartSize: widget.firstSize,
      secondStartSize: widget.secondSize,
      firstBounds: widget.firstBounds,
      secondBounds: widget.secondBounds,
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
      axis: widget.axis,
      firstStartSize: drag.firstStartSize,
      secondStartSize: drag.secondStartSize,
      firstBounds: drag.firstBounds,
      secondBounds: drag.secondBounds,
      firstStartExtent: drag.firstStartExtent,
      secondStartExtent: drag.secondStartExtent,
      deltaPixels: (current - drag.startPointer) / drag.scale,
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

// ====== Group Container & Container Drag/Drop ===================================================

typedef _GroupFrameStyle = ({
  Color borderColor,
  Color fillColor,
  double borderWidth,
  bool dashed,
  Color emptyLabelColor,
});

/// Dispatches [GroupContainer] to stateless runtime rendering when not editing,
/// avoiding editor [State] allocation in live playback / shell views.
class const _GroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    if (scope.editController == null) {
      return group.items.isEmpty
          ? const SizedBox.shrink()
          : _GroupFlexContent(
              group: group,
              hasBoundedWidth: hasBoundedWidth,
              hasBoundedHeight: hasBoundedHeight,
              isEditing: false,
            );
    }
    return _EditableGroupContainerView(
      group: group,
      isRoot: isRoot,
      hasBoundedWidth: hasBoundedWidth,
      hasBoundedHeight: hasBoundedHeight,
    );
  }
}

/// Renders a [GroupContainer]'s padded [Flex] of widget items in either runtime or edit mode.
class const _GroupFlexContent({
  required final GroupContainer group,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
  required final bool isEditing,
  final bool suppressWidgetHover = false,
  final bool showEmptySpaceCaret = false,
  final bool emptySpaceInsertBefore = false,
  final void Function(String itemId, bool hovered)? onWidgetHoverChanged,
  final void Function(String itemId, bool active)? onWidgetDropTargetChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final isHorizontal = group.axis == LayoutAxis.horizontal;
    final hasBoundedMain = isHorizontal ? hasBoundedWidth : hasBoundedHeight;
    final hasBoundedCross = isHorizontal ? hasBoundedHeight : hasBoundedWidth;
    final effectiveCrossAlign =
        (group.crossAlignment == LayoutCrossAlign.stretch && !hasBoundedCross)
        ? CrossAxisAlignment.center
        : group.crossAlignment.crossAxis;

    final renderContext = LayoutWidgetRenderContext(
      group: group,
      isEditing: isEditing,
      hasBoundedWidth: hasBoundedWidth,
      hasBoundedHeight: hasBoundedHeight,
    );

    final children = <Widget>[];
    for (var i = 0; i < group.items.length; i++) {
      if (i > 0 && group.spacing > 0 && group.mainAlignment != LayoutAlign.spaceBetween) {
        children.add(
          isHorizontal ? SizedBox(width: group.spacing) : SizedBox(height: group.spacing),
        );
      }

      final item = group.items[i];
      final built = scope.widgetBuilder(context, item, renderContext);
      final itemSize = item.size;
      final unwrappedBuilt = built is Flexible ? built.child : built;
      final sizedBuilt = switch (itemSize) {
        WidgetFixedSize(:final pixels) => SizedBox(
          width: isHorizontal ? pixels : null,
          height: isHorizontal ? null : pixels,
          child: unwrappedBuilt,
        ),
        _ => unwrappedBuilt,
      };
      final ({int flex, FlexFit fit})? flexSpec = switch (itemSize) {
        WidgetFillSize(:final weight) =>
          hasBoundedMain
              ? (flex: (weight * 100).round().clamp(1, 10000), fit: FlexFit.tight)
              : null,
        WidgetFixedSize() => null,
        null => built is Flexible ? (flex: built.flex, fit: built.fit) : null,
      };

      final Widget contentChild;
      if (!isEditing) {
        contentChild = sizedBuilt;
      } else {
        final isFirst = i == 0;
        final isLast = i == group.items.length - 1;
        final bool? externalInsertBefore = !showEmptySpaceCaret
            ? null
            : (emptySpaceInsertBefore && isFirst)
            ? true
            : (!emptySpaceInsertBefore && isLast)
            ? false
            : null;
        contentChild = _EditableGroupWidget(
          item: item,
          index: i,
          isFirst: isFirst,
          isLast: isLast,
          groupId: group.id,
          axis: group.axis,
          suppressHover: suppressWidgetHover,
          externalInsertBefore: externalInsertBefore,
          onHoverChanged: (hovered) => onWidgetHoverChanged?.call(item.id, hovered),
          onDropTargetChanged: (active) => onWidgetDropTargetChanged?.call(item.id, active),
          child: sizedBuilt,
        );
      }

      children.add(
        flexSpec != null
            ? Flexible(flex: flexSpec.flex, fit: flexSpec.fit, child: contentChild)
            : contentChild,
      );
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
}

class const _EditableGroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatefulWidget {
  @override
  State<_EditableGroupContainerView> createState() => _EditableGroupContainerViewState();
}

class _EditableGroupContainerViewState extends State<_EditableGroupContainerView> {
  bool _hovered = false;
  bool _badgeHovered = false;
  String? _hoveredWidgetId;
  String? _dropTargetWidgetId;
  bool _emptySpaceInsertBefore = false;
  LayoutDropZone? _nodeDropZone;

  bool get _isHorizontal => widget.group.axis == LayoutAxis.horizontal;

  @override
  void didUpdateWidget(_EditableGroupContainerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hoveredWidgetId != null && !widget.group.items.any((i) => i.id == _hoveredWidgetId)) {
      _hoveredWidgetId = null;
    }
    if (_dropTargetWidgetId != null &&
        !widget.group.items.any((i) => i.id == _dropTargetWidgetId)) {
      _dropTargetWidgetId = null;
    }
  }

  void _onWidgetHoverChanged(String itemId, bool hovered) {
    if (!mounted) return;
    if (hovered) {
      if (_hoveredWidgetId != itemId) setState(() => _hoveredWidgetId = itemId);
    } else if (_hoveredWidgetId == itemId) {
      setState(() => _hoveredWidgetId = null);
    }
  }

  void _onWidgetDropTargetChanged(String itemId, bool active) {
    if (!mounted) return;
    if (active) {
      if (_dropTargetWidgetId != itemId) setState(() => _dropTargetWidgetId = itemId);
    } else if (_dropTargetWidgetId == itemId) {
      setState(() => _dropTargetWidgetId = null);
    }
  }

  void _updateEmptySpaceInsertSide(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalOffset);
    final before = _isHorizontal ? local.dx < box.size.width / 2 : local.dy < box.size.height / 2;
    if (_emptySpaceInsertBefore != before) {
      setState(() => _emptySpaceInsertBefore = before);
    }
  }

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

  _GroupFrameStyle _resolveFrameStyle(
    ColorScheme colorScheme, {
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isWidgetDropHover,
    required bool isContainerHovered,
    required bool dimSelection,
    required bool hasActiveCursorOverride,
  }) {
    final defaultLabelColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.7);
    if (isWidgetDropHover) {
      if (widget.group.items.isEmpty) {
        return (
          borderColor: colorScheme.tertiary.withValues(alpha: 0.90),
          fillColor: colorScheme.tertiary.withValues(alpha: 0.10),
          borderWidth: 2.0,
          dashed: false,
          emptyLabelColor: colorScheme.tertiary,
        );
      }
      return (
        borderColor: colorScheme.tertiary.withValues(alpha: 0.45),
        fillColor: colorScheme.tertiary.withValues(alpha: 0.04),
        borderWidth: 1.0,
        dashed: false,
        emptyLabelColor: colorScheme.tertiary,
      );
    }

    if (isSelected) {
      return (
        borderColor: dimSelection
            ? colorScheme.primary.withValues(alpha: 0.30)
            : colorScheme.primary,
        fillColor: dimSelection ? Colors.transparent : colorScheme.primary.withValues(alpha: 0.06),
        borderWidth: dimSelection ? 1.0 : 2.0,
        dashed: false,
        emptyLabelColor: dimSelection ? defaultLabelColor : colorScheme.primary,
      );
    }

    if (!dimSelection && !hasActiveCursorOverride && (isContainerHovered || _badgeHovered)) {
      return (
        borderColor: colorScheme.primary.withValues(alpha: _badgeHovered ? 0.90 : 0.80),
        fillColor: colorScheme.primary.withValues(alpha: _badgeHovered ? 0.06 : 0.04),
        borderWidth: 1.5,
        dashed: true,
        emptyLabelColor: colorScheme.primary,
      );
    }

    return (
      borderColor: (hasSelectedWidget && !dimSelection)
          ? colorScheme.primary.withValues(alpha: 0.35)
          : colorScheme.outlineVariant.withValues(alpha: 0.30),
      fillColor: Colors.transparent,
      borderWidth: 1.0,
      dashed: false,
      emptyLabelColor: defaultLabelColor,
    );
  }

  Widget _buildGroupBody(
    BuildContext context,
    _LayoutTreeScope scope, {
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isWidgetDropHover,
    required bool showEmptySpaceCaret,
    required LayoutDropZone? nodeZone,
  }) {
    final group = widget.group;
    final colorScheme = Theme.of(context).colorScheme;
    final canDragContainer = !widget.isRoot;
    final dimSelection = scope.isDraggingWidget;
    final isContainerHovered = _hovered && _hoveredWidgetId == null;
    final frame = _resolveFrameStyle(
      colorScheme,
      isSelected: isSelected,
      hasSelectedWidget: hasSelectedWidget,
      isWidgetDropHover: isWidgetDropHover,
      isContainerHovered: isContainerHovered,
      dimSelection: dimSelection,
      hasActiveCursorOverride: scope.activeCursorOverride != null,
    );

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (group.items.isEmpty)
          Center(
            widthFactor: widget.hasBoundedWidth ? null : 1.0,
            heightFactor: widget.hasBoundedHeight ? null : 1.0,
            child: Padding(
              padding: const .symmetric(horizontal: 6, vertical: 4),
              child: Text(
                isWidgetDropHover
                    ? (widget.hasBoundedWidth ? 'Drop widget here' : 'Drop here')
                    : 'Empty ${_isHorizontal ? 'Row' : 'Col'}',
                maxLines: 1,
                softWrap: false,
                overflow: .ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(fontSize: 10, color: frame.emptyLabelColor),
              ),
            ),
          )
        else
          _GroupFlexContent(
            group: group,
            hasBoundedWidth: widget.hasBoundedWidth,
            hasBoundedHeight: widget.hasBoundedHeight,
            isEditing: true,
            suppressWidgetHover: _badgeHovered,
            showEmptySpaceCaret: showEmptySpaceCaret,
            emptySpaceInsertBefore: _emptySpaceInsertBefore,
            onWidgetHoverChanged: _onWidgetHoverChanged,
            onWidgetDropTargetChanged: _onWidgetDropTargetChanged,
          ),

        // Overlaid outer container frame — dashed primary on hover, solid primary when selected.
        Positioned.fill(
          child: IgnorePointer(
            child: frame.dashed
                ? CustomPaint(
                    painter: OutlineFramePainter(
                      color: frame.borderColor,
                      fillColor: frame.fillColor,
                      strokeWidth: frame.borderWidth,
                      dashed: true,
                    ),
                  )
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    decoration: BoxDecoration(
                      color: frame.fillColor,
                      border: Border.all(color: frame.borderColor, width: frame.borderWidth),
                    ),
                  ),
          ),
        ),

        if (nodeZone != null) ContainerDropPreview(zone: nodeZone),

        if (isSelected ||
            hasSelectedWidget ||
            isContainerHovered ||
            _badgeHovered ||
            canDragContainer)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 14) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.topLeft,
                  child: AnimatedOpacity(
                    opacity: dimSelection
                        ? 0.25
                        : (isSelected || _badgeHovered || isContainerHovered)
                        ? 1.0
                        : hasSelectedWidget
                        ? 0.80
                        : 0.50,
                    duration: const Duration(milliseconds: 110),
                    child: ContainerTagBadge(
                      group: group,
                      isSelected: isSelected,
                      isHovered: _badgeHovered,
                      canDrag: canDragContainer,
                      availableWidth: constraints.maxWidth,
                      hasCursorOverride: scope.activeCursorOverride != null,
                      onSelect: () => scope.editController?.selectNode(group.id),
                      onHoverChanged: (hovered) => setState(() => _badgeHovered = hovered),
                      onDragStarted: () {
                        if (_badgeHovered) setState(() => _badgeHovered = false);
                        scope.onDragKindChanged?.call(
                          (scope.editController?.canRemoveNode(group.id) ?? false)
                              ? _DragKind.container
                              : _DragKind.lockedContainer,
                        );
                      },
                      onDragEnded: () => scope.onDragKindChanged?.call(null),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final group = widget.group;
    final edit = scope.editController!;
    final isSelected = scope.selectedWidgetId == null && scope.selectedNodeId == group.id;
    final hasSelectedWidget =
        scope.selectedWidgetId != null && group.items.any((i) => i.id == scope.selectedWidgetId);

    return MouseRegion(
      cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _hoveredWidgetId = null;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          edit.selectNode(group.id);
        },
        child: DragTarget<LayoutWidgetDragPayload>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) => _updateEmptySpaceInsertSide(details.offset),
          onLeave: (_) {
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
          },
          onAcceptWithDetails: (details) {
            final insertAtStart = _emptySpaceInsertBefore && group.items.isNotEmpty;
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
            edit.placeWidget(
              payload: details.data,
              targetGroupId: group.id,
              targetIndex: insertAtStart ? 0 : group.items.length,
            );
          },
          builder: (context, widgetCandidates, _) {
            final isWidgetDropHover = widgetCandidates.isNotEmpty;
            final draggedItemId = widgetCandidates.firstOrNull?.sourceWidgetId;
            final isDraggingSoleItem =
                group.items.length == 1 && group.items.first.id == draggedItemId;
            final showEmptySpaceCaret =
                isWidgetDropHover &&
                group.items.isNotEmpty &&
                _dropTargetWidgetId == null &&
                !isDraggingSoleItem;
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
                hasSelectedWidget: hasSelectedWidget,
                isWidgetDropHover: isWidgetDropHover,
                showEmptySpaceCaret: showEmptySpaceCaret,
                nodeZone: nodeCandidates.isNotEmpty ? _nodeDropZone : null,
              ),
            );
          },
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
/// - Wraps the real widget in [IgnorePointer] so single-clicks select it, zero-lag double-clicks
///   select its parent [GroupContainer], and drags move it.
/// - Paints an inset rounded dashed (hover) or solid (selected) outline inside the outer
///   container frame so container and widget chrome never collide.
/// - Detects leading-half vs trailing-half pointer hover during widget drags (or receives an
///   empty-space fallback from its parent group) and paints a 1D barbell insertion caret.
class const _EditableGroupWidget({
  required final LayoutWidgetItem item,
  required final int index,
  required final bool isFirst,
  required final bool isLast,
  required final String groupId,
  required final LayoutAxis axis,
  final bool suppressHover = false,
  final bool? externalInsertBefore,
  final ValueChanged<bool>? onHoverChanged,
  final ValueChanged<bool>? onDropTargetChanged,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_EditableGroupWidget> createState() => _EditableGroupWidgetState();
}

class _EditableGroupWidgetState extends State<_EditableGroupWidget> {
  bool _hovered = false;
  bool? _insertBefore; // null = no drag over; true = leading edge; false = trailing edge
  DateTime? _lastTapTime;

  bool get _isHorizontal => widget.axis == LayoutAxis.horizontal;

  @override
  void didUpdateWidget(_EditableGroupWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _lastTapTime = null;
    }
  }

  void _handleTap(LayoutEditController editController, {required bool isSelected}) {
    final now = DateTime.now();
    final isDoubleTap =
        isSelected && _lastTapTime != null && now.difference(_lastTapTime!) <= kDoubleTapTimeout;

    if (isDoubleTap) {
      _lastTapTime = null;
      editController.selectNode(widget.groupId);
      return;
    }

    _lastTapTime = now;
    editController.selectWidget(widget.item.id);
  }

  void _updateInsertSide(Offset globalOffset) {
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
    final isSelected = scope.selectedWidgetId == widget.item.id;
    final widgetLabel = scope.widgetLabelBuilder?.call(widget.item.type) ?? widget.item.type;

    final interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _handleTap(editController, isSelected: isSelected),
      child: MouseRegion(
        cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.grab,
        child: IgnorePointer(child: widget.child),
      ),
    );

    final draggable = Tooltip(
      message: '$widgetLabel — Drag to move · Double-click for container',
      waitDuration: const Duration(milliseconds: 500),
      child: Draggable<LayoutWidgetDragPayload>(
        data: LayoutWidgetDragPayload(widgetType: widget.item.type, sourceWidgetId: widget.item.id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () {
          _lastTapTime = null;
          onDragKindChanged?.call(
            editController.canRemoveWidget(widget.item.id)
                ? _DragKind.widget
                : _DragKind.lockedWidget,
          );
        },
        // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
        onDragCompleted: () => onDragKindChanged?.call(null),
        onDraggableCanceled: (_, _) => onDragKindChanged?.call(null),
        feedback: scope.dragFeedbackBuilder(context, widget.item.type),
        childWhenDragging: Opacity(opacity: 0.25, child: IgnorePointer(child: widget.child)),
        child: interactiveChild,
      ),
    );

    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHoverChanged?.call(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onHoverChanged?.call(false);
      },
      child: DragTarget<LayoutWidgetDragPayload>(
        onWillAcceptWithDetails: (details) => details.data.sourceWidgetId != widget.item.id,
        onMove: (details) {
          final wasNull = _insertBefore == null;
          _updateInsertSide(details.offset);
          if (wasNull) widget.onDropTargetChanged?.call(true);
        },
        onLeave: (_) {
          if (_insertBefore != null) setState(() => _insertBefore = null);
          widget.onDropTargetChanged?.call(false);
        },
        onAcceptWithDetails: (details) {
          final targetIdx = (_insertBefore ?? true) ? widget.index : widget.index + 1;
          setState(() => _insertBefore = null);
          widget.onDropTargetChanged?.call(false);
          editController.placeWidget(
            payload: details.data,
            targetGroupId: widget.groupId,
            targetIndex: targetIdx,
          );
        },
        builder: (context, candidateData, _) {
          final directInsert = candidateData.isNotEmpty ? _insertBefore : null;
          final effectiveInsertBefore = directInsert ?? widget.externalInsertBefore;
          final showInsert = effectiveInsertBefore != null;
          final showWidgetHover =
              _hovered && !widget.suppressHover && scope.activeCursorOverride == null;
          final showSelected = isSelected && !scope.isDraggingContainer && !showInsert;

          return Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              draggable,

              // Inset widget outline: solid tertiary when selected, dashed tertiary when hovered.
              if (showSelected || showWidgetHover)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: OutlineFramePainter(
                        color: showSelected
                            ? colorScheme.tertiary
                            : colorScheme.tertiary.withValues(alpha: 0.90),
                        fillColor: showSelected
                            ? colorScheme.tertiary.withValues(alpha: 0.12)
                            : colorScheme.tertiary.withValues(alpha: 0.08),
                        inset: 2.5,
                        radius: 3.0,
                        dashed: !showSelected,
                      ),
                    ),
                  ),
                ),

              // 1D barbell insertion caret + directional glow
              if (showInsert)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: WidgetInsertionCaretPainter(
                        axis: widget.axis,
                        before: effectiveInsertBefore,
                        isOuterEdge:
                            (effectiveInsertBefore && widget.isFirst) ||
                            (!effectiveInsertBefore && widget.isLast),
                        color: colorScheme.tertiary,
                        haloColor: colorScheme.surface.withValues(alpha: 0.88),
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
