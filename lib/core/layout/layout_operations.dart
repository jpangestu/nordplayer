import 'dart:math' as math;

import 'package:nordplayer/core/layout/layout_node.dart';

/// Where a dragged container should land relative to its target container.
enum LayoutDropZone { left, right, top, bottom, swap }

/// Location of a [LayoutWidgetItem] within its owning [GroupContainer].
typedef LayoutWidgetLocation = ({GroupContainer group, LayoutWidgetItem item, int index});

/// Resolved target of a canvas click or hover under Figma-style top-down selection.
typedef LayoutSelectionTarget = ({String nodeId, String? widgetId});

/// Pure, immutable tree queries and operations with automatic invariant cleanup.
///
/// - Preserves nested same-axis [SplitContainer]s so sections can be sized independently.
/// - Auto-unwraps empty or single-child [SplitContainer]s.
abstract final class LayoutOps {
  // ====== Queries ================================================================================

  /// Returns the container node with [nodeId] anywhere in [root], or `null` if absent.
  static LayoutNode? findNode(LayoutNode root, String nodeId) {
    if (root.id == nodeId) return root;
    if (root is SplitContainer) {
      for (final child in root.children) {
        final found = findNode(child, nodeId);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// Returns the immediate [SplitContainer] parent of [childId], or `null` if [childId] is root
  /// or not found.
  static SplitContainer? parentOf(LayoutNode root, String childId) {
    if (root is! SplitContainer) return null;
    for (final child in root.children) {
      if (child.id == childId) return root;
      final found = parentOf(child, childId);
      if (found != null) return found;
    }
    return null;
  }

  /// Returns the path of nodes from [root] down to [nodeId] inclusive, or empty if not found.
  static List<LayoutNode> pathTo(LayoutNode root, String nodeId) {
    if (root.id == nodeId) return [root];
    if (root is SplitContainer) {
      for (final child in root.children) {
        final sub = pathTo(child, nodeId);
        if (sub.isNotEmpty) return [root, ...sub];
      }
    }
    return const [];
  }

  /// Locates [widgetId] across all [GroupContainer]s in [root], or returns `null` if absent.
  static LayoutWidgetLocation? findWidget(LayoutNode root, String widgetId) {
    switch (root) {
      case GroupContainer(:final items):
        for (var i = 0; i < items.length; i++) {
          if (items[i].id == widgetId) {
            return (group: root, item: items[i], index: i);
          }
        }
        return null;
      case SplitContainer(:final children):
        for (final child in children) {
          final found = findWidget(child, widgetId);
          if (found != null) return found;
        }
        return null;
    }
  }

  /// Whether any [GroupContainer] in [root] currently contains an item of [widgetType].
  static bool containsWidgetType(LayoutNode root, String widgetType) =>
      countWidgetType(root, widgetType) > 0;

  /// Number of widget items of [widgetType] across all [GroupContainer]s in [root].
  static int countWidgetType(LayoutNode root, String widgetType) {
    return switch (root) {
      GroupContainer(:final items) => items.where((i) => i.type == widgetType).length,
      SplitContainer(:final children) => children.fold<int>(
        0,
        (sum, child) => sum + countWidgetType(child, widgetType),
      ),
    };
  }

  /// Whether [root] contains at least one item for every type in [widgetTypes].
  static bool containsAllWidgetTypes(LayoutNode root, Iterable<String> widgetTypes) =>
      widgetTypes.every((type) => containsWidgetType(root, type));

  // ====== Normalization & Pruning ================================================================

  /// Normalizes [node] to preserve layout tree invariants.
  ///
  /// - Replaces empty [SplitContainer]s with an empty [GroupContainer].
  /// - Unwraps any [SplitContainer] with a single child (promoting that child while keeping the
  ///   split's size, and preserving the split's bounds if the child has none).
  /// - Preserves nested same-axis [SplitContainer]s so multi-pane sections can carry their own size,
  ///   spacing, and padding.
  static LayoutNode normalize(LayoutNode node) {
    if (node is GroupContainer) return node;

    final split = node as SplitContainer;
    final normalizedChildren = [for (final child in split.children) normalize(child)];

    if (normalizedChildren.isEmpty) {
      return GroupContainer(
        id: split.id,
        name: split.name,
        size: split.size,
        bounds: split.bounds,
        axis: split.axis,
      );
    }

    if (normalizedChildren.length == 1) {
      final promoted = normalizedChildren.first.copyWith(size: split.size);
      return promoted.bounds.isEmpty && !split.bounds.isEmpty
          ? promoted.copyWith(bounds: split.bounds)
          : promoted;
    }

    return split.copyWith(children: normalizedChildren);
  }

  /// Returns a copy of [root] with all widgets whose type is in [hiddenTypes] removed at runtime.
  ///
  /// - Groups that become empty because their widgets were pruned are dropped (intentionally empty
  ///   spacer groups are preserved).
  /// - Empty splits cascade upward and return `null`.
  /// - Single-child splits unwrap when [SplitContainer.padding] is zero,
  ///   [SplitContainer.mainAlignment] is [LayoutAlign.start],
  ///   [SplitContainer.crossAlignment] is [LayoutCrossAlign.stretch], and
  ///   [SplitContainer.bounds] is empty; otherwise the wrapper is kept to preserve its layout rules.
  static LayoutNode? pruneWidgetTypes(LayoutNode root, Set<String> hiddenTypes) {
    if (hiddenTypes.isEmpty) return root;

    LayoutNode? visit(LayoutNode node) {
      switch (node) {
        case GroupContainer(:final items):
          if (items.isEmpty) return node;
          final remaining = [
            for (final item in items)
              if (!hiddenTypes.contains(item.type)) item,
          ];
          if (remaining.length == items.length) return node;
          if (remaining.isEmpty) return null;
          return node.copyWith(items: remaining);
        case SplitContainer(:final children):
          var changed = false;
          final nextChildren = <LayoutNode>[];
          for (final child in children) {
            final updated = visit(child);
            if (!identical(updated, child)) changed = true;
            if (updated != null) nextChildren.add(updated);
          }
          if (!changed) return node;
          if (nextChildren.isEmpty) return null;
          if (nextChildren.length == 1) {
            final canUnwrap =
                node.padding == .zero &&
                node.mainAlignment == .start &&
                node.crossAlignment == .stretch &&
                node.bounds.isEmpty;
            return canUnwrap
                ? nextChildren.first.copyWith(size: node.size)
                : node.copyWith(children: nextChildren);
          }
          return node.copyWith(children: nextChildren);
      }
    }

    return visit(root);
  }

  // ====== Container Mutations ====================================================================

  /// Transforms the node matching [targetId] and normalizes the tree.
  static LayoutNode updateNode(
    LayoutNode root,
    String targetId,
    LayoutNode Function(LayoutNode node) transform,
  ) {
    LayoutNode visit(LayoutNode current) {
      if (current.id == targetId) return transform(current);
      return current is SplitContainer ? _mapChildren(current, visit) : current;
    }

    return normalize(visit(root));
  }

  /// Splits [targetId] along [axis], appending a new empty [GroupContainer].
  ///
  /// When [nest] is `false`:
  /// - If [targetId] is a [SplitContainer] with matching [axis], appends directly inside it.
  /// - Else if [targetId]'s parent shares [axis], inserts directly after [targetId] as a sibling.
  /// Otherwise (including [nest] == `true`), wraps [targetId] in a new [SplitContainer] that
  /// preserves [targetId]'s size.
  static ({LayoutNode root, String createdId}) splitNode(
    LayoutNode root,
    String targetId, {
    required LayoutAxis axis,
    bool nest = false,
  }) {
    final newGroup = GroupContainer(
      id: nextLayoutId('g'),
      size: const FlexSize(1.0),
      axis: .horizontal,
      mainAlignment: .center,
    );

    if (!nest) {
      final target = findNode(root, targetId);
      if (target is SplitContainer && target.axis == axis) {
        final nextRoot = updateNode(root, target.id, (n) {
          final s = n as SplitContainer;
          return s.copyWith(children: [...s.children, newGroup]);
        });
        return (root: nextRoot, createdId: newGroup.id);
      }

      final parent = parentOf(root, targetId);
      if (parent != null && parent.axis == axis) {
        final nextRoot = updateNode(root, parent.id, (n) {
          final s = n as SplitContainer;
          final idx = s.children.indexWhere((c) => c.id == targetId);
          if (idx == -1) return s;
          final list = List<LayoutNode>.of(s.children)..insert(idx + 1, newGroup);
          return s.copyWith(children: list);
        });
        return (root: nextRoot, createdId: newGroup.id);
      }
    }

    final nextRoot = updateNode(root, targetId, (target) {
      final existingAsChild = target.copyWith(size: const FlexSize(1.0));
      return SplitContainer(
        id: nextLayoutId('s'),
        size: target.size,
        axis: axis,
        children: [existingAsChild, newGroup],
      );
    });
    return (root: nextRoot, createdId: newGroup.id);
  }

  /// Moves the children of a nested same-axis [SplitContainer] ([splitId]) directly into its
  /// parent split, removing the wrapper container.
  static LayoutNode unwrapNode(LayoutNode root, String splitId) {
    final target = findNode(root, splitId);
    final parent = parentOf(root, splitId);
    if (target is! SplitContainer || parent == null || parent.axis != target.axis) {
      return root;
    }

    return updateNode(root, parent.id, (node) {
      final s = node as SplitContainer;
      final idx = s.children.indexWhere((c) => c.id == splitId);
      if (idx == -1) return s;
      return s.copyWith(
        children: [
          ...s.children.sublist(0, idx),
          ...target.children,
          ...s.children.sublist(idx + 1),
        ],
      );
    });
  }

  /// Removes a container node by [nodeId]. Cannot remove the root node itself.
  static LayoutNode removeNode(LayoutNode root, String nodeId) {
    if (root.id == nodeId) return root;

    LayoutNode? visit(LayoutNode current) {
      if (current.id == nodeId) return null;
      if (current is SplitContainer) {
        final next = <LayoutNode>[];
        var changed = false;
        for (final child in current.children) {
          final result = visit(child);
          if (result == null) {
            changed = true;
          } else {
            if (!identical(result, child)) changed = true;
            next.add(result);
          }
        }
        if (!changed) return current;
        if (next.isEmpty) return null;
        return current.copyWith(children: next);
      }
      return current;
    }

    final pruned = visit(root);
    return pruned != null ? normalize(pruned) : root;
  }

  /// Updates the sizes of two adjacent children inside [splitId].
  static LayoutNode updateChildSizes(
    LayoutNode root, {
    required String splitId,
    required int firstIndex,
    required LayoutSize firstSize,
    required LayoutSize secondSize,
  }) {
    return updateNode(root, splitId, (node) {
      if (node is! SplitContainer) return node;
      if (firstIndex < 0 || firstIndex + 1 >= node.children.length) return node;
      final list = List<LayoutNode>.of(node.children);
      list[firstIndex] = list[firstIndex].copyWith(size: firstSize);
      list[firstIndex + 1] = list[firstIndex + 1].copyWith(size: secondSize);
      return node.copyWith(children: list);
    });
  }

  /// Whether [splitId] is a [SplitContainer] with at least two [FlexSize] children whose weights
  /// are not already equalized to `1.0`.
  static bool canEqualizeSplit(LayoutNode root, String splitId) {
    final node = findNode(root, splitId);
    if (node is! SplitContainer) return false;
    var flexCount = 0;
    var hasNonDefault = false;
    for (final child in node.children) {
      if (child.size case FlexSize(:final weight)) {
        flexCount++;
        if ((weight - 1.0).abs() > 0.001) hasNonDefault = true;
      }
    }
    return flexCount >= 2 && hasNonDefault;
  }

  /// Resets all [FlexSize] children of [splitId] to weight `1.0`, leaving fixed and fit-content
  /// siblings unchanged.
  static LayoutNode equalizeSplit(LayoutNode root, String splitId) {
    if (!canEqualizeSplit(root, splitId)) return root;
    return updateNode(root, splitId, (node) {
      final split = node as SplitContainer;
      return split.copyWith(
        children: [
          for (final child in split.children)
            child.size is FlexSize ? child.copyWith(size: const FlexSize(1.0)) : child,
        ],
      );
    });
  }

  // ====== Widget Mutations =======================================================================

  /// Removes a widget item by [widgetId] from whichever [GroupContainer] owns it.
  static LayoutNode removeWidget(LayoutNode root, String widgetId) {
    final loc = findWidget(root, widgetId);
    if (loc == null) return root;
    return updateNode(root, loc.group.id, (node) {
      final group = node as GroupContainer;
      return group.copyWith(
        items: [
          for (final item in group.items)
            if (item.id != widgetId) item,
        ],
      );
    });
  }

  /// Removes all widget items of [widgetType] across the entire tree.
  static LayoutNode removeWidgetTypeEverywhere(LayoutNode root, String widgetType) {
    LayoutNode visit(LayoutNode current) {
      switch (current) {
        case GroupContainer(:final items):
          final filtered = [
            for (final item in items)
              if (item.type != widgetType) item,
          ];
          return filtered.length == items.length ? current : current.copyWith(items: filtered);
        case SplitContainer():
          return _mapChildren(current, visit);
      }
    }

    return visit(root);
  }

  /// Moves or inserts a widget into [targetGroupId] at [targetIndex].
  ///
  /// - When [sourceWidgetId] is provided, moves that existing item (adjusting [targetIndex] if
  ///   moving forward within the same group).
  /// - When inserting from a palette (`sourceWidgetId == null`) and [allowMultiple] is `false`,
  ///   removes any existing items of [widgetType] first so singleton widgets stay unique.
  /// - Uses [newWidgetId] when creating a fresh item if provided, otherwise generates an ID.
  static LayoutNode placeWidget({
    required LayoutNode root,
    required String widgetType,
    required String targetGroupId,
    required int targetIndex,
    String? sourceWidgetId,
    String? newWidgetId,
    bool allowMultiple = false,
  }) {
    final preservedSize = sourceWidgetId != null
        ? findWidget(root, sourceWidgetId)?.item.size
        : null;
    var nextRoot = root;
    var adjustedIndex = targetIndex;

    if (sourceWidgetId != null) {
      final target = findNode(nextRoot, targetGroupId);
      if (target is GroupContainer) {
        final oldIdx = target.items.indexWhere((i) => i.id == sourceWidgetId);
        if (oldIdx != -1 && oldIdx < adjustedIndex) {
          adjustedIndex--;
        }
      }
      nextRoot = removeWidget(nextRoot, sourceWidgetId);
    } else if (!allowMultiple) {
      final target = findNode(nextRoot, targetGroupId);
      if (target is GroupContainer) {
        final existingIdx = target.items.indexWhere((i) => i.type == widgetType);
        if (existingIdx != -1 && existingIdx < adjustedIndex) {
          adjustedIndex--;
        }
      }
      nextRoot = removeWidgetTypeEverywhere(nextRoot, widgetType);
    }

    final item = LayoutWidgetItem(
      id: sourceWidgetId ?? newWidgetId ?? nextLayoutId('w'),
      type: widgetType,
      size: preservedSize,
    );
    return updateNode(nextRoot, targetGroupId, (node) {
      if (node is! GroupContainer) return node;
      final list = List<LayoutWidgetItem>.of(node.items);
      list.insert(adjustedIndex.clamp(0, list.length), item);
      return node.copyWith(items: list);
    });
  }

  /// Transforms the [LayoutWidgetItem] matching [widgetId] wherever it appears in [root].
  static LayoutNode updateWidget(
    LayoutNode root,
    String widgetId,
    LayoutWidgetItem Function(LayoutWidgetItem item) transform,
  ) {
    final loc = findWidget(root, widgetId);
    if (loc == null) return root;
    return updateNode(root, loc.group.id, (node) {
      final group = node as GroupContainer;
      return group.copyWith(
        items: [for (final item in group.items) item.id == widgetId ? transform(item) : item],
      );
    });
  }

  // ====== Selection & Lowest Common Ancestor =====================================================

  /// Returns the direct child of `LCA(anchorId, targetId)` along [targetId]'s branch, or `null`
  /// if [targetId] is not in [root].
  ///
  /// Used by both Figma-style canvas selection and LCA-scoped container drop targeting.
  static LayoutNode? peerUnderLca(
    LayoutNode root, {
    required String anchorId,
    required String targetId,
  }) {
    final targetPath = pathTo(root, targetId);
    if (targetPath.isEmpty) return null;
    final anchorPath = pathTo(root, anchorId);
    var lcaIndex = 0;
    final maxCommon = math.min(anchorPath.length, targetPath.length);
    while (lcaIndex + 1 < maxCommon && anchorPath[lcaIndex + 1].id == targetPath[lcaIndex + 1].id) {
      lcaIndex++;
    }
    return targetPath[math.min(lcaIndex + 1, targetPath.length - 1)];
  }

  /// Resolves which container or widget should be selected when clicking [hitNodeId] (and
  /// optionally [hitWidgetId] inside it) under Figma-style top-down selection rules.
  ///
  /// - [directSelect] (`Ctrl+Click`): immediately selects [hitWidgetId] if non-null, else
  ///   [hitNodeId].
  /// - [drillDown] (double-click): steps one level deeper from the current selection toward the
  ///   clicked target, or selects [hitWidgetId] when its owning group is already selected.
  /// - Single click:
  ///   - On a single-[GroupContainer] root, selects [hitWidgetId] directly when clicked.
  ///   - Inside the group of an already-selected widget, switches directly to [hitWidgetId] (or
  ///     back to [hitNodeId] when clicking empty space).
  ///   - Inside an already-selected non-root container, keeps that container selected so dragging
  ///     moves it directly.
  ///   - Otherwise selects the direct child of `LCA(selectedNodeId, hitNodeId)` via [peerUnderLca].
  static LayoutSelectionTarget resolveCanvasSelection({
    required LayoutNode root,
    required String selectedNodeId,
    required String? selectedWidgetId,
    required String hitNodeId,
    required String? hitWidgetId,
    bool drillDown = false,
    bool directSelect = false,
  }) {
    if (directSelect) {
      return (nodeId: hitNodeId, widgetId: hitWidgetId);
    }

    final hitPath = pathTo(root, hitNodeId);
    if (hitPath.isEmpty) return (nodeId: hitNodeId, widgetId: hitWidgetId);

    if (selectedWidgetId == null) {
      final selIndexInHit = hitPath.indexWhere((n) => n.id == selectedNodeId);
      if (selIndexInHit != -1) {
        if (drillDown || selectedNodeId == root.id) {
          return selIndexInHit + 1 < hitPath.length
              ? (nodeId: hitPath[selIndexInHit + 1].id, widgetId: null)
              : (nodeId: hitNodeId, widgetId: hitWidgetId);
        }
        return (nodeId: selectedNodeId, widgetId: null);
      }
    } else if (selectedNodeId == hitNodeId) {
      return (nodeId: hitNodeId, widgetId: hitWidgetId);
    }

    final peer = peerUnderLca(root, anchorId: selectedNodeId, targetId: hitNodeId);
    return (nodeId: peer?.id ?? hitNodeId, widgetId: null);
  }

  // ====== Moving & Docking =======================================================================

  /// Whether moving [sourceId] into [targetSplitId] at [targetIndex] is valid and changes [root].
  ///
  /// Performs a pure structural check without allocating candidate trees or advancing layout IDs.
  static bool canMoveNodeToSplit(
    LayoutNode root, {
    required String sourceId,
    required String targetSplitId,
    required int targetIndex,
  }) {
    if (sourceId == root.id || sourceId == targetSplitId) return false;
    final source = findNode(root, sourceId);
    final targetSplit = findNode(root, targetSplitId);
    if (source == null || targetSplit is! SplitContainer) return false;
    if (findNode(source, targetSplitId) != null) return false;

    final oldIndex = targetSplit.children.indexWhere((c) => c.id == sourceId);
    if (oldIndex != -1) {
      final adjusted = oldIndex < targetIndex ? targetIndex - 1 : targetIndex;
      final clamped = adjusted.clamp(0, targetSplit.children.length - 1);
      return clamped != oldIndex;
    }

    final surviving = targetSplit.children.where((c) => !_wouldEliminate(c, sourceId)).length;
    return surviving >= 2;
  }

  /// Moves [sourceId] into [targetSplitId] at [targetIndex], preserving [targetSplitId]'s axis,
  /// spacing, padding, and sibling sizes.
  static LayoutNode moveNodeToSplit(
    LayoutNode root, {
    required String sourceId,
    required String targetSplitId,
    required int targetIndex,
  }) {
    if (sourceId == root.id || sourceId == targetSplitId) return root;
    final source = findNode(root, sourceId);
    final targetSplit = findNode(root, targetSplitId);
    if (source == null || targetSplit is! SplitContainer) return root;
    if (findNode(source, targetSplitId) != null) return root;

    // Fast path: reorder in place when source is already a direct child of targetSplitId.
    final oldIndex = targetSplit.children.indexWhere((c) => c.id == sourceId);
    if (oldIndex != -1) {
      final adjusted = oldIndex < targetIndex ? targetIndex - 1 : targetIndex;
      final clamped = adjusted.clamp(0, targetSplit.children.length - 1);
      if (clamped == oldIndex) return root;
      return updateNode(root, targetSplitId, (n) {
        final s = n as SplitContainer;
        final list = List<LayoutNode>.of(s.children)..removeAt(oldIndex);
        list.insert(clamped, source);
        return s.copyWith(children: list);
      });
    }

    final withoutSource = removeNode(root, sourceId);
    if (findNode(withoutSource, targetSplitId) is! SplitContainer) return root;

    return updateNode(withoutSource, targetSplitId, (n) {
      final s = n as SplitContainer;
      final list = List<LayoutNode>.of(s.children);
      list.insert(targetIndex.clamp(0, list.length), source);
      return s.copyWith(children: list);
    });
  }

  /// Whether docking or swapping [sourceId] relative to [targetId] (or along the root outer edge
  /// when [targetId] is `null`) is valid and changes [root].
  ///
  /// Performs a pure structural check without allocating candidate trees or advancing layout IDs.
  static bool canMoveNode(
    LayoutNode root, {
    required String sourceId,
    String? targetId,
    required LayoutDropZone zone,
  }) {
    if (sourceId == root.id) return false;
    final source = findNode(root, sourceId);
    if (source == null) return false;

    if (zone == .swap) {
      if (targetId == null || sourceId == targetId) return false;
      final target = findNode(root, targetId);
      if (target == null) return false;
      return findNode(source, targetId) == null && findNode(target, sourceId) == null;
    }

    final LayoutAxis axis = (zone == .left || zone == .right) ? .horizontal : .vertical;
    final insertBefore = zone == .left || zone == .top;

    if (targetId == null) {
      if (_wouldEliminate(root, sourceId)) return false;
      if (root is SplitContainer && root.children.any((c) => c.id == sourceId)) {
        if (root.axis == axis) {
          return insertBefore
              ? root.children.first.id != sourceId
              : root.children.last.id != sourceId;
        }
        return true;
      }
      return true;
    }

    if (sourceId == targetId) return false;
    final target = findNode(root, targetId);
    if (target == null) return false;
    if (findNode(source, targetId) != null || findNode(target, sourceId) != null) return false;

    final sourceParent = parentOf(root, sourceId);
    final targetParent = parentOf(root, targetId);
    if (sourceParent != null &&
        targetParent != null &&
        sourceParent.id == targetParent.id &&
        sourceParent.axis == axis) {
      final sourceIdx = sourceParent.children.indexWhere((c) => c.id == sourceId);
      final targetIdx = sourceParent.children.indexWhere((c) => c.id == targetId);
      return insertBefore ? sourceIdx != targetIdx - 1 : sourceIdx != targetIdx + 1;
    }

    return true;
  }

  /// Moves [sourceId] to dock beside [targetId] (or swap with it).
  ///
  /// When [targetId] is `null`, docks [sourceId] along the outer edge of the entire root tree.
  static LayoutNode moveNode(
    LayoutNode root, {
    required String sourceId,
    String? targetId,
    required LayoutDropZone zone,
  }) {
    if (sourceId == root.id) return root;
    final source = findNode(root, sourceId);
    if (source == null) return root;

    if (zone == .swap) {
      return _swapNodes(root, source: source, targetId: targetId);
    }

    final LayoutAxis axis = (zone == .left || zone == .right) ? .horizontal : .vertical;
    final insertBefore = zone == .left || zone == .top;

    if (targetId == null) {
      return _dockToRootEdge(root, source: source, axis: axis, insertBefore: insertBefore);
    }

    if (sourceId == targetId) return root;
    final target = findNode(root, targetId);
    if (target == null) return root;
    if (findNode(source, targetId) != null || findNode(target, sourceId) != null) return root;

    // Reorder or re-orient in place when source and target share the same parent split so the
    // parent preserves its id, name, spacing, padding, and sibling sizes.
    final sourceParent = parentOf(root, sourceId);
    final targetParent = parentOf(root, targetId);
    if (sourceParent != null && targetParent != null && sourceParent.id == targetParent.id) {
      if (sourceParent.axis == axis) {
        return updateNode(root, sourceParent.id, (n) {
          final s = n as SplitContainer;
          final list = [
            for (final c in s.children)
              if (c.id != sourceId) c,
          ];
          final targetIdx = list.indexWhere((c) => c.id == targetId);
          if (targetIdx == -1) return s;
          list.insert(insertBefore ? targetIdx : targetIdx + 1, source);
          return s.copyWith(children: list);
        });
      }
      if (sourceParent.children.length == 2) {
        return updateNode(root, sourceParent.id, (n) {
          final s = n as SplitContainer;
          return s.copyWith(
            axis: axis,
            children: insertBefore ? [source, target] : [target, source],
          );
        });
      }
    }

    final withoutSource = removeNode(root, sourceId);
    if (findNode(withoutSource, targetId) == null) return root;

    final parent = parentOf(withoutSource, targetId);
    if (parent != null && parent.axis == axis) {
      return updateNode(withoutSource, parent.id, (n) {
        final s = n as SplitContainer;
        final idx = s.children.indexWhere((c) => c.id == targetId);
        if (idx == -1) return s;
        final list = List<LayoutNode>.of(s.children);
        list.insert(insertBefore ? idx : idx + 1, source);
        return s.copyWith(children: list);
      });
    }

    return updateNode(
      withoutSource,
      targetId,
      (existing) =>
          _wrapPair(existing: existing, source: source, axis: axis, insertBefore: insertBefore),
    );
  }

  // ====== Private Helpers ========================================================================

  static LayoutNode _mapChildren(SplitContainer split, LayoutNode Function(LayoutNode child) fn) {
    var changed = false;
    final next = <LayoutNode>[];
    for (final child in split.children) {
      final updated = fn(child);
      if (!identical(updated, child)) changed = true;
      next.add(updated);
    }
    return changed ? split.copyWith(children: next) : split;
  }

  static bool _wouldEliminate(LayoutNode node, String removedId) {
    if (node.id == removedId) return true;
    return node is SplitContainer && node.children.every((c) => _wouldEliminate(c, removedId));
  }

  static SplitContainer _wrapPair({
    required LayoutNode existing,
    required LayoutNode source,
    required LayoutAxis axis,
    required bool insertBefore,
  }) {
    final wrapperSize = (existing.size is FitContentSize && source.size is FlexSize)
        ? const FlexSize(1.0)
        : existing.size;
    final existingAsChild = existing.size is FitContentSize
        ? existing
        : existing.copyWith(size: const FlexSize(1.0));
    return SplitContainer(
      id: nextLayoutId('s'),
      size: wrapperSize,
      axis: axis,
      children: insertBefore ? [source, existingAsChild] : [existingAsChild, source],
    );
  }

  static LayoutNode _swapNodes(
    LayoutNode root, {
    required LayoutNode source,
    required String? targetId,
  }) {
    if (targetId == null || source.id == targetId) return root;
    final target = findNode(root, targetId);
    if (target == null) return root;
    if (findNode(source, targetId) != null || findNode(target, source.id) != null) return root;

    LayoutNode visit(LayoutNode current) {
      if (current.id == source.id) return target.copyWith(size: source.size);
      if (current.id == targetId) return source.copyWith(size: target.size);
      return current is SplitContainer ? _mapChildren(current, visit) : current;
    }

    return normalize(visit(root));
  }

  static LayoutNode _dockToRootEdge(
    LayoutNode root, {
    required LayoutNode source,
    required LayoutAxis axis,
    required bool insertBefore,
  }) {
    // Reorder or re-orient in place when source is a direct child of root so root preserves
    // its id, name, spacing, and padding instead of being unwrapped and recreated.
    if (root is SplitContainer && root.children.any((c) => c.id == source.id)) {
      if (root.axis == axis) {
        final nextChildren = [
          for (final c in root.children)
            if (c.id != source.id) c,
        ];
        nextChildren.insert(insertBefore ? 0 : nextChildren.length, source);
        return normalize(root.copyWith(children: nextChildren));
      }
      if (root.children.length == 2) {
        final remaining = root.children.firstWhere((c) => c.id != source.id);
        return normalize(
          root.copyWith(
            axis: axis,
            children: insertBefore ? [source, remaining] : [remaining, source],
          ),
        );
      }
    }

    final withoutSource = removeNode(root, source.id);
    if (withoutSource == root) return root;

    if (withoutSource is SplitContainer && withoutSource.axis == axis) {
      final nextChildren = List<LayoutNode>.of(withoutSource.children);
      nextChildren.insert(insertBefore ? 0 : nextChildren.length, source);
      return normalize(withoutSource.copyWith(children: nextChildren));
    }

    return normalize(
      _wrapPair(existing: withoutSource, source: source, axis: axis, insertBefore: insertBefore),
    );
  }
}
