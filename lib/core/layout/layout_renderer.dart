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

part 'layout_edit_renderer.dart';

// ====== Public API & Tree Scope =================================================================

/// Context passed to a zone's widget builder when rendering a [LayoutWidgetItem].
@immutable
class const LayoutWidgetRenderContext({
  required final GroupContainer group,
  required final bool isEditing,
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) {
  bool get isHorizontalGroup => group.axis == .horizontal;
  bool get hasBoundedMain => isHorizontalGroup ? hasBoundedWidth : hasBoundedHeight;

  /// Wraps [child] in [Flexible] when rendered inside a horizontally bounded row group so
  /// intrinsic-width widgets (such as ellipsized text or sliders) can shrink cleanly.
  Widget wrapFlexibleHorizontal(Widget child) =>
      isHorizontalGroup && hasBoundedWidth ? Flexible(child: child) : child;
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

/// Generic renderer for any [LayoutNode] tree ([SplitContainer] + [GroupContainer]).
///
/// - When [editController] is `null`, renders in stateless runtime mode with no editor overlays
///   or hit interceptors.
/// - When [editController] is provided, overlays zero-shift resize handles, container
///   hover/selection frames, container docking previews, and 1D widget insertion carets.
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
  final double splitDividerThickness = 1.0,
  final Set<String> hiddenWidgetTypes = const {},
}) extends StatefulWidget {
  @override
  State<LayoutTreeView> createState() => _LayoutTreeViewState();
}

class _LayoutTreeViewState extends State<LayoutTreeView> {
  _DragKind? _activeDrag;
  MouseCursor? _activeCursor;

  LayoutNode? _prunedRoot;

  @override
  void initState() {
    super.initState();
    _prunedRoot = _computePrunedRoot();
  }

  @override
  void didUpdateWidget(LayoutTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasEditing = oldWidget.editController != null;
    final isEditing = widget.editController != null;
    if (!identical(oldWidget.root, widget.root) ||
        wasEditing != isEditing ||
        !setEquals(oldWidget.hiddenWidgetTypes, widget.hiddenWidgetTypes)) {
      _prunedRoot = _computePrunedRoot();
    }
  }

  LayoutNode? _computePrunedRoot() {
    if (widget.editController != null || widget.hiddenWidgetTypes.isEmpty) {
      return widget.root;
    }
    return LayoutOps.pruneWidgetTypes(widget.root, widget.hiddenWidgetTypes);
  }

  Widget _buildRootNodeView() {
    final pruned = _prunedRoot;
    if (pruned == null) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final nodeView = _LayoutNodeView(
          node: pruned,
          isRoot: true,
          hasBoundedWidth: constraints.hasBoundedWidth || pruned.bounds.maxWidth != null,
          hasBoundedHeight: constraints.hasBoundedHeight || pruned.bounds.maxHeight != null,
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
    final rootNodeView = _buildRootNodeView();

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
        child: rootNodeView,
      );
    }

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        // Keep Stack mounted while editing so starting a container drag never swaps element
        // types and unmounts the active Draggable subtree.
        final content = Stack(
          fit: .passthrough,
          clipBehavior: .none,
          children: [
            rootNodeView,
            if (_activeDrag?.isContainer ?? false) ...const [
              _RootEdgeDropStrip(zone: .top),
              _RootEdgeDropStrip(zone: .bottom),
              _RootEdgeDropStrip(zone: .left),
              _RootEdgeDropStrip(zone: .right),
            ],
          ],
        );

        return _LayoutTreeScope(
          widgetBuilder: widget.widgetBuilder,
          dragFeedbackBuilder: widget.dragFeedbackBuilder,
          widgetLabelBuilder: widget.widgetLabelBuilder,
          editController: controller,
          selectedNodeId: editState.selectedNode.id,
          selectedWidgetId: editState.selectedWidgetId,
          activeCursorOverride: _activeCursor,
          activeDrag: _activeDrag,
          onCursorOverrideChanged: _setActiveCursor,
          onDragKindChanged: _setActiveDrag,
          splitDividerColor: widget.splitDividerColor,
          splitDividerThickness: widget.splitDividerThickness,
          child: MouseRegion(cursor: _activeCursor ?? MouseCursor.defer, child: content),
        );
      },
    );
  }
}

class const _LayoutTreeScope({
  required final LayoutItemBuilder widgetBuilder,
  required final LayoutWidgetDragFeedbackBuilder? dragFeedbackBuilder,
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

// ====== Split Container =========================================================================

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
    final isHorizontal = split.axis == .horizontal;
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
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        splitBox,
        if (isSelected)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: .all(color: colorScheme.primary.withValues(alpha: 0.9), width: 1.5),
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

// Renders a GroupContainer's padded Flex of widget items in either runtime or edit mode.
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
    final isHorizontal = group.axis == .horizontal;
    final hasBoundedMain = isHorizontal ? hasBoundedWidth : hasBoundedHeight;
    final hasBoundedCross = isHorizontal ? hasBoundedHeight : hasBoundedWidth;
    final CrossAxisAlignment effectiveCrossAlign =
        (group.crossAlignment == .stretch && !hasBoundedCross)
        ? .center
        : group.crossAlignment.crossAxis;

    final renderContext = LayoutWidgetRenderContext(
      group: group,
      isEditing: isEditing,
      hasBoundedWidth: hasBoundedWidth,
      hasBoundedHeight: hasBoundedHeight,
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
          hasBoundedMain ? (flex: (weight * 100).round().clamp(1, 10000), fit: .tight) : null,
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
        direction: isHorizontal ? .horizontal : .vertical,
        mainAxisAlignment: group.mainAlignment.mainAxis,
        mainAxisSize: hasBoundedMain ? .max : .min,
        crossAxisAlignment: effectiveCrossAlign,
        children: children,
      ),
    );
  }
}
