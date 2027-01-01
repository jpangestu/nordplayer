import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/core/layout/layout_edit_overlays.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';
import 'package:nordplayer/core/layout/layout_split_renderer.dart';

part 'layout_edit_renderer.dart';

// ====== Public API ===============================================================================

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
///
/// - When [editController] is `null`, renders in stateless runtime mode with no editor overlays
///   or hit interceptors.
/// - When [editController] is provided, renders [LayoutEditController.draft] with resize handles,
///   Figma-style top-down selection outlines, selected-container dragging, geometry-aware
///   container drop previews, and 1D widget insertion carets.
/// - [onCursorOverrideChanged] and [onRemovableDragChanged] notify enclosing editor shells about
///   active resize/drag cursors and removable widget or container drags (e.g., to show a
///   "Drop to remove" pill).
/// - [hiddenWidgetTypes] hides matching widget types at runtime (pruning emptied containers via
///   [LayoutOps.pruneWidgetTypes]) while leaving the full tree visible during editing.
class const LayoutTreeView({
  super.key,
  required final LayoutNode root,
  required final LayoutItemBuilder widgetBuilder,
  final LayoutWidgetDragFeedbackBuilder? dragFeedbackBuilder,
  final LayoutWidgetLabelBuilder? widgetLabelBuilder,
  final LayoutEditController? editController,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  final ValueChanged<bool>? onRemovableDragChanged,
  final Color? splitDividerColor,
  final Set<String> hiddenWidgetTypes = const {},
}) extends StatefulWidget {
  @override
  State<LayoutTreeView> createState() => _LayoutTreeViewState();
}

/// Context passed to a zone's widget builder when rendering a [LayoutWidgetItem].
///
/// - [hasBoundedMain] reports whether the group's main axis has a finite upper bound (true for
///   both allocated panes and [FitContentSize] panes inside bounded splits), gating loose
///   [Flexible] wrappers.
/// - [fillsWidth] / [fillsHeight] report whether the group expands to fill that axis (`false`
///   when shrink-wrapping a [FitContentSize] pane or under unbounded constraints), gating tight
///   expansion such as [Expanded] or `double.infinity`.
@immutable
class const LayoutWidgetRenderContext({
  required final GroupContainer group,
  required final bool isEditing,
  required final bool hasBoundedMain,
  required final bool fillsWidth,
  required final bool fillsHeight,
}) {
  bool get isHorizontalGroup => group.axis == .horizontal;
  bool get fillsMain => isHorizontalGroup ? fillsWidth : fillsHeight;

  /// Wraps [child] in a loose [Flexible] when the group's main axis has a finite upper bound so
  /// scalable or intrinsic widgets shrink cleanly when compressed instead of overflowing.
  Widget wrapFlexibleMain(Widget child) => hasBoundedMain ? Flexible(child: child) : child;

  /// Wraps [child] in a loose [Flexible] when rendered inside a horizontally bounded row group so
  /// intrinsic-width widgets (such as ellipsized text or sliders) can shrink cleanly.
  Widget wrapFlexibleHorizontal(Widget child) =>
      isHorizontalGroup ? wrapFlexibleMain(child) : child;

  /// Expands [child] to fill the group's main axis when allocated, or sizes it to [fallbackExtent]
  /// inside a loose [Flexible] so [FitContentSize] panes shrink cleanly when compressed.
  Widget expandMain(Widget child, {required double fallbackExtent}) => fillsMain
      ? Expanded(child: child)
      : wrapFlexibleMain(
          SizedBox(
            width: isHorizontalGroup ? fallbackExtent : null,
            height: isHorizontalGroup ? null : fallbackExtent,
            child: child,
          ),
        );
}

/// Builds the live UI widget for a [LayoutWidgetItem] inside a [GroupContainer].
///
/// May return an [Expanded] or [Flexible] wrapper; in edit mode the renderer lifts that
/// [Flexible] outside the edit wrapper so flex parent data stays valid.
typedef LayoutItemBuilder = Widget Function(
  BuildContext context,
  LayoutWidgetItem item,
  LayoutWidgetRenderContext renderContext,
);

/// Builds the floating drag feedback pill shown while dragging a widget of [widgetType].
typedef LayoutWidgetDragFeedbackBuilder = Widget Function(BuildContext context, String widgetType);

