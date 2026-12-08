import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

class const EditorLeftBar({
  super.key,
  required final LayoutNode root,
  required final LayoutEditController controller,
  required final String? selectedNodeId,
  final bool isPreview = false,
}) extends StatefulWidget {
  @override
  State<EditorLeftBar> createState() => _EditorLeftBarState();
}

class _EditorLeftBarState extends State<EditorLeftBar> {
  final Set<String> _collapsedIds = {};
  final FocusNode _treeFocusNode = FocusNode(debugLabel: 'layout_tree_view');

  String? _renamingNodeId;
  String? _lastTapNodeId;
  DateTime? _lastTapTime;

  @override
  void didUpdateWidget(EditorLeftBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedNodeId != oldWidget.selectedNodeId && widget.selectedNodeId != null) {
      final path = LayoutOps.pathTo(widget.root, widget.selectedNodeId!);
      for (var i = 0; i < path.length - 1; i++) {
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
    final colorScheme = Theme.of(context).colorScheme;
    final (:entries, :collapsibleIds) = _collectTree();

    return ColoredBox(
      color: colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            child: Text(
              'TREE VIEW',
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
          ),
          Expanded(
            child: Focus(
              focusNode: _treeFocusNode,
              onKeyEvent: (node, event) => _handleKeyEvent(node, event, entries, collapsibleIds),
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 6),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final isSelected = !entry.isWidget && entry.targetNodeId == widget.selectedNodeId;
                  final isRenaming = !entry.isWidget && _renamingNodeId == entry.targetNodeId;
                  return _TreeRow(
                    key: ValueKey(entry.key),
                    entry: entry,
                    isSelected: isSelected,
                    isRenaming: isRenaming,
                    onTap: () => _handleRowTap(entry),
                    onCommitRename: (text, {required refocusTree}) =>
                        _commitRename(entry.targetNodeId, text, refocusTree: refocusTree),
                    onCancelRename: _cancelRename,
                    onToggleExpand: entry.hasChildren
                        ? () => _toggleExpanded(entry.targetNodeId)
                        : null,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _handleRowTap(_TreeEntry entry) {
    final now = DateTime.now();
    final isDoubleTap =
        !widget.isPreview &&
        !entry.isWidget &&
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
    widget.controller.select(entry.targetNodeId);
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
    final trimmed = text.trim();
    final node = LayoutOps.findNode(widget.root, nodeId);
    final nextName = (trimmed.isEmpty || (node != null && trimmed == node.defaultLabel))
        ? null
        : trimmed;

    setState(() => _renamingNodeId = null);
    widget.controller.renameNode(nodeId, nextName);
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

    void visit(LayoutNode node, int depth, {required bool visible}) {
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
          for (final child in children) {
            visit(child, depth + 1, visible: childrenVisible);
          }
        case GroupContainer(:final items):
          if (childrenVisible) {
            for (final item in items) {
              entries.add(_TreeEntry(targetNodeId: node.id, widgetItem: item, depth: depth + 1));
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
    if (_renamingNodeId != null) return KeyEventResult.ignored;

    final isDown = event is KeyDownEvent;
    if (!isDown && event is! KeyRepeatEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (isDown && HardwareKeyboard.instance.isControlPressed) {
      if (key == LogicalKeyboardKey.arrowLeft) {
        if (collapsibleIds.isNotEmpty) {
          setState(() => _collapsedIds.addAll(collapsibleIds));
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        if (_collapsedIds.isNotEmpty) {
          setState(_collapsedIds.clear);
        }
        return KeyEventResult.handled;
      }
    }

    final containers = entries.where((e) => !e.isWidget).toList();
    if (containers.isEmpty) return KeyEventResult.ignored;

    final selIndex = containers.indexWhere((e) => e.targetNodeId == widget.selectedNodeId);
    final current = selIndex >= 0 ? containers[selIndex] : null;

    if (key == LogicalKeyboardKey.arrowDown) {
      final next = selIndex < 0 ? 0 : (selIndex + 1).clamp(0, containers.length - 1);
      widget.controller.select(containers[next].targetNodeId);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      final prev = selIndex <= 0 ? 0 : selIndex - 1;
      widget.controller.select(containers[prev].targetNodeId);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowRight && current != null) {
      if (current.hasChildren && !current.isExpanded) {
        _toggleExpanded(current.targetNodeId);
      } else if (current.node case SplitContainer(:final children) when children.isNotEmpty) {
        widget.controller.select(children.first.id);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowLeft && current != null) {
      if (current.hasChildren && current.isExpanded) {
        _toggleExpanded(current.targetNodeId);
      } else {
        final parent = LayoutOps.parentOf(widget.root, current.targetNodeId);
        if (parent != null) widget.controller.select(parent.id);
      }
      return KeyEventResult.handled;
    }

    if (isDown && !widget.isPreview && current != null) {
      if (key == LogicalKeyboardKey.f2) {
        _startRename(current.targetNodeId);
        return KeyEventResult.handled;
      }
      if ((key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) &&
          !current.isRoot) {
        widget.controller.removeNode(current.targetNodeId);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }
}

class const _TreeEntry({
  required final String targetNodeId,
  final LayoutNode? node,
  final LayoutWidgetItem? widgetItem,
  required final int depth,
  final bool hasChildren = false,
  final bool isExpanded = false,
}) {
  String get key => widgetItem != null ? 'w_${widgetItem!.id}' : targetNodeId;
  bool get isWidget => widgetItem != null;
  bool get isRoot => depth == 0;

  String get label => node != null
      ? node!.displayName
      : (ShellPanelType.tryFromName(widgetItem!.type)?.label ?? widgetItem!.type);

  String? get sizeTag => node == null ? null : (isRoot ? 'root' : node!.size.shortLabel);

  IconData get icon => switch (node) {
    SplitContainer(:final axis) =>
      axis == LayoutAxis.horizontal ? LucideIcons.columns2 : LucideIcons.rows2,
    GroupContainer(:final axis) =>
      axis == LayoutAxis.horizontal
          ? LucideIcons.rectangleHorizontal
          : LucideIcons.rectangleVertical,
    null => LucideIcons.layoutGrid,
  };
}

class const _TreeRow({
  super.key,
  required final _TreeEntry entry,
  required final bool isSelected,
  required final bool isRenaming,
  required final VoidCallback onTap,
  required final void Function(String text, {required bool refocusTree}) onCommitRename,
  required final VoidCallback onCancelRename,
  required final VoidCallback? onToggleExpand,
}) extends StatelessWidget {
  static const double _rowHeight = 26.0;
  static const double _indentStep = 14.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = isSelected
        ? colorScheme.primary
        : entry.isWidget
        ? colorScheme.tertiary
        : colorScheme.onSurfaceVariant;
    final textColor = isSelected
        ? colorScheme.onPrimaryContainer
        : entry.isWidget
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    final sizeColor = isSelected
        ? colorScheme.primary.withValues(alpha: 0.9)
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.65);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0.5),
      child: Material(
        color: isSelected ? colorScheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          mouseCursor: isRenaming ? SystemMouseCursors.text : SystemMouseCursors.click,
          hoverColor: isSelected
              ? Colors.transparent
              : colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          onTap: isRenaming ? null : onTap,
          child: Container(
            height: _rowHeight,
            padding: const EdgeInsets.only(left: 4, right: 8),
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
                          behavior: HitTestBehavior.opaque,
                          onTap: onToggleExpand,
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
                          onCommit: onCommitRename,
                          onCancel: onCancelRename,
                        )
                      : Text(
                          entry.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'inter',
                            fontSize: 12,
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                            color: textColor,
                          ),
                        ),
                ),
                if (!isRenaming && entry.sizeTag != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    entry.sizeTag!,
                    style: TextStyle(
                      fontFamily: 'jetbrains_mono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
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
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          if (!_done) {
            _done = true;
            widget.onCancel();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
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
      style: TextStyle(
        fontFamily: 'inter',
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colorScheme.onSurface,
      ),
      cursorWidth: 1.2,
      cursorColor: colorScheme.primary,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        filled: true,
        fillColor: colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: BorderSide(color: colorScheme.primary),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: BorderSide(color: colorScheme.primary),
        ),
      ),
    );
  }
}
