import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';

/// Panels hosted in the layout editor's left dock.
enum EditorLeftPanel({required final String label, required final IconData icon}) {
  tree(label: 'Tree', icon: LucideIcons.listTree),
  widgets(label: 'Widgets', icon: editorWidgetIcon),
}

class const EditorLeftBar({
  super.key,
  required final EditorLeftPanel activePanel,
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutEditController controller,
  required final String selectedNodeId,
  final String? selectedWidgetId,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  final ValueChanged<bool>? onRemovableDragChanged,
  final bool isPreview = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surfaceContainerLow,
      child: IndexedStack(
        index: activePanel.index,
        children: [
          ExcludeFocus(
            excluding: activePanel != .tree,
            child: _TreeViewSection(
              zone: zone,
              root: root,
              controller: controller,
              selectedNodeId: selectedNodeId,
              selectedWidgetId: selectedWidgetId,
              onCursorOverrideChanged: onCursorOverrideChanged,
              onRemovableDragChanged: onRemovableDragChanged,
              isPreview: isPreview,
              isActive: activePanel == .tree,
            ),
          ),
          _WidgetsSection(
            zone: zone,
            root: root,
            controller: controller,
            selectedNodeId: selectedNodeId,
            selectedWidgetId: selectedWidgetId,
            onCursorOverrideChanged: onCursorOverrideChanged,
            isPreview: isPreview,
          ),
        ],
      ),
    );
  }
}

// ====== Tree View ================================================================================

class const _TreeViewSection({
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutEditController controller,
  required final String selectedNodeId,
  required final String? selectedWidgetId,
  required final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  required final ValueChanged<bool>? onRemovableDragChanged,
  required final bool isPreview,
  required final bool isActive,
}) extends StatefulWidget {
  @override
  State<_TreeViewSection> createState() => _TreeViewSectionState();
}

class _TreeViewSectionState extends State<_TreeViewSection> {
  final Set<String> _collapsedIds = {};
  final FocusNode _treeFocusNode = FocusNode(debugLabel: 'layout_tree_view');

  String? _renamingNodeId;
  String? _lastTapNodeId;
  DateTime? _lastTapTime;

