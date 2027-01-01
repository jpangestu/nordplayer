import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';

// ====== Tree Panel ===============================================================================

/// Hierarchical tree view of the active layout zone with keyboard navigation, inline renaming,
/// and drag-and-drop container/widget reordering.
class const EditorTreePanel({super.key, required final bool isActive}) extends StatefulWidget {
  @override
  State<EditorTreePanel> createState() => _EditorTreePanelState();
}

class _EditorTreePanelState extends State<EditorTreePanel> {
  final Set<String> _collapsedIds = {};
  final FocusNode _treeFocusNode = FocusNode(debugLabel: 'layout_tree_view');

  LayoutZone? _lastZone;
  String? _lastSelectedNodeId;
  String? _lastSelectedWidgetId;
  String? _renamingNodeId;
  String? _lastTapNodeId;
  DateTime? _lastTapTime;

  @override
  void didUpdateWidget(EditorTreePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      _renamingNodeId = null;
      if (_treeFocusNode.hasFocus) _treeFocusNode.unfocus();
    }
  }

  @override
  void dispose() {
    _treeFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = LayoutEditorScope.of(context);
    final controller = editor.activeController;

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final root = editState.draft;
        final selectedNodeId = editState.selectedNode.id;
        final selectedWidgetId = editState.selectedWidget?.item.id;
        _syncSelectionState(
          editor: editor,
          root: root,
          selectedNodeId: selectedNodeId,
          selectedWidgetId: selectedWidgetId,
        );

        final (:entries, :collapsibleIds) = _collectTree(root, editor.activeZone);

        return Column(
          crossAxisAlignment: .stretch,
          children: [
            const EditorPanelHeader(title: 'TREE VIEW'),
            Expanded(
              child: Focus(
                focusNode: _treeFocusNode,
                onKeyEvent: (node, event) => _handleKeyEvent(
                  node,
                  event,
                  editor: editor,
                  root: root,
                  selectedNodeId: selectedNodeId,
                  selectedWidgetId: selectedWidgetId,
                  entries: entries,
                  collapsibleIds: collapsibleIds,
                ),
                child: ListView.builder(
                  padding: const .only(bottom: 6),
                  itemCount: entries.length,
                  itemBuilder: (context, index) => _buildRow(
                    editor: editor,
                    entry: entries[index],
                    selectedNodeId: selectedNodeId,
                    selectedWidgetId: selectedWidgetId,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRow({
    required LayoutEditorController editor,
    required TreeEntry entry,
    required String selectedNodeId,
    required String? selectedWidgetId,
  }) {
    final controller = editor.activeController;
    final isSelected = entry.matchesSelection(selectedNodeId, selectedWidgetId);
    final isRenaming = entry is ContainerTreeEntry && _renamingNodeId == entry.targetNodeId;
    final canRemoveWidget = entry is WidgetTreeEntry && controller.canRemoveWidget(entry.item.id);
    final isLockedWidget =
        entry is WidgetTreeEntry &&
        !canRemoveWidget &&
        controller.isWidgetTypeRequired(entry.item.type);

    return _TreeRow(
      key: ValueKey(entry.key),
      entry: entry,
      isPreview: editor.isPreview,
      isSelected: isSelected,
      isRenaming: isRenaming,
      isLocked: isLockedWidget,
      lockTooltip: isLockedWidget ? 'Required in ${editor.activeZone.label}' : null,
      onTap: () => _handleRowTap(
        editor: editor,
        entry: entry,
        selectedNodeId: selectedNodeId,
        selectedWidgetId: selectedWidgetId,
      ),
      onCommitRename: (text, {required refocusTree}) =>
          _commitRename(controller, entry.targetNodeId, text, refocusTree: refocusTree),
      onCancelRename: _cancelRename,
      onToggleExpand: switch (entry) {
        ContainerTreeEntry(:final hasChildren) when hasChildren => () => _toggleExpanded(
          entry.targetNodeId,
        ),
        _ => null,
      },
      onRemoveWidget: (!editor.isPreview && canRemoveWidget)
          ? () => controller.removeWidget(entry.item.id)
          : null,
    );
  }

  void _syncSelectionState({
    required LayoutEditorController editor,
    required LayoutNode root,
    required String selectedNodeId,
    required String? selectedWidgetId,
  }) {
    final zoneChanged = _lastZone != editor.activeZone;
    final selectionChanged =
        zoneChanged ||
        selectedNodeId != _lastSelectedNodeId ||
        selectedWidgetId != _lastSelectedWidgetId;
    _lastZone = editor.activeZone;
    _lastSelectedNodeId = selectedNodeId;
    _lastSelectedWidgetId = selectedWidgetId;

    if (zoneChanged) {
      _renamingNodeId = null;
    }
    if (selectionChanged) {
      final path = LayoutOps.pathTo(root, selectedNodeId);
      final expandEnd = selectedWidgetId != null ? path.length : path.length - 1;
      for (var i = 0; i < expandEnd; i++) {
        _collapsedIds.remove(path[i].id);
      }
    }
    if (_renamingNodeId != null &&
        (editor.isPreview || LayoutOps.findNode(root, _renamingNodeId!) == null)) {
      _renamingNodeId = null;
    }
  }

  void _handleRowTap({
    required LayoutEditorController editor,
    required TreeEntry entry,
    required String selectedNodeId,
    required String? selectedWidgetId,
  }) {
    final now = DateTime.now();
    final isDoubleTap =
        !editor.isPreview &&
        entry is ContainerTreeEntry &&
        selectedWidgetId == null &&
        selectedNodeId == entry.targetNodeId &&
        _lastTapNodeId == entry.targetNodeId &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= kDoubleTapTimeout;

    if (isDoubleTap) {
      _lastTapNodeId = null;
      _lastTapTime = null;
      _startRename(editor, entry.targetNodeId);
      return;
    }

    _lastTapNodeId = entry is ContainerTreeEntry ? entry.targetNodeId : null;
    _lastTapTime = entry is ContainerTreeEntry ? now : null;
    _treeFocusNode.requestFocus();
    switch (entry) {
      case WidgetTreeEntry(:final item):
        editor.activeController.selectWidget(item.id);
      case ContainerTreeEntry(:final targetNodeId):
        editor.activeController.selectNode(targetNodeId);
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

  void _startRename(LayoutEditorController editor, String nodeId) {
    if (!editor.isPreview) setState(() => _renamingNodeId = nodeId);
  }

  void _commitRename(
    LayoutEditController controller,
    String nodeId,
    String text, {
    required bool refocusTree,
  }) {
    if (_renamingNodeId != nodeId) return;
    setState(() => _renamingNodeId = null);
    controller.renameNode(nodeId, text);
    if (refocusTree && mounted) _treeFocusNode.requestFocus();
  }

  void _cancelRename() {
    if (_renamingNodeId == null) return;
    setState(() => _renamingNodeId = null);
    if (mounted) _treeFocusNode.requestFocus();
  }

  ({List<TreeEntry> entries, List<String> collapsibleIds}) _collectTree(
    LayoutNode root,
    LayoutZone zone,
  ) {
    final entries = <TreeEntry>[];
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
          ContainerTreeEntry(
            targetNodeId: node.id,
            depth: depth,
            node: node,
            parentSplitId: parentSplitId,
            indexInParent: indexInParent,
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
                WidgetTreeEntry(
                  targetNodeId: node.id,
                  depth: depth + 1,
                  item: item,
                  widgetLabel: zone.labelForWidget(item.type),
                  indexInParent: i,
                ),
              );
            }
          }
      }
    }

    visit(root, 0, visible: true);
    final collapsibleIds = nonRootCollapsible.isNotEmpty
        ? nonRootCollapsible
        : (rootCollapsible ? [root.id] : const <String>[]);
    return (entries: entries, collapsibleIds: collapsibleIds);
  }

  KeyEventResult _handleKeyEvent(
    FocusNode _,
    KeyEvent event, {
    required LayoutEditorController editor,
    required LayoutNode root,
    required String selectedNodeId,
    required String? selectedWidgetId,
    required List<TreeEntry> entries,
    required List<String> collapsibleIds,
  }) {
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

    final controller = editor.activeController;
    void selectEntry(TreeEntry entry) {
      switch (entry) {
        case WidgetTreeEntry(:final item):
          controller.selectWidget(item.id);
        case ContainerTreeEntry(:final targetNodeId):
          controller.selectNode(targetNodeId);
      }
    }

    final selIndex = entries.indexWhere(
      (e) => e.matchesSelection(selectedNodeId, selectedWidgetId),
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

    if (key == .arrowRight && current is ContainerTreeEntry) {
      if (current.hasChildren && !current.isExpanded) {
        _toggleExpanded(current.targetNodeId);
      } else if (current.node case SplitContainer(:final children) when children.isNotEmpty) {
        controller.selectNode(children.first.id);
      } else if (current.node case GroupContainer(:final items) when items.isNotEmpty) {
        controller.selectWidget(items.first.id);
      }
      return .handled;
    }

    if (key == .arrowLeft && current != null) {
      switch (current) {
        case WidgetTreeEntry(:final targetNodeId):
          controller.selectNode(targetNodeId);
        case ContainerTreeEntry(:final targetNodeId, :final hasChildren, :final isExpanded):
          if (hasChildren && isExpanded) {
            _toggleExpanded(targetNodeId);
          } else {
            final parent = LayoutOps.parentOf(root, targetNodeId);
            if (parent != null) controller.selectNode(parent.id);
          }
      }
      return .handled;
    }

    if (isDown && !editor.isPreview && current != null) {
      if (key == .f2 && current is ContainerTreeEntry) {
        _startRename(editor, current.targetNodeId);
        return .handled;
      }
      if (key == .delete || key == .backspace) {
        switch (current) {
          case WidgetTreeEntry(:final item):
            controller.removeWidget(item.id);
            return .handled;
          case ContainerTreeEntry(:final targetNodeId, :final isRoot) when !isRoot:
            controller.removeNode(targetNodeId);
            return .handled;
          case ContainerTreeEntry():
            break;
        }
      }
    }

    return .ignored;
  }
}

// ====== Tree Row & Inline Rename =================================================================

class const _TreeRow({
  super.key,
  required final TreeEntry entry,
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
}) extends StatefulWidget {
  @override
  State<_TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<_TreeRow> {
  static const double _rowHeight = 26.0;
  static const double _indentStep = 14.0;

  LayoutEditorController? _editor;
  bool _hovered = false;
  bool _isDragging = false;
  TreeDropProposal? _activeDrop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _editor = LayoutEditorScope.read(context);
  }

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
      final editor = _editor;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        editor?.setCursorOverride(null);
        editor?.setDraggingRemovable(false);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor ?? LayoutEditorScope.read(context);
    final colorScheme = Theme.of(context).colorScheme;
    final entry = widget.entry;
    final isWidget = entry is WidgetTreeEntry;
    final isSelected = widget.isSelected;
    final isRenaming = widget.isRenaming;
    final drop = _activeDrop;
    final dropAccent = drop == null
        ? null
        : (drop.isWidget ? colorScheme.tertiary : colorScheme.primary);
    final isInsideDrop = drop?.edge == .inside;
    final showRemove = widget.onRemoveWidget != null && _hovered && drop == null;

    final iconColor = isSelected
        ? (isWidget ? colorScheme.tertiary : colorScheme.primary)
        : isWidget
        ? colorScheme.tertiary
        : colorScheme.onSurfaceVariant;
    final textColor = isSelected
        ? (isWidget ? colorScheme.onTertiaryContainer : colorScheme.onPrimaryContainer)
        : isWidget
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    final sizeColor = isSelected
        ? (isWidget ? colorScheme.tertiary : colorScheme.primary).withValues(alpha: 0.9)
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.65);

    final row = Padding(
      padding: const .symmetric(horizontal: 6, vertical: 0.5),
      child: Material(
        color: isInsideDrop
            ? dropAccent!.withValues(alpha: 0.14)
            : isSelected
            ? (isWidget ? colorScheme.tertiaryContainer : colorScheme.primaryContainer)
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
                _buildExpandChevron(colorScheme, isSelected: isSelected),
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
                ...?_buildTrailingAccessory(
                  colorScheme,
                  drop: drop,
                  dropAccent: dropAccent,
                  showRemove: showRemove,
                  sizeColor: sizeColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final draggableRow = _wrapDraggable(editor, row);

    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) {
        if (!_canPotentiallyAccept(details.data)) return false;
        _updateDropTarget(editor.activeController, details.data, details.offset);
        return true;
      },
      onMove: (details) => _updateDropTarget(editor.activeController, details.data, details.offset),
      onLeave: (_) {
        if (_activeDrop != null) setState(() => _activeDrop = null);
      },
      onAcceptWithDetails: (details) {
        final proposal =
            _resolveDropAt(editor.activeController, details.data, details.offset) ?? _activeDrop;
        if (_activeDrop != null) setState(() => _activeDrop = null);
        proposal?.apply();
      },
      builder: (context, _, _) {
        if (drop == null || drop.edge == .inside) return draggableRow;
        return Stack(
          clipBehavior: .none,
          children: [draggableRow, _buildDropLineOverlay(drop.edge, dropAccent!)],
        );
      },
    );
  }

  Widget _buildExpandChevron(ColorScheme colorScheme, {required bool isSelected}) {
    final container = switch (widget.entry) {
      final ContainerTreeEntry c when c.hasChildren => c,
      _ => null,
    };
    return SizedBox(
      width: 16,
      height: 20,
      child: container != null
          ? GestureDetector(
              behavior: .opaque,
              onTap: widget.onToggleExpand,
              child: Center(
                child: Icon(
                  container.isExpanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                  size: 12,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer.withValues(alpha: 0.8)
                      : colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                ),
              ),
            )
          : null,
    );
  }

  List<Widget>? _buildTrailingAccessory(
    ColorScheme colorScheme, {
    required TreeDropProposal? drop,
    required Color? dropAccent,
    required bool showRemove,
    required Color sizeColor,
  }) {
    if (drop case TreeDropProposal(:final badge?, :final isWidget)) {
      return [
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
      ];
    }
    if (showRemove) {
      return [
        EditorIconButton(
          icon: LucideIcons.x,
          tooltip: 'Remove from layout',
          iconSize: 12,
          onPressed: widget.onRemoveWidget,
        ),
      ];
    }
    if (widget.isLocked) {
      return [
        Tooltip(
          message: widget.lockTooltip ?? 'Required',
          waitDuration: const Duration(milliseconds: 400),
          child: Icon(
            LucideIcons.lock,
            size: 10.5,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
          ),
        ),
      ];
    }
    if (!widget.isRenaming && widget.entry.sizeTag != null) {
      return [
        const SizedBox(width: 6),
        Text(
          widget.entry.sizeTag!,
          style: TextStyle(
            fontFamily: 'jetbrains_mono',
            fontSize: 9.5,
            fontWeight: .w500,
            color: sizeColor,
          ),
        ),
      ];
    }
    return null;
  }

  Widget _buildDropLineOverlay(TreeDropEdge edge, Color accent) {
    return Positioned(
      left: 10.0 + widget.entry.depth * _indentStep,
      right: 8,
      top: edge == .before ? -1.5 : null,
      bottom: edge == .after ? -1.5 : null,
      height: 5,
      child: IgnorePointer(
        child: Row(
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: accent, shape: .circle),
            ),
            Expanded(child: Container(height: 2, color: accent)),
          ],
        ),
      ),
    );
  }

  void _setDragActive(LayoutEditorController editor, bool active, {required bool removable}) {
    if (_isDragging == active) return;
    _isDragging = active;
    editor.setCursorOverride(active ? SystemMouseCursors.grabbing : null);
    if (removable || !active) {
      editor.setDraggingRemovable(active && removable);
    }
  }

  bool _canPotentiallyAccept(Object data) {
    if (widget.isPreview || widget.isRenaming) return false;
    return switch ((widget.entry, data)) {
      (ContainerTreeEntry(:final targetNodeId), LayoutNodeDragPayload(:final nodeId)) =>
        nodeId != targetNodeId,
      (WidgetTreeEntry(:final item), LayoutWidgetDragPayload(:final sourceWidgetId)) =>
        sourceWidgetId != item.id,
      (ContainerTreeEntry(node: GroupContainer()), LayoutWidgetDragPayload()) => true,
      _ => false,
    };
  }

  TreeDropProposal? _resolveDropAt(
    LayoutEditController controller,
    Object data,
    Offset globalOffset,
  ) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height <= 0) return null;
    final frac = (box.globalToLocal(globalOffset).dy / box.size.height).clamp(0.0, 1.0);
    return resolveTreeDrop(
      controller: controller,
      target: widget.entry,
      dragData: data,
      verticalFraction: frac,
    );
  }

  void _updateDropTarget(LayoutEditController controller, Object data, Offset globalOffset) {
    final next = _resolveDropAt(controller, data, globalOffset);
    final prev = _activeDrop;
    if (prev?.edge == next?.edge &&
        prev?.isWidget == next?.isWidget &&
        prev?.badge == next?.badge) {
      _activeDrop = next;
      return;
    }
    setState(() => _activeDrop = next);
  }

  Widget _wrapDraggable(LayoutEditorController editor, Widget child) {
    if (widget.isPreview || widget.isRenaming) return child;
    final controller = editor.activeController;

    switch (widget.entry) {
      case WidgetTreeEntry(:final item, :final label):
        final removable = controller.canRemoveWidget(item.id);
        return LayoutDraggable<LayoutWidgetDragPayload>(
          data: LayoutWidgetDragPayload(widgetType: item.type, sourceWidgetId: item.id),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () => _setDragActive(editor, true, removable: removable),
          onDragCompleted: () => _setDragActive(editor, false, removable: removable),
          onDraggableCanceled: (_, _) => _setDragActive(editor, false, removable: removable),
          feedback: EditorWidgetDragFeedback(label: label),
          childWhenDragging: Opacity(opacity: 0.35, child: child),
          child: child,
        );
      case ContainerTreeEntry(:final targetNodeId, :final label, :final isRoot):
        if (isRoot) return child;
        final removable = controller.canRemoveNode(targetNodeId);
        return LayoutDraggable<LayoutNodeDragPayload>(
          data: LayoutNodeDragPayload(nodeId: targetNodeId),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () => _setDragActive(editor, true, removable: removable),
          onDragCompleted: () => _setDragActive(editor, false, removable: removable),
          onDraggableCanceled: (_, _) => _setDragActive(editor, false, removable: removable),
          feedback: ContainerDragFeedback(label: label),
          childWhenDragging: Opacity(opacity: 0.35, child: child),
          child: child,
        );
    }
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

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _hadFocus = true;
    } else if (_hadFocus && !_done) {
      _done = true;
      widget.onCommit(_controller.text, refocusTree: false);
    }
  }
}