/// Maps a [LayoutWidgetItem.type] identifier to a human-readable label for editor tooltips.
typedef LayoutWidgetLabelBuilder = String Function(String widgetType);

// ====== Tree View State & Scope ==================================================================

class _LayoutTreeViewState extends State<LayoutTreeView> {
  final GlobalKey _rootStackKey = GlobalKey();
  final Map<String, BuildContext> _nodeContexts = {};

  _DragKind? _activeDrag;
  String? _draggingNodeId;
  MouseCursor? _activeCursor;
  LayoutSelectionTarget? _hoveredTarget;
  _CanvasContainerDrop? _activeContainerDrop;

  String? _lastTapNodeId;
  String? _lastTapWidgetId;
  DateTime? _lastTapTime;

  LayoutNode? _prunedRoot;
  _LayoutNodeView? _cachedRootView;

  @override
  void initState() {
    super.initState();
    _prunedRoot = _computePrunedRoot();
  }

  @override
  void didUpdateWidget(LayoutTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Invalidate on parent rebuilds so widgetBuilder tear-offs reading parent state (e.g. Shell's
    // active route child) re-run; constraint-only resizes skip didUpdateWidget and reuse the cache.
    _cachedRootView = null;
    final wasEditing = oldWidget.editController != null;
    final isEditing = widget.editController != null;
    if (!identical(oldWidget.root, widget.root) ||
        wasEditing != isEditing ||
        !setEquals(oldWidget.hiddenWidgetTypes, widget.hiddenWidgetTypes)) {
      _prunedRoot = _computePrunedRoot();
    }
    if (!isEditing && wasEditing) {
      final clearCursor = _activeCursor != null;
      final clearRemovable = _activeDrag?.isRemovable ?? false;
      _nodeContexts.clear();
      _activeDrag = null;
      _draggingNodeId = null;
      _activeCursor = null;
      _hoveredTarget = null;
      _activeContainerDrop = null;
      _lastTapTime = null;
      _deferClearParentDragState(clearCursor: clearCursor, clearRemovable: clearRemovable);
    }
  }

  @override
  void dispose() {
    _deferClearParentDragState(
      clearCursor: _activeCursor != null,
      clearRemovable: _activeDrag?.isRemovable ?? false,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.editController;

    if (controller == null) {
      return _LayoutTreeScope(
        root: _prunedRoot ?? widget.root,
        widgetBuilder: widget.widgetBuilder,
        splitDividerColor: widget.splitDividerColor,
        child: _buildRootNodeView(_prunedRoot),
      );
    }

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final dropPreview = switch (_activeContainerDrop) {
          final _SeamContainerDrop seam => Positioned.fill(
            child: ContainerSeamDropPreview(
              seamRect: seam.seamRect,
              axis: seam.axis,
              label: seam.label,
            ),
          ),
          final _BoxContainerDrop box => Positioned.fromRect(
            rect: box.targetRect,
            child: ContainerBoxDropPreview(zone: box.zone, label: box.label),
          ),
          null => null,
        };

        final content = DragTarget<LayoutNodeDragPayload>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) {
            final next = _resolveContainerDrop(controller, details.data.nodeId, details.offset);
            if (_activeContainerDrop != next && mounted) {
              setState(() => _activeContainerDrop = next);
            }
          },
          onLeave: (_) {
            if (_activeContainerDrop != null && mounted) {
              setState(() => _activeContainerDrop = null);
            }
          },
          onAcceptWithDetails: (details) {
            final drop =
                _resolveContainerDrop(controller, details.data.nodeId, details.offset) ??
                _activeContainerDrop;
            if (_activeContainerDrop != null && mounted) {
              setState(() => _activeContainerDrop = null);
            }
            drop?.apply(controller, details.data.nodeId);
          },
          builder: (context, _, _) => Stack(
            key: _rootStackKey,
            fit: .passthrough,
            clipBehavior: .none,
            children: [_buildRootNodeView(editState.draft), ?dropPreview],
          ),
        );

        return _LayoutTreeScope(
          root: editState.draft,
          widgetBuilder: widget.widgetBuilder,
          splitDividerColor: widget.splitDividerColor,
          edit: _LayoutEditBridge(
            controller: controller,
            selectedNodeId: editState.selectedNode.id,
            selectedWidgetId: editState.selectedWidgetId,
            hoveredTarget: _hoveredTarget,
            draggingNodeId: _draggingNodeId,
            activeCursorOverride: _activeCursor,
            activeDrag: _activeDrag,
            dragFeedbackBuilder: widget.dragFeedbackBuilder,
            widgetLabelBuilder: widget.widgetLabelBuilder,
            onCursorOverrideChanged: _setActiveCursor,
            onDragKindChanged: _setActiveDrag,
            onCanvasTap: _handleCanvasTap,
            onCanvasHover: _handleCanvasHover,
            onRegisterNodeContext: _registerNodeContext,
            onUnregisterNodeContext: _unregisterNodeContext,
          ),
          child: MouseRegion(
            cursor: _activeCursor ?? MouseCursor.defer,
            onExit: (_) => _handleCanvasHover(),
            child: content,
          ),
        );
      },
    );
  }

  Widget _buildRootNodeView(LayoutNode? node) {
    if (node == null) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final _AxisSizing widthSizing =
            (constraints.hasBoundedWidth || node.bounds.maxWidth != null) ? .fill : .unbounded;
        final _AxisSizing heightSizing =
            (constraints.hasBoundedHeight || node.bounds.maxHeight != null) ? .fill : .unbounded;

        // Reuse the identical _LayoutNodeView instance while only pixel constraints change (e.g.
        // live window resizing) so Flutter skips rebuilding the entire widget subtree and only
        // re-runs render-object layout.
        final cached = _cachedRootView;
        final nodeView =
            (cached != null &&
                identical(cached.node, node) &&
                cached.widthSizing == widthSizing &&
                cached.heightSizing == heightSizing)
            ? cached
            : _cachedRootView = _LayoutNodeView(
                node: node,
                isRoot: true,
                widthSizing: widthSizing,
                heightSizing: heightSizing,
              );
        if (!node.bounds.isEmpty) {
          return Center(
            child: ConstrainedBox(
              constraints: node.bounds.resolveBoxConstraints(constraints),
              child: nodeView,
            ),
          );
        }
        return nodeView;
      },
    );
  }

  LayoutNode? _computePrunedRoot() {
    if (widget.editController != null || widget.hiddenWidgetTypes.isEmpty) {
      return widget.root;
    }
    return LayoutOps.pruneWidgetTypes(widget.root, widget.hiddenWidgetTypes);
  }

  void _deferClearParentDragState({required bool clearCursor, required bool clearRemovable}) {
    if (!clearCursor && !clearRemovable) return;
    final onCursor = clearCursor ? widget.onCursorOverrideChanged : null;
    final onRemovable = clearRemovable ? widget.onRemovableDragChanged : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      onCursor?.call(null);
      onRemovable?.call(false);
    });
  }

  void _registerNodeContext(String id, BuildContext ctx) {
    _nodeContexts[id] = ctx;
  }

  void _unregisterNodeContext(String id, BuildContext ctx) {
    if (identical(_nodeContexts[id], ctx)) {
      _nodeContexts.remove(id);
    }
  }

  Rect? _rectOfNode(String nodeId, RenderBox rootBox) {
    final ctx = _nodeContexts[nodeId];
    if (ctx == null || !ctx.mounted) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final topLeft = box.localToGlobal(.zero, ancestor: rootBox);
    final bottomRight = box.localToGlobal(box.size.bottomRight(.zero), ancestor: rootBox);
    return Rect.fromPoints(topLeft, bottomRight);
  }

  _CanvasContainerDrop? _resolveContainerDrop(
    LayoutEditController edit,
    String sourceId,
    Offset globalOffset,
  ) {
    final rootBox = _rootStackKey.currentContext?.findRenderObject();
    if (rootBox is! RenderBox || !rootBox.hasSize) return null;
    return _resolveCanvasContainerDrop(
      edit: edit,
      sourceId: sourceId,
      globalOffset: globalOffset,
      rootBox: rootBox,
      rectOfNode: (id) => _rectOfNode(id, rootBox),
    );
  }

  void _handleCanvasTap({required String hitNodeId, String? hitWidgetId}) {
    final edit = widget.editController;
    if (edit == null) return;

    final directSelect = _isPrimaryModifierPressed();
    final now = DateTime.now();
    final isDoubleTap =
        !directSelect &&
        _lastTapNodeId == hitNodeId &&
        _lastTapWidgetId == hitWidgetId &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= kDoubleTapTimeout;

    _lastTapNodeId = hitNodeId;
    _lastTapWidgetId = hitWidgetId;
    _lastTapTime = directSelect ? null : now;

    final target = LayoutOps.resolveCanvasSelection(
      root: edit.draft,
      selectedNodeId: edit.selectedNode.id,
      selectedWidgetId: edit.value.selectedWidgetId,
      hitNodeId: hitNodeId,
      hitWidgetId: hitWidgetId,
      drillDown: isDoubleTap,
      directSelect: directSelect,
    );

    if (target.widgetId case final widgetId?) {
      edit.selectWidget(widgetId);
    } else {
      edit.selectNode(target.nodeId);
    }
  }

  void _handleCanvasHover({String? hitNodeId, String? hitWidgetId}) {
    final edit = widget.editController;
    if (edit == null || hitNodeId == null) {
      if (_hoveredTarget != null && mounted) {
        setState(() => _hoveredTarget = null);
      }
      return;
    }

    final next = LayoutOps.resolveCanvasSelection(
      root: edit.draft,
      selectedNodeId: edit.selectedNode.id,
      selectedWidgetId: edit.value.selectedWidgetId,
      hitNodeId: hitNodeId,
      hitWidgetId: hitWidgetId,
      directSelect: _isPrimaryModifierPressed(),
    );
    if (_hoveredTarget != next && mounted) {
      setState(() => _hoveredTarget = next);
    }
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

  void _setActiveDrag(_DragKind? kind, {String? containerNodeId}) {
    _setActiveCursor(kind != null ? SystemMouseCursors.grabbing : null);
    final nextDraggingNodeId = (kind?.isContainer ?? false) ? containerNodeId : null;
    if (_activeDrag != kind || _draggingNodeId != nextDraggingNodeId) {
      final wasRemovable = _activeDrag?.isRemovable ?? false;
      final isRemovable = kind?.isRemovable ?? false;
      if (mounted) {
        setState(() {
          _activeDrag = kind;
          _draggingNodeId = nextDraggingNodeId;
          if (kind == null) _activeContainerDrop = null;
        });
      } else {
        _activeDrag = kind;
        _draggingNodeId = nextDraggingNodeId;
        if (kind == null) _activeContainerDrop = null;
      }
      if (wasRemovable != isRemovable) {
        widget.onRemovableDragChanged?.call(isRemovable);
      }
    }
  }
}

