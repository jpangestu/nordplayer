import 'package:flutter/foundation.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';

// ====== Edit Controller ==========================================================================

/// Reusable [ValueNotifier] controller for editing a [LayoutNode] tree with draft state,
/// undo/redo, live zero-spam divider resizing, and tree invariants.
class LayoutEditController({
  required LayoutNode initialRoot,
  final Set<String> requiredWidgetTypes = const {},
}) extends ValueNotifier<LayoutEditState> {
  this : super(LayoutEditState(draft: initialRoot, selectedNodeId: initialRoot.id)) {
    syncLayoutIdCounter(initialRoot);
  }

  static const Duration _coalesceWindow = Duration(milliseconds: 800);

  LayoutNode? _preResizeSnapshot;
  Object? _lastCoalesceKey;
  DateTime? _lastCoalesceTime;

  LayoutNode get draft => value.draft;
  LayoutNode get selectedNode => value.selectedNode;
  LayoutWidgetLocation? get selectedWidget => value.selectedWidget;
  bool get canUndo => value.canUndo;
  bool get canRedo => value.canRedo;

  /// Whether [widgetType] must remain present at least once in this layout tree.
  bool isWidgetTypeRequired(String widgetType) => requiredWidgetTypes.contains(widgetType);

  /// Whether removing [widgetId] is allowed without violating [requiredWidgetTypes].
  bool canRemoveWidget(String widgetId) {
    final root = value.draft;
    final loc = LayoutOps.findWidget(root, widgetId);
    if (loc == null) return false;
    if (!requiredWidgetTypes.contains(loc.item.type)) return true;
    return LayoutOps.countWidgetType(root, loc.item.type) > 1;
  }

  /// Whether removing container [nodeId] is allowed (not root and preserves all
  /// [requiredWidgetTypes]).
  bool canRemoveNode(String nodeId) {
    final root = value.draft;
    if (root.id == nodeId) return false;
    final node = LayoutOps.findNode(root, nodeId);
    if (node == null) return false;
    for (final requiredType in requiredWidgetTypes) {
      final insideNode = LayoutOps.countWidgetType(node, requiredType);
      if (insideNode == 0) continue;
      if (LayoutOps.countWidgetType(root, requiredType) - insideNode < 1) {
        return false;
      }
    }
    return true;
  }

  /// Selects the container [nodeId] and clears any active widget selection.
  void selectNode(String nodeId) {
    final current = value;
    if (LayoutOps.findNode(current.draft, nodeId) == null) return;
    if (current.selectedNodeId == nodeId && current.selectedWidgetId == null) return;
    value = LayoutEditState(
      draft: current.draft,
      selectedNodeId: nodeId,
      undoStack: current.undoStack,
      redoStack: current.redoStack,
    );
  }

  /// Selects [widgetId] and sets [LayoutEditState.selectedNodeId] to its owning [GroupContainer].
  void selectWidget(String widgetId) {
    final current = value;
    final loc = LayoutOps.findWidget(current.draft, widgetId);
    if (loc == null) return;
    if (current.selectedWidgetId == widgetId && current.selectedNodeId == loc.group.id) return;
    value = LayoutEditState(
      draft: current.draft,
      selectedNodeId: loc.group.id,
      selectedWidgetId: widgetId,
      undoStack: current.undoStack,
      redoStack: current.redoStack,
    );
  }

  /// Records [nextRoot] as the new draft and pushes the prior draft onto the undo stack.
  ///
  /// Passing a non-null [coalesceKey] merges rapid repeated edits (such as typed numbers or
  /// stepped controls) within `800ms` into a single undo entry, popping the entry if the edit
  /// reverts back to the pre-edit snapshot.
  void push(
    LayoutNode nextRoot, {
    String? selectNodeId,
    String? selectWidgetId,
    Object? coalesceKey,
  }) {
    final current = value;
    if (current.draft == nextRoot) return;

    final desiredWidgetId =
        selectWidgetId ?? (selectNodeId != null ? null : current.selectedWidgetId);
    final desiredNodeId = selectNodeId ?? current.selectedNodeId;
    final resolved = _resolveSelection(
      nextRoot,
      desiredNodeId: desiredNodeId,
      desiredWidgetId: desiredWidgetId,
    );

    final now = DateTime.now();
    final shouldCoalesce =
        coalesceKey != null &&
        coalesceKey == _lastCoalesceKey &&
        _lastCoalesceTime != null &&
        now.difference(_lastCoalesceTime!) <= _coalesceWindow &&
        current.undoStack.isNotEmpty;

    final List<LayoutNode> nextUndoStack;
    if (shouldCoalesce && nextRoot == current.undoStack.last) {
      nextUndoStack = current.undoStack.sublist(0, current.undoStack.length - 1);
      _clearCoalesce();
    } else if (shouldCoalesce) {
      nextUndoStack = current.undoStack;
      _lastCoalesceTime = now;
    } else {
      nextUndoStack = [...current.undoStack, current.draft];
      _lastCoalesceKey = coalesceKey;
      _lastCoalesceTime = coalesceKey != null ? now : null;
    }

    value = LayoutEditState(
      draft: nextRoot,
      selectedNodeId: resolved.nodeId,
      selectedWidgetId: resolved.widgetId,
      undoStack: nextUndoStack,
      redoStack: const [],
    );
  }

  /// Reverts to the previous draft on the undo stack, preserving valid selection when possible.
  void undo() {
    final current = value;
    if (!current.canUndo) return;
    _clearCoalesce();
    final prev = current.undoStack.last;
    final resolved = _resolveSelection(
      prev,
      desiredNodeId: current.selectedNodeId,
      desiredWidgetId: current.selectedWidgetId,
    );
    value = LayoutEditState(
      draft: prev,
      selectedNodeId: resolved.nodeId,
      selectedWidgetId: resolved.widgetId,
      undoStack: current.undoStack.sublist(0, current.undoStack.length - 1),
      redoStack: [...current.redoStack, current.draft],
    );
  }

  /// Reapplies the most recently undone draft from the redo stack.
  void redo() {
    final current = value;
    if (!current.canRedo) return;
    _clearCoalesce();
    final next = current.redoStack.last;
    final resolved = _resolveSelection(
      next,
      desiredNodeId: current.selectedNodeId,
      desiredWidgetId: current.selectedWidgetId,
    );
    value = LayoutEditState(
      draft: next,
      selectedNodeId: resolved.nodeId,
      selectedWidgetId: resolved.widgetId,
      undoStack: [...current.undoStack, current.draft],
      redoStack: current.redoStack.sublist(0, current.redoStack.length - 1),
    );
  }

  /// Splits [nodeId] along [axis] and selects the newly created empty [GroupContainer].
  ///
  /// When [nest] is `true`, always wraps [nodeId] in a new [SplitContainer] along [axis].
  void splitNode(String nodeId, {required LayoutAxis axis, bool nest = false}) {
    if (LayoutOps.findNode(value.draft, nodeId) == null) return;

    final result = LayoutOps.splitNode(value.draft, nodeId, axis: axis, nest: nest);
    push(result.root, selectNodeId: result.createdId);
  }

  /// Whether [nodeId] is a nested same-axis [SplitContainer] that can be unwrapped into its parent.
  bool canUnwrapNode(String nodeId) {
    final root = value.draft;
    final target = LayoutOps.findNode(root, nodeId);
    final parent = LayoutOps.parentOf(root, nodeId);
    return target is SplitContainer && parent != null && parent.axis == target.axis;
  }

  /// Moves [nodeId]'s child panes directly into its same-axis parent split and selects the parent.
  void unwrapNode(String nodeId) {
    if (!canUnwrapNode(nodeId)) return;
    final root = value.draft;
    final parent = LayoutOps.parentOf(root, nodeId)!;
    push(LayoutOps.unwrapNode(root, nodeId), selectNodeId: parent.id);
  }

  /// Whether [splitId] is a [SplitContainer] with flex children that can be equalized to `1.0`.
  bool canEqualizeSplit(String splitId) => LayoutOps.canEqualizeSplit(value.draft, splitId);

  /// Resets all [FlexSize] children of [splitId] to equal `1.0` weights.
  void equalizeSplit(String splitId) {
    if (!canEqualizeSplit(splitId)) return;
    push(LayoutOps.equalizeSplit(value.draft, splitId));
  }

  /// Removes [nodeId] (unless it is the root or contains the last instance of a required widget)
  /// and selects its parent container.
  void removeNode(String nodeId) {
    if (!canRemoveNode(nodeId)) return;
    final root = value.draft;
    final parent = LayoutOps.parentOf(root, nodeId);
    final next = LayoutOps.removeNode(root, nodeId);
    push(next, selectNodeId: parent?.id ?? next.id);
  }

  /// Transforms [nodeId] via [transform], normalizes invariants, and pushes an undoable draft.
  void updateNode(String nodeId, LayoutNode Function(LayoutNode) transform, {Object? coalesceKey}) {
    push(LayoutOps.updateNode(value.draft, nodeId, transform), coalesceKey: coalesceKey);
  }

  /// Sets or clears the custom display name of [nodeId].
  ///
  /// Trims whitespace and clears the custom name when empty or equal to [LayoutNode.defaultLabel].
  void renameNode(String nodeId, String? name) => updateNode(nodeId, (node) => node.withName(name));

  /// Inserts or moves a widget from [payload] into [targetGroupId] at [targetIndex] and selects it.
  void placeWidget({
    required LayoutWidgetDragPayload payload,
    required String targetGroupId,
    required int targetIndex,
  }) {
    final placedId = payload.sourceWidgetId ?? nextLayoutId('w');
    final next = LayoutOps.placeWidget(
      root: value.draft,
      widgetType: payload.widgetType,
      targetGroupId: targetGroupId,
      targetIndex: targetIndex,
      sourceWidgetId: payload.sourceWidgetId,
      newWidgetId: placedId,
      allowMultiple: payload.allowMultiple,
    );
    push(next, selectWidgetId: placedId);
  }

  /// Removes [widgetId] from its owning [GroupContainer] (unless required) and falls back
  /// selection to that group.
  void removeWidget(String widgetId) {
    if (!canRemoveWidget(widgetId)) return;
    final root = value.draft;
    final ownerGroupId = LayoutOps.findWidget(root, widgetId)?.group.id;
    push(LayoutOps.removeWidget(root, widgetId), selectNodeId: ownerGroupId);
  }

  /// Transforms [widgetId] via [transform] and pushes an undoable draft preserving selection.
  void updateWidget(
    String widgetId,
    LayoutWidgetItem Function(LayoutWidgetItem) transform, {
    Object? coalesceKey,
  }) {
    push(
      LayoutOps.updateWidget(value.draft, widgetId, transform),
      selectWidgetId: widgetId,
      coalesceKey: coalesceKey,
    );
  }

  /// Whether docking or swapping [sourceId] relative to [targetId] changes the layout tree.
  bool canMoveNode({required String sourceId, String? targetId, required LayoutDropZone zone}) =>
      LayoutOps.canMoveNode(value.draft, sourceId: sourceId, targetId: targetId, zone: zone);

  /// Docks or swaps [sourceId] relative to [targetId], or docks to the root edge when [targetId]
  /// is `null`.
  void moveNode({required String sourceId, String? targetId, required LayoutDropZone zone}) {
    push(
      LayoutOps.moveNode(value.draft, sourceId: sourceId, targetId: targetId, zone: zone),
      selectNodeId: sourceId,
    );
  }

  /// Whether moving [sourceId] into [targetSplitId] at [targetIndex] changes the layout tree.
  bool canMoveNodeToSplit({
    required String sourceId,
    required String targetSplitId,
    required int targetIndex,
  }) => LayoutOps.canMoveNodeToSplit(
    value.draft,
    sourceId: sourceId,
    targetSplitId: targetSplitId,
    targetIndex: targetIndex,
  );

  /// Moves [sourceId] directly into [targetSplitId] at [targetIndex] and selects [sourceId].
  void moveNodeToSplit({
    required String sourceId,
    required String targetSplitId,
    required int targetIndex,
  }) {
    push(
      LayoutOps.moveNodeToSplit(
        value.draft,
        sourceId: sourceId,
        targetSplitId: targetSplitId,
        targetIndex: targetIndex,
      ),
      selectNodeId: sourceId,
    );
  }

  /// Captures a pre-drag snapshot before live divider resizing begins; pair with [endResize].
  void beginResize() {
    _preResizeSnapshot = value.draft;
    _clearCoalesce();
  }

  /// Applies live divider pixel deltas to [draft] without pushing intermediate undo snapshots.
  void updateResize({
    required String splitId,
    required int dividerIndex,
    required LayoutAxis axis,
    required LayoutSize firstStartSize,
    required LayoutSize secondStartSize,
    LayoutBounds firstBounds = .none,
    LayoutBounds secondBounds = .none,
    required double firstStartExtent,
    required double secondStartExtent,
    required double deltaPixels,
  }) {
    final current = value;
    final resized = solveDividerResize(
      axis: axis,
      firstSize: firstStartSize,
      secondSize: secondStartSize,
      firstBounds: firstBounds,
      secondBounds: secondBounds,
      firstExtent: firstStartExtent,
      secondExtent: secondStartExtent,
      deltaPixels: deltaPixels,
    );
    final nextRoot = LayoutOps.updateChildSizes(
      current.draft,
      splitId: splitId,
      firstIndex: dividerIndex,
      firstSize: resized.first,
      secondSize: resized.second,
    );
    if (nextRoot == current.draft) return;
    value = LayoutEditState(
      draft: nextRoot,
      selectedNodeId: current.selectedNodeId,
      selectedWidgetId: current.selectedWidgetId,
      undoStack: current.undoStack,
      redoStack: current.redoStack,
    );
  }

  /// Finalizes an active divider resize, pushing a single undo entry if the draft changed.
  void endResize() {
    final snapshot = _preResizeSnapshot;
    _preResizeSnapshot = null;
    _clearCoalesce();
    final current = value;
    if (snapshot == null || snapshot == current.draft) return;
    value = LayoutEditState(
      draft: current.draft,
      selectedNodeId: current.selectedNodeId,
      selectedWidgetId: current.selectedWidgetId,
      undoStack: [...current.undoStack, snapshot],
      redoStack: const [],
    );
  }

  void _clearCoalesce() {
    _lastCoalesceKey = null;
    _lastCoalesceTime = null;
  }

  ({String nodeId, String? widgetId}) _resolveSelection(
    LayoutNode targetRoot, {
    required String? desiredNodeId,
    required String? desiredWidgetId,
  }) {
    if (desiredWidgetId != null) {
      final loc = LayoutOps.findWidget(targetRoot, desiredWidgetId);
      if (loc != null) {
        return (nodeId: loc.group.id, widgetId: loc.item.id);
      }
    }
    final validNodeId =
        desiredNodeId != null && LayoutOps.findNode(targetRoot, desiredNodeId) != null
        ? desiredNodeId
        : targetRoot.id;
    return (nodeId: validNodeId, widgetId: null);
  }
}

