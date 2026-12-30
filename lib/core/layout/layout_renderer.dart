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

// ====== Public API & Tree Scope =================================================================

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

enum _DragKind({
  required final bool isRemovable,
  final bool isContainer = false,
  final bool isWidget = false,
}) {
  container(isRemovable: true, isContainer: true),
  lockedContainer(isRemovable: false, isContainer: true),
  widget(isRemovable: true, isWidget: true),
  lockedWidget(isRemovable: false, isWidget: true),
}

sealed class const _CanvasContainerDrop() {
  void apply(LayoutEditController edit, String sourceId);
}

final class const _SeamContainerDrop({
  final String? splitId,
  final int index = 0,
  final LayoutDropZone? rootEdgeZone,
  required final Rect seamRect,
  required final LayoutAxis axis,
  required final String label,
}) extends _CanvasContainerDrop {
  @override
  void apply(LayoutEditController edit, String sourceId) {
    if (rootEdgeZone case final zone?) {
      edit.moveNode(sourceId: sourceId, zone: zone);
    } else if (splitId case final id?) {
      edit.moveNodeToSplit(sourceId: sourceId, targetSplitId: id, targetIndex: index);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _SeamContainerDrop &&
      other.splitId == splitId &&
      other.index == index &&
      other.rootEdgeZone == rootEdgeZone &&
      other.seamRect == seamRect &&
      other.axis == axis &&
      other.label == label;

  @override
  int get hashCode => Object.hash('seam', splitId, index, rootEdgeZone, seamRect, axis, label);
}

final class const _BoxContainerDrop({
  required final String targetId,
  required final LayoutDropZone zone,
  required final Rect targetRect,
  required final String label,
}) extends _CanvasContainerDrop {
  @override
  void apply(LayoutEditController edit, String sourceId) =>
      edit.moveNode(sourceId: sourceId, targetId: targetId, zone: zone);

  @override
  bool operator ==(Object other) =>
      other is _BoxContainerDrop &&
      other.targetId == targetId &&
      other.zone == zone &&
      other.targetRect == targetRect &&
      other.label == label;

  @override
  int get hashCode => Object.hash('box', targetId, zone, targetRect, label);
}

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
///
/// - When [editController] is `null`, renders in stateless runtime mode with no editor overlays
///   or hit interceptors.
/// - When [editController] is provided, overlays zero-shift resize handles, Figma-style top-down
///   selection outlines, selected-container dragging, geometry-aware container drop previews, and
///   1D widget insertion carets.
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

  void _deferClearParentDragState({required bool clearCursor, required bool clearRemovable}) {
    if (!clearCursor && !clearRemovable) return;
    final onCursor = clearCursor ? widget.onCursorOverrideChanged : null;
    final onRemovable = clearRemovable ? widget.onRemovableDragChanged : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      onCursor?.call(null);
      onRemovable?.call(false);
    });
  }

  LayoutNode? _computePrunedRoot() {
    if (widget.editController != null || widget.hiddenWidgetTypes.isEmpty) {
      return widget.root;
    }
    return LayoutOps.pruneWidgetTypes(widget.root, widget.hiddenWidgetTypes);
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

  void _handleCanvasTap({required String hitNodeId, String? hitWidgetId}) {
    final edit = widget.editController;
    if (edit == null) return;

    final keyboard = HardwareKeyboard.instance;
    final directSelect = keyboard.isControlPressed || keyboard.isMetaPressed;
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

    final keyboard = HardwareKeyboard.instance;
    final directSelect = keyboard.isControlPressed || keyboard.isMetaPressed;
    final next = LayoutOps.resolveCanvasSelection(
      root: edit.draft,
      selectedNodeId: edit.selectedNode.id,
      selectedWidgetId: edit.value.selectedWidgetId,
      hitNodeId: hitNodeId,
      hitWidgetId: hitWidgetId,
      directSelect: directSelect,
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

  _CanvasContainerDrop? _resolveContainerDrop(
    LayoutEditController edit,
    String sourceId,
    Offset globalOffset,
  ) {
    final rootBox = _rootStackKey.currentContext?.findRenderObject();
    if (rootBox is! RenderBox || !rootBox.hasSize) return null;

    final root = edit.draft;
    final sourceNode = LayoutOps.findNode(root, sourceId);
    if (sourceNode == null) return null;

    final local = rootBox.globalToLocal(globalOffset);
    final rootRect = Offset.zero & rootBox.size;
    if (!rootRect.contains(local)) return null;

    Rect seamRectFor(Rect rect, LayoutDropZone zone, {required bool inset}) {
      const thickness = 8.0;
      final offset = inset ? 0.0 : -thickness / 2;
      return switch (zone) {
        .left => Rect.fromLTWH(rect.left + offset, rect.top, thickness, rect.height),
        .right => Rect.fromLTWH(rect.right - thickness - offset, rect.top, thickness, rect.height),
        .top => Rect.fromLTWH(rect.left, rect.top + offset, rect.width, thickness),
        .bottom => Rect.fromLTWH(
          rect.left,
          rect.bottom - thickness - offset,
          rect.width,
          thickness,
        ),
        .swap => rect,
      };
    }

    // 1. Outer root edge strips (12px) dock along the entire canvas perimeter.
    const rootEdgeStrip = 12.0;
    final rootEdges = <(double distance, LayoutDropZone zone)>[
      (local.dx - rootRect.left, .left),
      (rootRect.right - local.dx, .right),
      (local.dy - rootRect.top, .top),
      (rootRect.bottom - local.dy, .bottom),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final (nearestRootDistance, nearestRootZone) = rootEdges.first;
    if (nearestRootDistance <= rootEdgeStrip &&
        edit.canMoveNode(sourceId: sourceId, zone: nearestRootZone)) {
      final LayoutAxis axis = (nearestRootZone == .left || nearestRootZone == .right)
          ? .horizontal
          : .vertical;
      return _SeamContainerDrop(
        rootEdgeZone: nearestRootZone,
        seamRect: seamRectFor(rootRect, nearestRootZone, inset: true),
        axis: axis,
        label: 'DOCK ${nearestRootZone.name.toUpperCase()}',
      );
    }

    // 2. Find the deepest valid container (excluding sourceId and its subtree) under local.
    LayoutNode? deepestHit;
    void findDeepest(LayoutNode node) {
      if (node.id == sourceId) return;
      final rect = _rectOfNode(node.id, rootBox);
      if (rect == null || !rect.contains(local)) return;
      deepestHit = node;
      if (node is SplitContainer) {
        for (final child in node.children) {
          findDeepest(child);
        }
      }
    }

    findDeepest(root);
    if (deepestHit == null || deepestHit!.id == root.id) return null;

    // 3. Apply Figma LCA scoping by default so dragging a top-level section over a deeply nested
    //    split targets its peer container instead of jamming into a deep leaf. Hold Ctrl to target
    //    the deepest leaf directly.
    final deepTarget =
        HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final target = deepTarget
        ? deepestHit!
        : (LayoutOps.peerUnderLca(root, anchorId: sourceId, targetId: deepestHit!.id) ??
              deepestHit!);

    if (target.id == sourceId || target.id == root.id) return null;
    final targetRect = _rectOfNode(target.id, rootBox);
    if (targetRect == null || targetRect.isEmpty) return null;

    final targetParent = LayoutOps.parentOf(root, target.id);
    final leftEdge = local.dx - targetRect.left;
    final rightEdge = targetRect.right - local.dx;
    final topEdge = local.dy - targetRect.top;
    final bottomEdge = targetRect.bottom - local.dy;

    // 4. Rank candidate edges using proportional bands (~28% per side, with a small floor for
    //    narrow/short panes) so large panes stay easy to dock, corners pick the closest edge
    //    naturally, and the center ~44% remains a clean swap zone.
    final horizontalBand = math.max(
      targetRect.width * 0.28,
      math.min(16.0, targetRect.width * 0.35),
    );
    final verticalBand = math.max(
      targetRect.height * 0.28,
      math.min(16.0, targetRect.height * 0.35),
    );
    final edgeCandidates = <(double score, LayoutDropZone zone)>[
      if (leftEdge <= horizontalBand) (leftEdge / horizontalBand, .left),
      if (rightEdge <= horizontalBand) (rightEdge / horizontalBand, .right),
      if (topEdge <= verticalBand) (topEdge / verticalBand, .top),
      if (bottomEdge <= verticalBand) (bottomEdge / verticalBand, .bottom),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    for (final (_, zone) in edgeCandidates) {
      final isHorizontalEdge = zone == .left || zone == .right;
      final matchesParentAxis =
          targetParent != null && (targetParent.axis == .horizontal) == isHorizontalEdge;

      if (matchesParentAxis) {
        final targetIndex = targetParent.children.indexWhere((c) => c.id == target.id);
        final insertIndex = (zone == .left || zone == .top) ? targetIndex : targetIndex + 1;
        if (edit.canMoveNodeToSplit(
          sourceId: sourceId,
          targetSplitId: targetParent.id,
          targetIndex: insertIndex,
        )) {
          return _SeamContainerDrop(
            splitId: targetParent.id,
            index: insertIndex,
            seamRect: seamRectFor(targetRect, zone, inset: false),
            axis: targetParent.axis,
            label: 'INSERT IN ${targetParent.displayName.toUpperCase()}',
          );
        }
      } else if (edit.canMoveNode(sourceId: sourceId, targetId: target.id, zone: zone)) {
        return _BoxContainerDrop(
          targetId: target.id,
          zone: zone,
          targetRect: targetRect,
          label: 'DOCK ${zone.name.toUpperCase()} · ${target.displayName.toUpperCase()}',
        );
      }
    }

    // 5. Center interior -> Swap slots cleanly.
    if (edit.canMoveNode(sourceId: sourceId, targetId: target.id, zone: .swap)) {
      return _BoxContainerDrop(
        targetId: target.id,
        zone: .swap,
        targetRect: targetRect,
        label: 'SWAP WITH ${target.displayName.toUpperCase()}',
      );
    }

    return null;
  }

  Widget _buildRootNodeView() {
    final pruned = _prunedRoot;
    if (pruned == null) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final _AxisSizing widthSizing =
            (constraints.hasBoundedWidth || pruned.bounds.maxWidth != null) ? .fill : .unbounded;
        final _AxisSizing heightSizing =
            (constraints.hasBoundedHeight || pruned.bounds.maxHeight != null) ? .fill : .unbounded;

        // Reuse the identical _LayoutNodeView instance while only pixel constraints change (e.g.
        // live window resizing) so Flutter skips rebuilding the entire widget subtree and only
        // re-runs render-object layout.
        final cached = _cachedRootView;
        final nodeView =
            (cached != null &&
                cached.widthSizing == widthSizing &&
                cached.heightSizing == heightSizing)
            ? cached
            : _cachedRootView = _LayoutNodeView(
                node: pruned,
                isRoot: true,
                widthSizing: widthSizing,
                heightSizing: heightSizing,
              );
        if (!pruned.bounds.isEmpty) {
          return Center(
            child: ConstrainedBox(
              constraints: pruned.bounds.resolveBoxConstraints(constraints),
              child: nodeView,
            ),
          );
        }
        return nodeView;
      },
    );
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
    final rootNodeView = _buildRootNodeView();

    if (controller == null) {
      return _LayoutTreeScope(
        root: _prunedRoot ?? widget.root,
        widgetBuilder: widget.widgetBuilder,
        dragFeedbackBuilder: widget.dragFeedbackBuilder,
        widgetLabelBuilder: widget.widgetLabelBuilder,
        editController: null,
        selectedNodeId: null,
        selectedWidgetId: null,
        hoveredTarget: null,
        draggingNodeId: null,
        activeCursorOverride: null,
        activeDrag: null,
        onCursorOverrideChanged: _setActiveCursor,
        onDragKindChanged: null,
        onCanvasTap: null,
        onCanvasHover: null,
        onRegisterNodeContext: null,
        onUnregisterNodeContext: null,
        splitDividerColor: widget.splitDividerColor,
        child: rootNodeView,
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
            children: [rootNodeView, ?dropPreview],
          ),
        );

        return _LayoutTreeScope(
          root: editState.draft,
          widgetBuilder: widget.widgetBuilder,
          dragFeedbackBuilder: widget.dragFeedbackBuilder,
          widgetLabelBuilder: widget.widgetLabelBuilder,
          editController: controller,
          selectedNodeId: editState.selectedNode.id,
          selectedWidgetId: editState.selectedWidgetId,
          hoveredTarget: _hoveredTarget,
          draggingNodeId: _draggingNodeId,
          activeCursorOverride: _activeCursor,
          activeDrag: _activeDrag,
          onCursorOverrideChanged: _setActiveCursor,
          onDragKindChanged: _setActiveDrag,
          onCanvasTap: _handleCanvasTap,
          onCanvasHover: _handleCanvasHover,
          onRegisterNodeContext: _registerNodeContext,
          onUnregisterNodeContext: _unregisterNodeContext,
          splitDividerColor: widget.splitDividerColor,
          child: MouseRegion(
            cursor: _activeCursor ?? MouseCursor.defer,
            onExit: (_) => _handleCanvasHover(),
            child: content,
          ),
        );
      },
    );
  }
}