// ====== Tree Models & Drop Resolution ============================================================

/// Row descriptor for [EditorTreePanel].
sealed class const TreeEntry({required final String targetNodeId, required final int depth}) {
  String get key;
  String get label;
  String? get sizeTag;
  IconData get icon;

  bool matchesSelection(String selectedNodeId, String? selectedWidgetId);
}

/// Tree row representing a container ([SplitContainer] or [GroupContainer]).
final class const ContainerTreeEntry({
  required super.targetNodeId,
  required super.depth,
  required final LayoutNode node,
  final String? parentSplitId,
  final int? indexInParent,
  required final bool hasChildren,
  required final bool isExpanded,
}) extends TreeEntry {
  bool get isRoot => depth == 0;

  @override
  String get key => targetNodeId;

  @override
  String get label => node.displayName;

  @override
  String get sizeTag => isRoot ? 'root' : node.size.shortLabel;

  @override
  IconData get icon => node.editorIcon;

  @override
  bool matchesSelection(String selectedNodeId, String? selectedWidgetId) =>
      selectedWidgetId == null && targetNodeId == selectedNodeId;
}

/// Tree row representing a [LayoutWidgetItem] inside its owning [GroupContainer].
final class const WidgetTreeEntry({
  required super.targetNodeId,
  required super.depth,
  required final LayoutWidgetItem item,
  required final String widgetLabel,
  required final int indexInParent,
}) extends TreeEntry {
  @override
  String get key => 'w_${item.id}';

  @override
  String get label => widgetLabel;

  @override
  String? get sizeTag => item.size?.shortLabel;

  @override
  IconData get icon => editorWidgetIcon;

  @override
  bool matchesSelection(String selectedNodeId, String? selectedWidgetId) =>
      item.id == selectedWidgetId;
}

