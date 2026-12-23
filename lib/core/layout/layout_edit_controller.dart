import 'package:flutter/foundation.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_operations.dart';
import 'package:nordplayer/core/layout/layout_solver.dart';

/// Drag payload for moving or inserting widgets across [GroupContainer]s.
@immutable
class const LayoutWidgetDragPayload({
  required final String widgetType,
  final String? sourceWidgetId,
  final bool allowMultiple = false,
});

/// Drag payload for dragging and docking an entire container node inside a layout tree.
@immutable
class const LayoutNodeDragPayload({required final String nodeId, required final String label});

/// Immutable editing state for any zone using the reusable layout system.
@immutable
class const LayoutEditState({
  final bool isEditing = false,
  final LayoutNode? draft,
  final String? selectedNodeId,
  final String? selectedWidgetId,
  final List<LayoutNode> undoStack = const [],
  final List<LayoutNode> redoStack = const [],
}) {
  bool get canUndo => undoStack.isNotEmpty;
  bool get canRedo => redoStack.isNotEmpty;

  /// Currently selected container node, falling back to [draft] root if [selectedNodeId] is
  /// unset or no longer present in the tree.
  LayoutNode? get selectedNode {
    final root = draft;
    if (root == null) return null;
    if (selectedNodeId != null) {
      final found = LayoutOps.findNode(root, selectedNodeId!);
      if (found != null) return found;
    }
    return root;
  }

  /// Currently selected widget item and its owning group, or `null` when a container is selected.
  LayoutWidgetLocation? get selectedWidget {
    final root = draft;
    final id = selectedWidgetId;
    if (root == null || id == null) return null;
    return LayoutOps.findWidget(root, id);
  }
}