class const _LayoutTreeScope({
  required final LayoutNode root,
  required final LayoutItemBuilder widgetBuilder,
  required final LayoutWidgetDragFeedbackBuilder? dragFeedbackBuilder,
  required final LayoutWidgetLabelBuilder? widgetLabelBuilder,
  required final LayoutEditController? editController,
  required final String? selectedNodeId,
  required final String? selectedWidgetId,
  required final LayoutSelectionTarget? hoveredTarget,
  required final String? draggingNodeId,
  required final MouseCursor? activeCursorOverride,
  required final _DragKind? activeDrag,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  required final void Function(_DragKind? kind, {String? containerNodeId})? onDragKindChanged,
  required final void Function({required String hitNodeId, String? hitWidgetId})? onCanvasTap,
  required final void Function({String? hitNodeId, String? hitWidgetId})? onCanvasHover,
  required final void Function(String id, BuildContext ctx)? onRegisterNodeContext,
  required final void Function(String id, BuildContext ctx)? onUnregisterNodeContext,
  required final Color? splitDividerColor,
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
      root != oldWidget.root ||
      widgetBuilder != oldWidget.widgetBuilder ||
      dragFeedbackBuilder != oldWidget.dragFeedbackBuilder ||
      widgetLabelBuilder != oldWidget.widgetLabelBuilder ||
      editController != oldWidget.editController ||
      selectedNodeId != oldWidget.selectedNodeId ||
      selectedWidgetId != oldWidget.selectedWidgetId ||
      hoveredTarget != oldWidget.hoveredTarget ||
      draggingNodeId != oldWidget.draggingNodeId ||
      activeCursorOverride != oldWidget.activeCursorOverride ||
      activeDrag != oldWidget.activeDrag ||
      onCursorOverrideChanged != oldWidget.onCursorOverrideChanged ||
      onDragKindChanged != oldWidget.onDragKindChanged ||
      onCanvasTap != oldWidget.onCanvasTap ||
      onCanvasHover != oldWidget.onCanvasHover ||
      splitDividerColor != oldWidget.splitDividerColor;
}

// Resolves the draggable container owning [hitNodeId] under Figma top-down selection rules,
// or `null` when [hitNodeId] resolves to the immovable root container.
LayoutNode? _resolveCanvasDragNode(_LayoutTreeScope scope, String hitNodeId) {
  final dragNodeId = LayoutOps.resolveCanvasSelection(
    root: scope.root,
    selectedNodeId: scope.selectedNodeId ?? scope.root.id,
    selectedWidgetId: scope.selectedWidgetId,
    hitNodeId: hitNodeId,
    hitWidgetId: null,
  ).nodeId;
  return dragNodeId != scope.root.id ? LayoutOps.findNode(scope.root, dragNodeId) : null;
}

// Wraps [child] in a thresholded container [LayoutDraggable] when [dragNode] is non-null.
Widget _wrapContainerDraggable(_LayoutTreeScope scope, LayoutNode? dragNode, Widget child) {
  if (dragNode == null) return child;
  final edit = scope.editController!;
  final descriptor = '${dragNode.displayName} · ${dragNode.size.shortLabel}';
  return LayoutDraggable<LayoutNodeDragPayload>(
    data: LayoutNodeDragPayload(nodeId: dragNode.id),
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () {
      edit.selectNode(dragNode.id);
      scope.onDragKindChanged?.call(
        edit.canRemoveNode(dragNode.id) ? .container : .lockedContainer,
        containerNodeId: dragNode.id,
      );
    },
    onDragCompleted: () => scope.onDragKindChanged?.call(null),
    onDraggableCanceled: (_, _) => scope.onDragKindChanged?.call(null),
    feedback: ContainerDragFeedback(label: descriptor),
    child: child,
  );
}

// ====== Node Dispatch ===========================================================================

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

// ====== Split Container =========================================================================

class const _SplitContainerView({
  required final SplitContainer split,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatefulWidget {
  @override
  State<_SplitContainerView> createState() => _SplitContainerViewState();
}

class _SplitContainerViewState extends State<_SplitContainerView> {
  final GlobalKey _splitBoxKey = GlobalKey();
  void Function(String id, BuildContext ctx)? _unregister;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _LayoutTreeScope.read(context);
    _unregister = scope?.onUnregisterNodeContext;
    scope?.onRegisterNodeContext?.call(widget.split.id, context);
  }

  @override
  void didUpdateWidget(_SplitContainerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.split.id != widget.split.id) {
      _unregister?.call(oldWidget.split.id, context);
      _LayoutTreeScope.read(context)?.onRegisterNodeContext?.call(widget.split.id, context);
    }
  }

  @override
  void dispose() {
    _unregister?.call(widget.split.id, context);
    super.dispose();
  }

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
    final isSelected =
        isEditing && scope.selectedWidgetId == null && scope.selectedNodeId == split.id;
    final isHovered =
        isEditing &&
        !isSelected &&
        scope.activeCursorOverride == null &&
        !scope.isDraggingWidget &&
        !scope.isDraggingContainer &&
        scope.hoveredTarget?.widgetId == null &&
        scope.hoveredTarget?.nodeId == split.id;
    final isDraggingSelf = isEditing && scope.draggingNodeId == split.id;
    final isHorizontal = split.axis == .horizontal;
    final colorScheme = Theme.of(context).colorScheme;

    final slotChildren = <Widget>[];

    // Pane children (always identical geometry in normal & edit modes).
    final parentMain = isHorizontal ? widget.widthSizing : widget.heightSizing;
    final parentCross = isHorizontal ? widget.heightSizing : widget.widthSizing;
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
            widthSizing: isHorizontal ? childMain : childCross,
            heightSizing: isHorizontal ? childCross : childMain,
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
        children: slotChildren,
      ),
    );

    if (!isEditing) return splitBox;

    final dragNode = widget.isRoot ? null : _resolveCanvasDragNode(scope, split.id);

    // Opaque backdrop behind `body` catches empty gaps (padding, spacing, alignment margins)
    // without ever intercepting overlaid resize handles or child panes painted above it.
    final splitBackdrop = _wrapContainerDraggable(
      scope,
      dragNode,
      MouseRegion(
        cursor: scope.activeCursorOverride != null
            ? MouseCursor.defer
            : (dragNode != null ? SystemMouseCursors.grab : SystemMouseCursors.click),
        onEnter: (_) => scope.onCanvasHover?.call(hitNodeId: split.id),
        onHover: (_) => scope.onCanvasHover?.call(hitNodeId: split.id),
        onExit: (_) => scope.onCanvasHover?.call(),
        child: GestureDetector(
          behavior: .opaque,
          onTap: () => scope.onCanvasTap?.call(hitNodeId: split.id),
        ),
      ),
    );

    final body = isDraggingSelf ? Opacity(opacity: 0.30, child: splitBox) : splitBox;
    final dimSelection = scope.isDraggingWidget || scope.isDraggingContainer;

    return Stack(
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        Positioned.fill(child: splitBackdrop),
        body,
        if (isSelected && !dimSelection)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.06),
                  border: .all(color: colorScheme.primary, width: 2.0),
                ),
              ),
            ),
          )
        else if (isHovered)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: OutlineFramePainter(
                  color: colorScheme.primary.withValues(alpha: 0.80),
                  fillColor: colorScheme.primary.withValues(alpha: 0.04),
                  strokeWidth: 1.5,
                  dashed: true,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ====== Group Container =========================================================================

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
    if (scope.editController == null) {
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