class const _LayoutTreeScope({
  required final LayoutNode root,
  required final LayoutItemBuilder widgetBuilder,
  required final Color? splitDividerColor,
  final _LayoutEditBridge? edit,
  required super.child,
}) extends InheritedWidget {
  static _LayoutTreeScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LayoutTreeScope>()!;

  static _LayoutTreeScope? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_LayoutTreeScope>();

  @override
  bool updateShouldNotify(_LayoutTreeScope oldWidget) =>
      root != oldWidget.root ||
      widgetBuilder != oldWidget.widgetBuilder ||
      splitDividerColor != oldWidget.splitDividerColor ||
      edit != oldWidget.edit;
}

// ====== Runtime Node Views =======================================================================

// Incoming constraint state for a layout node along a single axis.
enum _AxisSizing {
  // Infinite max extent — cannot expand or wrap children in `Flexible`.
  unbounded,

  // Finite max extent, shrink-wrapping (`FitContentSize`) — uses `MainAxisSize.min` and avoids
  // tight expansion (`Expanded`, `WidgetFillSize`, `double.infinity`), while still allowing loose
  // `Flexible` children to shrink cleanly within the finite upper bound.
  fit,

  // Finite allocated extent — fills space (`MainAxisSize.max`, `Expanded`, `WidgetFillSize`) and
  // allows `Flexible` children.
  fill;