/// Reusable [ValueNotifier] controller for editing a [LayoutNode] tree with draft/commit,
/// undo/redo, live zero-spam divider resizing, and tree invariants.
class LayoutEditController({
  final int maxNestingDepth = 3,
  final Set<String> requiredWidgetTypes = const {},
}) extends ValueNotifier<LayoutEditState> {
  this : super(const LayoutEditState());

  static const Duration _coalesceWindow = Duration(milliseconds: 800);

  LayoutNode? _preResizeSnapshot;
  Object? _lastCoalesceKey;
  DateTime? _lastCoalesceTime;

  void _clearCoalesce() {
    _lastCoalesceKey = null;
    _lastCoalesceTime = null;
  }

  bool get isEditing => value.isEditing;
  LayoutNode? get draft => value.draft;
  LayoutNode? get selectedNode => value.selectedNode;
  LayoutWidgetLocation? get selectedWidget => value.selectedWidget;
  bool get canUndo => value.canUndo;
  bool get canRedo => value.canRedo;

  /// Whether [widgetType] must remain present at least once in this layout tree.
  bool isWidgetTypeRequired(String widgetType) => requiredWidgetTypes.contains(widgetType);

  /// Whether removing [widgetId] is allowed without violating [requiredWidgetTypes].
  bool canRemoveWidget(String widgetId) {
    final root = value.draft;
    if (root == null) return false;
    final loc = LayoutOps.findWidget(root, widgetId);
    if (loc == null) return false;
    if (!requiredWidgetTypes.contains(loc.item.type)) return true;
    return LayoutOps.countWidgetType(root, loc.item.type) > 1;
  }

  /// Whether removing container [nodeId] is allowed (not root and preserves all
  /// [requiredWidgetTypes]).
  bool canRemoveNode(String nodeId) {
    final root = value.draft;
    if (root == null || root.id == nodeId) return false;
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

  /// Returns the live draft while editing, or [committed] otherwise.
  LayoutNode activeRoot(LayoutNode committed) =>
      (value.isEditing && value.draft != null) ? value.draft! : committed;

  /// Enters edit mode with [initialRoot] as the draft, syncing the ID counter and selecting root.
  void enter(LayoutNode initialRoot) {
    _preResizeSnapshot = null;
    _clearCoalesce();
    syncLayoutIdCounter(initialRoot);
    value = LayoutEditState(isEditing: true, draft: initialRoot, selectedNodeId: initialRoot.id);
  }

  /// Exits edit mode and discards the draft, selection, and undo/redo stacks.
  void exit() {
    _preResizeSnapshot = null;
    _clearCoalesce();
    value = const LayoutEditState();
  }

  /// Selects the container [nodeId] and clears any active widget selection.
  void selectNode(String nodeId) {
    final current = value;
    if (!current.isEditing || current.draft == null) return;
    if (LayoutOps.findNode(current.draft!, nodeId) == null) return;
    if (current.selectedNodeId == nodeId && current.selectedWidgetId == null) return;
    value = LayoutEditState(
      isEditing: true,
      draft: current.draft,
      selectedNodeId: nodeId,
      undoStack: current.undoStack,
      redoStack: current.redoStack,
    );
  }

  /// Selects [widgetId] and sets [LayoutEditState.selectedNodeId] to its owning [GroupContainer].
  void selectWidget(String widgetId) {
    final current = value;
    final root = current.draft;
    if (!current.isEditing || root == null) return;
    final loc = LayoutOps.findWidget(root, widgetId);
    if (loc == null) return;
    if (current.selectedWidgetId == widgetId && current.selectedNodeId == loc.group.id) return;
    value = LayoutEditState(
      isEditing: true,
      draft: root,
      selectedNodeId: loc.group.id,
      selectedWidgetId: widgetId,
      undoStack: current.undoStack,
      redoStack: current.redoStack,
    );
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

  /// Commits [nextRoot] as the new draft and records the prior draft on the undo stack.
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
    final currentDraft = current.draft;
    if (!current.isEditing || currentDraft == null || currentDraft == nextRoot) return;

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
      nextUndoStack = [...current.undoStack, currentDraft];
      _lastCoalesceKey = coalesceKey;
      _lastCoalesceTime = coalesceKey != null ? now : null;
    }

    value = LayoutEditState(
      isEditing: true,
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
    if (!current.canUndo || current.draft == null) return;
    _clearCoalesce();
    final prev = current.undoStack.last;
    final resolved = _resolveSelection(
      prev,
      desiredNodeId: current.selectedNodeId,
      desiredWidgetId: current.selectedWidgetId,
    );
    value = LayoutEditState(
      isEditing: true,
      draft: prev,
      selectedNodeId: resolved.nodeId,
      selectedWidgetId: resolved.widgetId,
      undoStack: current.undoStack.sublist(0, current.undoStack.length - 1),
      redoStack: [...current.redoStack, current.draft!],
    );
  }

  /// Reapplies the most recently undone draft from the redo stack.
  void redo() {
    final current = value;
    if (!current.canRedo || current.draft == null) return;
    _clearCoalesce();
    final next = current.redoStack.last;
    final resolved = _resolveSelection(
      next,
      desiredNodeId: current.selectedNodeId,
      desiredWidgetId: current.selectedWidgetId,
    );
    value = LayoutEditState(
      isEditing: true,
      draft: next,
      selectedNodeId: resolved.nodeId,
      selectedWidgetId: resolved.widgetId,
      undoStack: [...current.undoStack, current.draft!],
      redoStack: current.redoStack.sublist(0, current.redoStack.length - 1),
    );
  }

  /// Whether splitting [nodeId] along [axis] is allowed without exceeding [maxNestingDepth].
  ///
  /// When [nest] is `true`, always wraps [nodeId] in a new [SplitContainer] along [axis],
  /// accounting for the depth of [nodeId]'s subtree.
  bool canSplit(String nodeId, LayoutAxis axis, {bool nest = false}) {
    final root = value.draft;
    if (root == null) return false;
    final target = LayoutOps.findNode(root, nodeId);
    if (target == null) return false;
    if (!nest && target is SplitContainer && target.axis == axis) return true;
    final parent = LayoutOps.parentOf(root, nodeId);
    final willNest = nest || parent == null || parent.axis != axis;
    if (!willNest) return true;
    return LayoutOps.depthOf(root, nodeId) + 1 + LayoutOps.maxDepth(target) <= maxNestingDepth;
  }

  /// Splits [nodeId] along [axis] and selects the newly created empty [GroupContainer].
  ///
  /// No-op if nesting a new split would exceed [maxNestingDepth].
  void splitNode(
    String nodeId, {
    required LayoutAxis axis,
    bool insertBefore = false,
    bool nest = false,
  }) {
    final root = value.draft;
    if (root == null || !canSplit(nodeId, axis, nest: nest)) return;

    final result = LayoutOps.splitNode(
      root,
      nodeId,
      axis: axis,
      insertBefore: insertBefore,
      nest: nest,
    );
    push(result.root, selectNodeId: result.createdId);
  }

  /// Whether [nodeId] is a nested same-axis [SplitContainer] that can be unwrapped into its parent.
  bool canUnwrapNode(String nodeId) {
    final root = value.draft;
    if (root == null) return false;
    final target = LayoutOps.findNode(root, nodeId);
    final parent = LayoutOps.parentOf(root, nodeId);
    return target is SplitContainer && parent != null && parent.axis == target.axis;
  }

  /// Moves [nodeId]'s child panes directly into its same-axis parent split and selects the parent.
  void unwrapNode(String nodeId) {
    final root = value.draft;
    if (root == null || !canUnwrapNode(nodeId)) return;
    final parent = LayoutOps.parentOf(root, nodeId)!;
    push(LayoutOps.unwrapNode(root, nodeId), selectNodeId: parent.id);
  }

  /// Removes [nodeId] (unless it is the root or contains the last instance of a required widget)
  /// and selects its parent container.
  void removeNode(String nodeId) {
    final root = value.draft;
    if (root == null || !canRemoveNode(nodeId)) return;
    final parent = LayoutOps.parentOf(root, nodeId);
    final next = LayoutOps.removeNode(root, nodeId);
    push(next, selectNodeId: parent?.id ?? next.id);
  }

  /// Transforms [nodeId] via [transform], normalizes invariants, and pushes an undoable draft.
  void updateNode(String nodeId, LayoutNode Function(LayoutNode) transform, {Object? coalesceKey}) {
    final root = value.draft;
    if (root == null) return;
    push(LayoutOps.updateNode(root, nodeId, transform), coalesceKey: coalesceKey);
  }

  /// Sets or clears the custom display name of [nodeId].
  ///
  /// Trims whitespace and clears the custom name when empty or equal to [LayoutNode.defaultLabel].
  void renameNode(String nodeId, String? name) {
    final trimmed = name?.trim();
    updateNode(nodeId, (node) {
      final next = (trimmed == null || trimmed.isEmpty || trimmed == node.defaultLabel)
          ? null
          : trimmed;
      return node.withName(next);
    });
  }

  /// Inserts or moves a widget from [payload] into [targetGroupId] at [targetIndex] and selects it.
  void placeWidget({
    required LayoutWidgetDragPayload payload,
    required String targetGroupId,
    required int targetIndex,
  }) {
    final root = value.draft;
    if (root == null) return;
    final placedId = payload.sourceWidgetId ?? nextLayoutId('w');
    final next = LayoutOps.placeWidget(
      root: root,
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
    final root = value.draft;
    if (root == null || !canRemoveWidget(widgetId)) return;
    final ownerGroupId = LayoutOps.findWidget(root, widgetId)?.group.id;
    push(LayoutOps.removeWidget(root, widgetId), selectNodeId: ownerGroupId);
  }

  /// Transforms [widgetId] via [transform] and pushes an undoable draft preserving selection.
  void updateWidget(
    String widgetId,
    LayoutWidgetItem Function(LayoutWidgetItem) transform, {
    Object? coalesceKey,
  }) {
    final root = value.draft;
    if (root == null) return;
    push(
      LayoutOps.updateWidget(root, widgetId, transform),
      selectWidgetId: widgetId,
      coalesceKey: coalesceKey,
    );
  }

  /// Reorders [widgetId] to [targetIndex] within its owning [GroupContainer].
  void reorderWidget(String widgetId, int targetIndex) {
    final root = value.draft;
    if (root == null) return;
    push(LayoutOps.reorderWidget(root, widgetId, targetIndex), selectWidgetId: widgetId);
  }

  /// Docks or swaps [sourceId] relative to [targetId] (or the root edge when [dockToRoot] is true).
  ///
  /// Rejects moves that increase tree depth beyond [maxNestingDepth].
  void moveNode({
    required String sourceId,
    required String targetId,
    required LayoutDropZone zone,
    bool dockToRoot = false,
  }) {
    final root = value.draft;
    if (root == null) return;
    final next = LayoutOps.moveNode(
      root,
      sourceId: sourceId,
      targetId: targetId,
      zone: zone,
      dockToRoot: dockToRoot,
    );
    final nextDepth = LayoutOps.maxDepth(next);
    if (nextDepth > maxNestingDepth && nextDepth > LayoutOps.maxDepth(root)) return;
    push(next, selectNodeId: sourceId);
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
    LayoutBounds firstBounds = LayoutBounds.none,
    LayoutBounds secondBounds = LayoutBounds.none,
    required double firstStartExtent,
    required double secondStartExtent,
    required double deltaPixels,
  }) {
    final current = value;
    final root = current.draft;
    if (!current.isEditing || root == null) return;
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
      root,
      splitId: splitId,
      firstIndex: dividerIndex,
      firstSize: resized.first,
      secondSize: resized.second,
    );
    if (nextRoot == root) return;
    value = LayoutEditState(
      isEditing: true,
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
    if (snapshot == null || current.draft == null || snapshot == current.draft) return;
    value = LayoutEditState(
      isEditing: true,
      draft: current.draft,
      selectedNodeId: current.selectedNodeId,
      selectedWidgetId: current.selectedWidgetId,
      undoStack: [...current.undoStack, snapshot],
      redoStack: const [],
    );
  }
}