enum TreeDropEdge { before, inside, after }

typedef TreeDropProposal = ({TreeDropEdge edge, bool isWidget, String? badge, VoidCallback apply});

/// Resolves the drop edge, visual badge, and mutation when hovering [dragData] over [target] at
/// normalized vertical position [verticalFraction] (`0.0` top .. `1.0` bottom).
TreeDropProposal? resolveTreeDrop({
  required LayoutEditController controller,
  required TreeEntry target,
  required Object dragData,
  required double verticalFraction,
}) {
  final frac = verticalFraction.clamp(0.0, 1.0);

  switch (dragData) {
    case LayoutNodeDragPayload(:final nodeId):
      if (target is! ContainerTreeEntry || nodeId == target.targetNodeId) return null;
      final node = target.node;
      if (target.isRoot) {
        return node is SplitContainer
            ? _splitProposal(
                controller,
                sourceId: nodeId,
                targetSplitId: node.id,
                targetIndex: node.children.length,
                edge: .inside,
                badge: 'INSIDE',
              )
            : null;
      }

      const edgeFraction = 0.30;
      final parentSplitId = target.parentSplitId;
      final index = target.indexInParent;
      if (parentSplitId == null || index == null) return null;

      if (frac < edgeFraction) {
        return _splitProposal(
          controller,
          sourceId: nodeId,
          targetSplitId: parentSplitId,
          targetIndex: index,
          edge: .before,
        );
      }

      // Expanded splits render their first child directly below, so reserve the lower zone for
      // moving inside the split rather than drawing an after-line above its first child.
      final isExpandedSplit = node is SplitContainer && target.hasChildren && target.isExpanded;
      if (!isExpandedSplit && frac > 1.0 - edgeFraction) {
        return _splitProposal(
          controller,
          sourceId: nodeId,
          targetSplitId: parentSplitId,
          targetIndex: index + 1,
          edge: .after,
        );
      }

      if (node is SplitContainer) {
        return _splitProposal(
          controller,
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
      switch (target) {
        case WidgetTreeEntry(:final item, :final targetNodeId, :final indexInParent):
          if (dragData.sourceWidgetId == item.id) return null;
          final TreeDropEdge edge = frac < 0.5 ? .before : .after;
          final targetIndex = edge == .before ? indexInParent : indexInParent + 1;
          if (_isNoOpWidgetMove(controller.draft, dragData, targetNodeId, targetIndex)) return null;
          return (
            edge: edge,
            isWidget: true,
            badge: null,
            apply: () => controller.placeWidget(
              payload: dragData,
              targetGroupId: targetNodeId,
              targetIndex: targetIndex,
            ),
          );
        case ContainerTreeEntry(node: final GroupContainer group):
          final targetIndex = group.items.length;
          if (_isNoOpWidgetMove(controller.draft, dragData, group.id, targetIndex)) return null;
          return (
            edge: .inside,
            isWidget: true,
            badge: 'INTO',
            apply: () => controller.placeWidget(
              payload: dragData,
              targetGroupId: group.id,
              targetIndex: targetIndex,
            ),
          );
        case ContainerTreeEntry():
          return null;
      }

    default:
      return null;
  }
}

TreeDropProposal? _splitProposal(
  LayoutEditController controller, {
  required String sourceId,
  required String targetSplitId,
  required int targetIndex,
  required TreeDropEdge edge,
  String? badge,
}) {
  if (!controller.canMoveNodeToSplit(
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
    apply: () => controller.moveNodeToSplit(
      sourceId: sourceId,
      targetSplitId: targetSplitId,
      targetIndex: targetIndex,
    ),
  );
}

bool _isNoOpWidgetMove(
  LayoutNode draft,
  LayoutWidgetDragPayload payload,
  String targetGroupId,
  int targetIndex,
) {
  final sourceId = payload.sourceWidgetId;
  if (sourceId == null) return false;
  final found = LayoutOps.findWidget(draft, sourceId);
  if (found == null || found.group.id != targetGroupId) return false;
  return targetIndex == found.index || targetIndex == found.index + 1;
}