  bool get isBounded => this != .unbounded;
  bool get fillsSpace => this == .fill;
}

class const _LayoutNodeView({
  super.key,
  required final LayoutNode node,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return switch (node) {
      final SplitContainer split => _SplitContainerView(
        split: split,
        isRoot: isRoot,
        widthSizing: widthSizing,
        heightSizing: heightSizing,
      ),
      final GroupContainer group => _GroupContainerView(
        group: group,
        isRoot: isRoot,
        widthSizing: widthSizing,
        heightSizing: heightSizing,
      ),
    };
  }
}

// Dispatches SplitContainer to stateless runtime rendering when not editing, avoiding editor State
// and GlobalKey allocation in live playback and shell views.
class const _SplitContainerView({
  required final SplitContainer split,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final isHorizontal = split.axis == .horizontal;
    final parentMain = isHorizontal ? widthSizing : heightSizing;
    final parentCross = isHorizontal ? heightSizing : widthSizing;

    // Pane children (always identical geometry in normal & edit modes).
    final paneSlots = <Widget>[];
    for (var i = 0; i < split.children.length; i++) {
      final child = split.children[i];
      final childMainMax = child.bounds.maxFor(split.axis);
      final childCrossMax = child.bounds.maxFor(split.axis.opposite);
      final _AxisSizing childMain = switch (child.size) {
        FixedSize() => .fill,
        FitContentSize() => (parentMain.isBounded || childMainMax != null) ? .fit : .unbounded,
        FlexSize() => parentMain.isBounded ? .fill : (childMainMax != null ? .fit : .unbounded),
      };
      final _AxisSizing childCross = switch (parentCross) {
        .fill => .fill,
        .fit => (split.crossAlignment == .stretch || childCrossMax != null) ? .fill : .fit,
        .unbounded => childCrossMax != null ? .fill : .unbounded,
      };

      paneSlots.add(
        SplitPaneSlot(
          key: ValueKey('pane_${child.id}'),
          index: i,
          paneSize: child.size,
          paneBounds: child.bounds,
          child: _LayoutNodeView(
            key: ValueKey(child.id),
            node: child,
            isRoot: false,
            widthSizing: isHorizontal ? childMain : childCross,
            heightSizing: isHorizontal ? childCross : childMain,
          ),
        ),
      );
    }

    if (scope.edit == null) {
      return Padding(
        padding: split.padding,
        child: SplitLayoutBox(
          axis: split.axis,
          mainAlignment: split.mainAlignment,
          crossAlignment: split.crossAlignment,
          spacing: split.spacing,
          dividerColor: scope.splitDividerColor,
          children: paneSlots,
        ),
      );
    }

    return _EditableSplitContainerView(split: split, isRoot: isRoot, paneSlots: paneSlots);
  }
}