  @override
  void didUpdateWidget(_TreeViewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      _renamingNodeId = null;
      if (_treeFocusNode.hasFocus) _treeFocusNode.unfocus();
    }
    final nodeChanged = widget.selectedNodeId != oldWidget.selectedNodeId;
    final widgetChanged = widget.selectedWidgetId != oldWidget.selectedWidgetId;
    if (nodeChanged || widgetChanged) {
      final path = LayoutOps.pathTo(widget.root, widget.selectedNodeId);
      final expandEnd = widget.selectedWidgetId != null ? path.length : path.length - 1;
      for (var i = 0; i < expandEnd; i++) {
        _collapsedIds.remove(path[i].id);
      }
    }
    if (_renamingNodeId != null &&
        (widget.isPreview || LayoutOps.findNode(widget.root, _renamingNodeId!) == null)) {
      _renamingNodeId = null;
    }
  }

  @override
  void dispose() {
    _treeFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (:entries, :collapsibleIds) = _collectTree();

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const EditorPanelHeader(title: 'TREE VIEW'),
        Expanded(
          child: Focus(
            focusNode: _treeFocusNode,
            onKeyEvent: (node, event) => _handleKeyEvent(node, event, entries, collapsibleIds),
            child: ListView.builder(
              padding: const .only(bottom: 6),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final isSelected = entry.matchesSelection(
                  widget.selectedNodeId,
                  widget.selectedWidgetId,
                );
                final isRenaming = !entry.isWidget && _renamingNodeId == entry.targetNodeId;
                final canRemoveWidget =
                    entry.isWidget && widget.controller.canRemoveWidget(entry.widgetItem!.id);
                final isLockedWidget =
                    entry.isWidget &&
                    !canRemoveWidget &&
                    widget.controller.isWidgetTypeRequired(entry.widgetItem!.type);
                return _TreeRow(
                  key: ValueKey(entry.key),
                  entry: entry,
                  controller: widget.controller,
                  isPreview: widget.isPreview,
                  isSelected: isSelected,
                  isRenaming: isRenaming,
                  isLocked: isLockedWidget,
                  lockTooltip: isLockedWidget ? 'Required in ${widget.zone.label}' : null,
                  onTap: () => _handleRowTap(entry),
                  onCommitRename: (text, {required refocusTree}) =>
                      _commitRename(entry.targetNodeId, text, refocusTree: refocusTree),
                  onCancelRename: _cancelRename,
                  onToggleExpand: entry.hasChildren
                      ? () => _toggleExpanded(entry.targetNodeId)
                      : null,
                  onRemoveWidget: (!widget.isPreview && canRemoveWidget)
                      ? () => widget.controller.removeWidget(entry.widgetItem!.id)
                      : null,
                  onCursorOverrideChanged: widget.onCursorOverrideChanged,
                  onRemovableDragChanged: widget.onRemovableDragChanged,
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  void _handleRowTap(_TreeEntry entry) {
    final now = DateTime.now();
    final isDoubleTap =
        !widget.isPreview &&
        !entry.isWidget &&
        widget.selectedWidgetId == null &&
        widget.selectedNodeId == entry.targetNodeId &&
        _lastTapNodeId == entry.targetNodeId &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= kDoubleTapTimeout;

    if (isDoubleTap) {
      _lastTapNodeId = null;
      _lastTapTime = null;
      _startRename(entry.targetNodeId);
      return;
    }

    _lastTapNodeId = entry.isWidget ? null : entry.targetNodeId;
    _lastTapTime = entry.isWidget ? null : now;
    _treeFocusNode.requestFocus();
    if (entry.isWidget) {
      widget.controller.selectWidget(entry.widgetItem!.id);
    } else {
      widget.controller.selectNode(entry.targetNodeId);
    }
  }

  void _toggleExpanded(String nodeId) {
    _lastTapNodeId = null;
    _lastTapTime = null;
    setState(() {
      if (!_collapsedIds.remove(nodeId)) {
        _collapsedIds.add(nodeId);
      }
    });
  }

  void _startRename(String nodeId) {
    if (!widget.isPreview) setState(() => _renamingNodeId = nodeId);
  }

  void _commitRename(String nodeId, String text, {required bool refocusTree}) {
    if (_renamingNodeId != nodeId) return;
    setState(() => _renamingNodeId = null);
    widget.controller.renameNode(nodeId, text);
    if (refocusTree && mounted) _treeFocusNode.requestFocus();
  }

  void _cancelRename() {
    if (_renamingNodeId == null) return;
    setState(() => _renamingNodeId = null);
    if (mounted) _treeFocusNode.requestFocus();
  }

  ({List<_TreeEntry> entries, List<String> collapsibleIds}) _collectTree() {
    final entries = <_TreeEntry>[];
    final nonRootCollapsible = <String>[];
    var rootCollapsible = false;

    void visit(
      LayoutNode node,
      int depth, {
      required bool visible,
      String? parentSplitId,
      int? indexInParent,
    }) {
      final hasChildren = switch (node) {
        SplitContainer(:final children) => children.isNotEmpty,
        GroupContainer(:final items) => items.isNotEmpty,
      };
      if (hasChildren) {
        if (depth == 0) {
          rootCollapsible = true;
        } else {
          nonRootCollapsible.add(node.id);
        }
      }

      final isExpanded = !_collapsedIds.contains(node.id);
      if (visible) {
        entries.add(
          _TreeEntry(
            targetNodeId: node.id,
            parentSplitId: parentSplitId,
            indexInParent: indexInParent,
            node: node,
            depth: depth,
            hasChildren: hasChildren,
            isExpanded: isExpanded,
          ),
        );
      }

      final childrenVisible = visible && isExpanded;
      switch (node) {
        case SplitContainer(:final children):
          for (var i = 0; i < children.length; i++) {
            visit(
              children[i],
              depth + 1,
              visible: childrenVisible,
              parentSplitId: node.id,
              indexInParent: i,
            );
          }
        case GroupContainer(:final items):
          if (childrenVisible) {
            for (var i = 0; i < items.length; i++) {
              final item = items[i];
              entries.add(
                _TreeEntry(
                  targetNodeId: node.id,
                  indexInParent: i,
                  widgetItem: item,
                  widgetLabel: widget.zone.labelForWidget(item.type),
                  depth: depth + 1,
                ),
              );
            }
          }
      }
    }

    visit(widget.root, 0, visible: true);
    final collapsibleIds = nonRootCollapsible.isNotEmpty
        ? nonRootCollapsible
        : (rootCollapsible ? [widget.root.id] : const <String>[]);
    return (entries: entries, collapsibleIds: collapsibleIds);
  }

  KeyEventResult _handleKeyEvent(
    FocusNode _,
    KeyEvent event,
    List<_TreeEntry> entries,
    List<String> collapsibleIds,
  ) {
    if (_renamingNodeId != null) return .ignored;

    final isDown = event is KeyDownEvent;
    if (!isDown && event is! KeyRepeatEvent) return .ignored;

    final key = event.logicalKey;
    if (isDown && HardwareKeyboard.instance.isControlPressed) {
      if (key == .arrowLeft) {
        if (collapsibleIds.isNotEmpty) {
          setState(() => _collapsedIds.addAll(collapsibleIds));
        }
        return .handled;
      }
      if (key == .arrowRight) {
        if (_collapsedIds.isNotEmpty) {
          setState(_collapsedIds.clear);
        }
        return .handled;
      }
    }

    if (entries.isEmpty) return .ignored;

    void selectEntry(_TreeEntry entry) {
      if (entry.isWidget) {
        widget.controller.selectWidget(entry.widgetItem!.id);
      } else {
        widget.controller.selectNode(entry.targetNodeId);
      }
    }

    final selIndex = entries.indexWhere(
      (e) => e.matchesSelection(widget.selectedNodeId, widget.selectedWidgetId),
    );
    final current = selIndex >= 0 ? entries[selIndex] : null;

    if (key == .arrowDown) {
      final next = selIndex < 0 ? 0 : (selIndex + 1).clamp(0, entries.length - 1);
      selectEntry(entries[next]);
      return .handled;
    }

    if (key == .arrowUp) {
      final prev = selIndex <= 0 ? 0 : selIndex - 1;
      selectEntry(entries[prev]);
      return .handled;
    }

    if (key == .arrowRight && current != null) {
      if (current.hasChildren && !current.isExpanded) {
        _toggleExpanded(current.targetNodeId);
      } else if (current.node case SplitContainer(:final children) when children.isNotEmpty) {
        widget.controller.selectNode(children.first.id);
      } else if (current.node case GroupContainer(:final items) when items.isNotEmpty) {
        widget.controller.selectWidget(items.first.id);
      }
      return .handled;
    }

    if (key == .arrowLeft && current != null) {
      if (current.isWidget) {
        widget.controller.selectNode(current.targetNodeId);
      } else if (current.hasChildren && current.isExpanded) {
        _toggleExpanded(current.targetNodeId);
      } else {
        final parent = LayoutOps.parentOf(widget.root, current.targetNodeId);
        if (parent != null) widget.controller.selectNode(parent.id);
      }
      return .handled;
    }

    if (isDown && !widget.isPreview && current != null) {
      if (key == .f2 && !current.isWidget) {
        _startRename(current.targetNodeId);
        return .handled;
      }
      if (key == .delete || key == .backspace) {
        if (current.isWidget) {
          widget.controller.removeWidget(current.widgetItem!.id);
          return .handled;
        }
        if (!current.isRoot) {
          widget.controller.removeNode(current.targetNodeId);
          return .handled;
        }
      }
    }

    return .ignored;
  }
}

/// Row descriptor for `_TreeViewSection`.
///
/// For container rows, [targetNodeId] is the node's ID and [parentSplitId] is its enclosing
/// [SplitContainer] (`null` for root). For widget rows, [targetNodeId] is the owning
/// [GroupContainer] ID and [parentSplitId] is `null`.
class const _TreeEntry({
  required final String targetNodeId,
  final String? parentSplitId,
  final int? indexInParent,
  final LayoutNode? node,
  final LayoutWidgetItem? widgetItem,
  final String? widgetLabel,
  required final int depth,
  final bool hasChildren = false,
  final bool isExpanded = false,
}) {
  String get key => widgetItem != null ? 'w_${widgetItem!.id}' : targetNodeId;
  bool get isWidget => widgetItem != null;
  bool get isRoot => depth == 0;

  bool matchesSelection(String selectedNodeId, String? selectedWidgetId) => isWidget
      ? widgetItem!.id == selectedWidgetId
      : (selectedWidgetId == null && targetNodeId == selectedNodeId);

  String get label => node != null ? node!.displayName : (widgetLabel ?? widgetItem!.type);

  String? get sizeTag =>
      node != null ? (isRoot ? 'root' : node!.size.shortLabel) : widgetItem?.size?.shortLabel;

  IconData get icon => node?.editorIcon ?? editorWidgetIcon;
}

enum _TreeDropEdge { before, inside, after }

typedef _TreeDropProposal = ({
  _TreeDropEdge edge,
  bool isWidget,
  String? badge,
  VoidCallback apply,
});

class const _TreeRow({
  super.key,
  required final _TreeEntry entry,
  required final LayoutEditController controller,
  required final bool isPreview,
  required final bool isSelected,
  required final bool isRenaming,
  final bool isLocked = false,
  final String? lockTooltip,
  required final VoidCallback onTap,
  required final void Function(String text, {required bool refocusTree}) onCommitRename,
  required final VoidCallback onCancelRename,
  required final VoidCallback? onToggleExpand,
  final VoidCallback? onRemoveWidget,
  final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  final ValueChanged<bool>? onRemovableDragChanged,
}) extends StatefulWidget {
  @override
  State<_TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<_TreeRow> {
  static const double _rowHeight = 26.0;
  static const double _indentStep = 14.0;

  bool _hovered = false;
  bool _isDragging = false;
  _TreeDropProposal? _activeDrop;

  @override
  void didUpdateWidget(_TreeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onRemoveWidget == null && _hovered) {
      _hovered = false;
    }
    if ((widget.isPreview || widget.isRenaming) && _activeDrop != null) {
      _activeDrop = null;
    }
  }

  @override
  void dispose() {
    if (_isDragging) {
      _isDragging = false;
      final onCursor = widget.onCursorOverrideChanged;
      final onRemovable = widget.onRemovableDragChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onCursor?.call(null);
        onRemovable?.call(false);
      });
    }
    super.dispose();
  }

  void _setDragActive(bool active, {required bool removable}) {
    if (_isDragging == active) return;
    _isDragging = active;
    widget.onCursorOverrideChanged?.call(active ? SystemMouseCursors.grabbing : null);
    if (removable || !active) {
      widget.onRemovableDragChanged?.call(active && removable);
    }
  }

  bool _canPotentiallyAccept(Object data) {
    if (widget.isPreview || widget.isRenaming) return false;
    final entry = widget.entry;
    return switch (data) {
      LayoutNodeDragPayload(:final nodeId) => !entry.isWidget && nodeId != entry.targetNodeId,
      LayoutWidgetDragPayload(:final sourceWidgetId) =>
        (entry.isWidget && sourceWidgetId != entry.widgetItem!.id) || entry.node is GroupContainer,
      _ => false,
    };
  }

  bool _isNoOpWidgetMove(LayoutWidgetDragPayload payload, String targetGroupId, int targetIndex) {
    final sourceId = payload.sourceWidgetId;
    if (sourceId == null) return false;
    final found = LayoutOps.findWidget(widget.controller.draft, sourceId);
    if (found == null || found.group.id != targetGroupId) return false;
    return targetIndex == found.index || targetIndex == found.index + 1;
  }

  _TreeDropProposal? _resolveDrop(Object data, Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height <= 0) return null;
    final frac = (box.globalToLocal(globalOffset).dy / box.size.height).clamp(0.0, 1.0);
    final entry = widget.entry;
    final controller = widget.controller;

    switch (data) {
      case LayoutNodeDragPayload(:final nodeId):
        final node = entry.node!;
        if (entry.isRoot) {
          return node is SplitContainer
              ? _splitProposal(
                  sourceId: nodeId,
                  targetSplitId: node.id,
                  targetIndex: node.children.length,
                  edge: .inside,
                  badge: 'INSIDE',
                )
              : null;
        }

        const edgeFraction = 0.30;
        final parentSplitId = entry.parentSplitId!;
        final index = entry.indexInParent!;
        if (frac < edgeFraction) {
          return _splitProposal(
            sourceId: nodeId,
            targetSplitId: parentSplitId,
            targetIndex: index,
            edge: .before,
          );
        }

        // Expanded splits render their first child directly below, so reserve the lower zone for
        // moving inside the split rather than drawing an after-line above its first child.
        final isExpandedSplit = node is SplitContainer && entry.hasChildren && entry.isExpanded;
        if (!isExpandedSplit && frac > 1.0 - edgeFraction) {
          return _splitProposal(
            sourceId: nodeId,
            targetSplitId: parentSplitId,
            targetIndex: index + 1,
            edge: .after,
          );
        }

        if (node is SplitContainer) {
          return _splitProposal(
            sourceId: nodeId,
            targetSplitId: node.id,
            targetIndex: node.children.length,
            edge: .inside,
            badge: 'INSIDE',
          );
        }

        if (!controller.canMoveNode(sourceId: nodeId, targetId: node.id, zone: .swap)) {
          return null;
        }
        return (
          edge: .inside,
          isWidget: false,
          badge: 'SWAP',
          apply: () => controller.moveNode(sourceId: nodeId, targetId: node.id, zone: .swap),
        );

      case LayoutWidgetDragPayload():
        if (entry.isWidget) {
          final edge = frac < 0.5 ? _TreeDropEdge.before : _TreeDropEdge.after;
          final targetIndex = edge == .before ? entry.indexInParent! : entry.indexInParent! + 1;
          if (_isNoOpWidgetMove(data, entry.targetNodeId, targetIndex)) return null;
          return (
            edge: edge,
            isWidget: true,
            badge: null,
            apply: () => controller.placeWidget(
              payload: data,
              targetGroupId: entry.targetNodeId,
              targetIndex: targetIndex,
            ),
          );
        }
        if (entry.node case final GroupContainer group) {
          final targetIndex = group.items.length;
          if (_isNoOpWidgetMove(data, group.id, targetIndex)) return null;
          return (
            edge: .inside,
            isWidget: true,
            badge: 'INTO',
            apply: () => controller.placeWidget(
              payload: data,
              targetGroupId: group.id,
              targetIndex: targetIndex,
            ),
          );
        }
        return null;

      default:
        return null;
    }
  }

  _TreeDropProposal? _splitProposal({
    required String sourceId,
    required String targetSplitId,
    required int targetIndex,
    required _TreeDropEdge edge,
    String? badge,
  }) {
    if (!widget.controller.canMoveNodeToSplit(
      sourceId: sourceId,
      targetSplitId: targetSplitId,
      targetIndex: targetIndex,
    )) {
      return null;
    }
    return (
      edge: edge,
      isWidget: false,
      badge: badge,
      apply: () => widget.controller.moveNodeToSplit(
        sourceId: sourceId,
        targetSplitId: targetSplitId,
        targetIndex: targetIndex,
      ),
    );
  }

  void _updateDropTarget(Object data, Offset globalOffset) {
    final next = _resolveDrop(data, globalOffset);
    final prev = _activeDrop;
    if (prev?.edge == next?.edge &&
        prev?.isWidget == next?.isWidget &&
        prev?.badge == next?.badge) {
      _activeDrop = next;
      return;
    }
    setState(() => _activeDrop = next);
  }

  Widget _wrapDraggable(Widget child) {
    final entry = widget.entry;
    if (widget.isPreview || widget.isRenaming) return child;

    if (entry.isWidget) {
      final item = entry.widgetItem!;
      final removable = widget.controller.canRemoveWidget(item.id);
      return LayoutDraggable<LayoutWidgetDragPayload>(
        data: LayoutWidgetDragPayload(widgetType: item.type, sourceWidgetId: item.id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () => _setDragActive(true, removable: removable),
        onDragCompleted: () => _setDragActive(false, removable: removable),
        onDraggableCanceled: (_, _) => _setDragActive(false, removable: removable),
        feedback: EditorWidgetDragFeedback(label: entry.label),
        childWhenDragging: Opacity(opacity: 0.35, child: child),
        child: child,
      );
    }

    if (entry.isRoot) return child;
    final removable = widget.controller.canRemoveNode(entry.targetNodeId);
    return LayoutDraggable<LayoutNodeDragPayload>(
      data: LayoutNodeDragPayload(nodeId: entry.targetNodeId),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => _setDragActive(true, removable: removable),
      onDragCompleted: () => _setDragActive(false, removable: removable),
      onDraggableCanceled: (_, _) => _setDragActive(false, removable: removable),
      feedback: ContainerDragFeedback(label: entry.label),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final entry = widget.entry;
    final isSelected = widget.isSelected;
    final isRenaming = widget.isRenaming;
    final drop = _activeDrop;
    final dropAccent = drop == null
        ? null
        : (drop.isWidget ? colorScheme.tertiary : colorScheme.primary);
    final isInsideDrop = drop?.edge == .inside;
    final showRemove = widget.onRemoveWidget != null && _hovered && drop == null;

    final iconColor = isSelected
        ? (entry.isWidget ? colorScheme.tertiary : colorScheme.primary)
        : entry.isWidget
        ? colorScheme.tertiary
        : colorScheme.onSurfaceVariant;
    final textColor = isSelected
        ? (entry.isWidget ? colorScheme.onTertiaryContainer : colorScheme.onPrimaryContainer)
        : entry.isWidget
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    final sizeColor = isSelected
        ? (entry.isWidget ? colorScheme.tertiary : colorScheme.primary).withValues(alpha: 0.9)
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.65);

    final row = Padding(
      padding: const .symmetric(horizontal: 6, vertical: 0.5),
      child: Material(
        color: isInsideDrop
            ? dropAccent!.withValues(alpha: 0.14)
            : isSelected
            ? (entry.isWidget ? colorScheme.tertiaryContainer : colorScheme.primaryContainer)
            : Colors.transparent,
        borderRadius: .circular(4),
        child: InkWell(
          borderRadius: .circular(4),
          mouseCursor: isRenaming ? SystemMouseCursors.text : SystemMouseCursors.click,
          hoverColor: isSelected
              ? Colors.transparent
              : colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          onHover: widget.onRemoveWidget == null
              ? null
              : (hovered) {
                  if (_hovered != hovered) setState(() => _hovered = hovered);
                },
          onTap: isRenaming ? null : widget.onTap,
          child: Container(
            height: _rowHeight,
            padding: .only(left: 4, right: showRemove ? 4 : 8),
            decoration: isInsideDrop
                ? BoxDecoration(
                    borderRadius: .circular(4),
                    border: .all(color: dropAccent!, width: 1.5),
                  )
                : null,
            child: Row(
              children: [
                for (var i = 0; i < entry.depth; i++)
                  SizedBox(
                    width: _indentStep,
                    height: _rowHeight,
                    child: Center(
                      child: Container(
                        width: 1,
                        color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 16,
                  height: 20,
                  child: entry.hasChildren
                      ? GestureDetector(
                          behavior: .opaque,
                          onTap: widget.onToggleExpand,
                          child: Center(
                            child: Icon(
                              entry.isExpanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                              size: 12,
                              color: isSelected
                                  ? colorScheme.onPrimaryContainer.withValues(alpha: 0.8)
                                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 2),
                Icon(entry.icon, size: 13, color: iconColor),
                const SizedBox(width: 6),
                Expanded(
                  child: isRenaming
                      ? _InlineRenameField(
                          initialValue: entry.label,
                          onCommit: widget.onCommitRename,
                          onCancel: widget.onCancelRename,
                        )
                      : Text(
                          entry.label,
                          overflow: .ellipsis,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(fontWeight: isSelected ? .w600 : .w400, color: textColor),
                        ),
                ),
                if (drop case _TreeDropProposal(:final badge?, :final isWidget)) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const .symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(color: dropAccent, borderRadius: .circular(3)),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontFamily: 'jetbrains_mono',
                        fontSize: 8.5,
                        fontWeight: .w600,
                        letterSpacing: 0.4,
                        color: isWidget ? colorScheme.onTertiary : colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ] else if (showRemove)
                  EditorIconButton(
                    icon: LucideIcons.x,
                    tooltip: 'Remove from layout',
                    iconSize: 12,
                    onPressed: widget.onRemoveWidget,
                  )
                else if (widget.isLocked)
                  Tooltip(
                    message: widget.lockTooltip ?? 'Required',
                    waitDuration: const Duration(milliseconds: 400),
                    child: Icon(
                      LucideIcons.lock,
                      size: 10.5,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                    ),
                  )
                else if (!isRenaming && entry.sizeTag != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    entry.sizeTag!,
                    style: TextStyle(
                      fontFamily: 'jetbrains_mono',
                      fontSize: 9.5,
                      fontWeight: .w500,
                      color: sizeColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final draggableRow = _wrapDraggable(row);

    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) {
        if (!_canPotentiallyAccept(details.data)) return false;
        _updateDropTarget(details.data, details.offset);
        return true;
      },
      onMove: (details) => _updateDropTarget(details.data, details.offset),
      onLeave: (_) {
        if (_activeDrop != null) setState(() => _activeDrop = null);
      },
      onAcceptWithDetails: (details) {
        final proposal = _resolveDrop(details.data, details.offset) ?? _activeDrop;
        if (_activeDrop != null) setState(() => _activeDrop = null);
        proposal?.apply();
      },
      builder: (context, _, _) {
        if (drop == null || drop.edge == .inside) return draggableRow;
        final leftInset = 10.0 + entry.depth * _indentStep;
        return Stack(
          clipBehavior: .none,
          children: [
            draggableRow,
            Positioned(
              left: leftInset,
              right: 8,
              top: drop.edge == .before ? -1.5 : null,
              bottom: drop.edge == .after ? -1.5 : null,
              height: 5,
              child: IgnorePointer(
                child: Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(color: dropAccent, shape: .circle),
                    ),
                    Expanded(child: Container(height: 2, color: dropAccent)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class const _InlineRenameField({
  required final String initialValue,
  required final void Function(String text, {required bool refocusTree}) onCommit,
  required final VoidCallback onCancel,
}) extends StatefulWidget {
  @override
  State<_InlineRenameField> createState() => _InlineRenameFieldState();
}

class _InlineRenameFieldState extends State<_InlineRenameField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _hadFocus = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue)
      ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initialValue.length);
    _focusNode = FocusNode(
      debugLabel: 'layout_tree_rename',
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == .escape) {
          if (!_done) {
            _done = true;
            widget.onCancel();
          }
          return .handled;
        }
        return .ignored;
      },
    )..addListener(_onFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_done) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _hadFocus = true;
    } else if (_hadFocus && !_done) {
      _done = true;
      widget.onCommit(_controller.text, refocusTree: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      onTapOutside: (_) => _focusNode.unfocus(),
      onSubmitted: (text) {
        if (!_done) {
          _done = true;
          widget.onCommit(text, refocusTree: true);
        }
      },
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: colorScheme.onSurface),
      cursorWidth: 1.2,
      cursorColor: colorScheme.primary,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const .symmetric(horizontal: 4, vertical: 3),
        filled: true,
        fillColor: colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: .circular(3),
          borderSide: BorderSide(color: colorScheme.primary),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: .circular(3),
          borderSide: BorderSide(color: colorScheme.primary),
        ),
      ),
    );
  }
}

// ====== Widgets ==================================================================================

class const _WidgetsSection({
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutEditController controller,
  required final String selectedNodeId,
  required final String? selectedWidgetId,
  required final ValueChanged<MouseCursor?>? onCursorOverrideChanged,
  required final bool isPreview,
}) extends StatelessWidget {
  Map<String, ({String groupId, String itemId})> _collectPlacements() {
    final placements = <String, ({String groupId, String itemId})>{};

    void visit(LayoutNode node) {
      switch (node) {
        case SplitContainer(:final children):
          for (final child in children) {
            visit(child);
          }
        case GroupContainer(:final items):
          for (final item in items) {
            placements.putIfAbsent(item.type, () => (groupId: node.id, itemId: item.id));
          }
      }
    }

    visit(root);
    return placements;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placements = _collectPlacements();
    final selectedGroup = switch (LayoutOps.findNode(root, selectedNodeId)) {
      final GroupContainer group => group,
      _ => null,
    };
    final widgets = zone.widgets;
    final placedCount = widgets.where((w) => placements.containsKey(w.type)).length;

    return DragTarget<LayoutWidgetDragPayload>(
      onWillAcceptWithDetails: (details) =>
          !isPreview &&
          details.data.sourceWidgetId != null &&
          controller.canRemoveWidget(details.data.sourceWidgetId!),
      onAcceptWithDetails: (details) {
        if (details.data.sourceWidgetId case final itemId?) {
          controller.removeWidget(itemId);
        }
      },
      builder: (context, _, _) {
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            EditorPanelHeader(
              title: 'WIDGETS',
              trailing: Text(
                '$placedCount/${widgets.length}',
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 10,
                  fontWeight: .w500,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const .fromLTRB(6, 0, 6, 8),
                itemCount: widgets.length,
                itemBuilder: (context, index) {
                  final descriptor = widgets[index];
                  final placement = placements[descriptor.type];
                  final canRemove =
                      placement != null && controller.canRemoveWidget(placement.itemId);
                  final isRequired = controller.isWidgetTypeRequired(descriptor.type);

                  return _WidgetRow(
                    descriptor: descriptor,
                    isPlaced: placement != null,
                    isRequired: isRequired,
                    requiredTooltip: 'Required in ${zone.label}',
                    isSelectedWidget: placement != null && placement.itemId == selectedWidgetId,
                    isSelectedGroup:
                        selectedWidgetId == null &&
                        placement != null &&
                        placement.groupId == selectedNodeId,
                    canDrag: !isPreview,
                    selectedGroupLabel: selectedGroup?.displayName,
                    onTap: placement != null
                        ? () => controller.selectWidget(placement.itemId)
                        : null,
                    onAdd: !isPreview && placement == null && selectedGroup != null
                        ? () => controller.placeWidget(
                            payload: LayoutWidgetDragPayload(widgetType: descriptor.type),
                            targetGroupId: selectedGroup.id,
                            targetIndex: selectedGroup.items.length,
                          )
                        : null,
                    onRemove: !isPreview && canRemove
                        ? () => controller.removeWidget(placement.itemId)
                        : null,
                    onDragActiveChanged: (active) =>
                        onCursorOverrideChanged?.call(active ? SystemMouseCursors.grabbing : null),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class const _WidgetRow({
  required final LayoutWidgetDescriptor descriptor,
  required final bool isPlaced,
  final bool isRequired = false,
  final String? requiredTooltip,
  required final bool isSelectedWidget,
  required final bool isSelectedGroup,
  required final bool canDrag,
  required final String? selectedGroupLabel,
  required final VoidCallback? onTap,
  required final VoidCallback? onAdd,
  required final VoidCallback? onRemove,
  required final ValueChanged<bool> onDragActiveChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = isPlaced
        ? colorScheme.tertiary
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    final labelColor = isSelectedWidget
        ? colorScheme.onTertiaryContainer
        : isPlaced
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.85);

    final row = Padding(
      padding: const .symmetric(vertical: 1),
      child: Material(
        color: isSelectedWidget
            ? colorScheme.tertiaryContainer.withValues(alpha: 0.70)
            : isSelectedGroup
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent,
        borderRadius: .circular(4),
        child: InkWell(
          borderRadius: .circular(4),
          mouseCursor: canDrag
              ? SystemMouseCursors.grab
              : (onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic),
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          onTap: onTap,
          child: Container(
            height: 26,
            padding: const .only(left: 6, right: 4),
            child: Row(
              children: [
                Icon(
                  LucideIcons.gripVertical,
                  size: 11.5,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: canDrag ? 0.5 : 0.2),
                ),
                const SizedBox(width: 4),
                Icon(editorWidgetIcon, size: 13, color: iconColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    descriptor.label,
                    overflow: .ellipsis,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontWeight: isPlaced ? .w500 : .w400, color: labelColor),
                  ),
                ),
                if (isPlaced && onRemove != null)
                  EditorIconButton(
                    icon: LucideIcons.x,
                    tooltip: 'Remove from layout',
                    iconSize: 12,
                    onPressed: onRemove,
                  )
                else if (isPlaced && isRequired)
                  Tooltip(
                    message: requiredTooltip ?? 'Required',
                    waitDuration: const Duration(milliseconds: 400),
                    child: Padding(
                      padding: const .only(right: 4),
                      child: Icon(
                        LucideIcons.lock,
                        size: 11,
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                else if (isPlaced)
                  Padding(
                    padding: const .only(right: 4),
                    child: Icon(
                      LucideIcons.check,
                      size: 11.5,
                      color: colorScheme.tertiary.withValues(alpha: 0.7),
                    ),
                  )
                else if (canDrag)
                  EditorIconButton(
                    icon: LucideIcons.plus,
                    tooltip: selectedGroupLabel != null
                        ? 'Add to $selectedGroupLabel'
                        : 'Select a group or drag onto canvas',
                    iconSize: 12,
                    onPressed: onAdd,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!canDrag) return row;

    return LayoutDraggable<LayoutWidgetDragPayload>(
      data: LayoutWidgetDragPayload(widgetType: descriptor.type),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => onDragActiveChanged(true),
      onDragCompleted: () => onDragActiveChanged(false),
      onDraggableCanceled: (_, _) => onDragActiveChanged(false),
      feedback: EditorWidgetDragFeedback(label: descriptor.label),
      childWhenDragging: Opacity(opacity: 0.35, child: row),
      child: row,
    );
  }
}