// ====== Edit State & Drag Payloads ===============================================================

/// Immutable editing state for any zone using the reusable layout system.
@immutable
class const LayoutEditState({
  required final LayoutNode draft,
  final String? selectedNodeId,
  final String? selectedWidgetId,
  final List<LayoutNode> undoStack = const [],
  final List<LayoutNode> redoStack = const [],
}) {
  bool get canUndo => undoStack.isNotEmpty;
  bool get canRedo => redoStack.isNotEmpty;

  /// Currently selected container node, falling back to [draft] root if [selectedNodeId] is
  /// unset or no longer present in the tree.
  LayoutNode get selectedNode {
    if (selectedNodeId != null) {
      final found = LayoutOps.findNode(draft, selectedNodeId!);
      if (found != null) return found;
    }
    return draft;
  }

  /// Currently selected widget item and its owning group, or `null` when a container is selected.
  LayoutWidgetLocation? get selectedWidget {
    final id = selectedWidgetId;
    return id != null ? LayoutOps.findWidget(draft, id) : null;
  }
}

/// Drag payload for moving or inserting widgets across [GroupContainer]s.
@immutable
class const LayoutWidgetDragPayload({
  required final String widgetType,
  final String? sourceWidgetId,
  final bool allowMultiple = false,
});

/// Drag payload for dragging and docking an entire container node inside a layout tree.
@immutable
class const LayoutNodeDragPayload({required final String nodeId});