// Dispatches GroupContainer to stateless runtime rendering when not editing, avoiding editor State
// allocation in live playback and shell views.
class const _GroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    if (scope.edit == null) {
      return group.items.isEmpty
          ? const SizedBox.shrink()
          : _GroupFlexContent(
              group: group,
              widthSizing: widthSizing,
              heightSizing: heightSizing,
              isEditing: false,
            );
    }
    return _EditableGroupContainerView(
      group: group,
      isRoot: isRoot,
      widthSizing: widthSizing,
      heightSizing: heightSizing,
    );
  }
}

// Renders a GroupContainer's padded Flex of widget items in either runtime or edit mode.
class const _GroupFlexContent({
  required final GroupContainer group,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
  required final bool isEditing,
  final bool enableWidgetDrag = true,
  final bool showEmptySpaceCaret = false,
  final bool emptySpaceInsertBefore = false,
  final void Function(String itemId, bool hovered)? onWidgetHoverChanged,
  final void Function(String itemId, bool active)? onWidgetDropTargetChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final isHorizontal = group.axis == .horizontal;
    final mainSizing = isHorizontal ? widthSizing : heightSizing;
    final crossSizing = isHorizontal ? heightSizing : widthSizing;
    final CrossAxisAlignment effectiveCrossAlign =
        (group.crossAlignment == .stretch && !crossSizing.fillsSpace)
        ? .center
        : group.crossAlignment.crossAxis;

    final renderContext = LayoutWidgetRenderContext(
      group: group,
      isEditing: isEditing,
      hasBoundedMain: mainSizing.isBounded,
      fillsWidth: widthSizing.fillsSpace,
      fillsHeight: heightSizing.fillsSpace,
    );

    final children = <Widget>[];
    for (var i = 0; i < group.items.length; i++) {
      if (i > 0 && group.spacing > 0 && group.mainAlignment != .spaceBetween) {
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
          mainSizing.fillsSpace
              ? (flex: (weight * 100).round().clamp(1, 10000), fit: .tight)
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
          enableDrag: enableWidgetDrag,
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
        direction: isHorizontal ? .horizontal : .vertical,
        mainAxisAlignment: group.mainAlignment.mainAxis,
        mainAxisSize: mainSizing.fillsSpace ? .max : .min,
        crossAxisAlignment: effectiveCrossAlign,
        children: children,
      ),
    );
  }
}
