part of 'layout_renderer.dart';

// ====== Edit Bridge & Drop Models ================================================================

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

// Bundles edit-mode state and callbacks so runtime _LayoutTreeScope carries a single `null`.
@immutable
class const _LayoutEditBridge({
  required final LayoutEditController controller,
  required final String selectedNodeId,
  required final String? selectedWidgetId,
  required final LayoutSelectionTarget? hoveredTarget,
  required final String? draggingNodeId,
  required final MouseCursor? activeCursorOverride,
  required final _DragKind? activeDrag,
  required final LayoutWidgetDragFeedbackBuilder? dragFeedbackBuilder,
  required final LayoutWidgetLabelBuilder? widgetLabelBuilder,
  required final ValueChanged<MouseCursor?> onCursorOverrideChanged,
  required final void Function(_DragKind? kind, {String? containerNodeId}) onDragKindChanged,
  required final void Function({required String hitNodeId, String? hitWidgetId}) onCanvasTap,
  required final void Function({String? hitNodeId, String? hitWidgetId}) onCanvasHover,
  required final void Function(String id, BuildContext ctx) onRegisterNodeContext,
  required final void Function(String id, BuildContext ctx) onUnregisterNodeContext,
}) {
  bool get isDraggingWidget => activeDrag?.isWidget ?? false;
  bool get isDraggingContainer => activeDrag?.isContainer ?? false;

  @override
  bool operator ==(Object other) =>
      other is _LayoutEditBridge &&
      other.controller == controller &&
      other.selectedNodeId == selectedNodeId &&
      other.selectedWidgetId == selectedWidgetId &&
      other.hoveredTarget == hoveredTarget &&
      other.draggingNodeId == draggingNodeId &&
      other.activeCursorOverride == activeCursorOverride &&
      other.activeDrag == activeDrag &&
      other.dragFeedbackBuilder == dragFeedbackBuilder &&
      other.widgetLabelBuilder == widgetLabelBuilder &&
      other.onCursorOverrideChanged == onCursorOverrideChanged &&
      other.onDragKindChanged == onDragKindChanged &&
      other.onCanvasTap == onCanvasTap &&
      other.onCanvasHover == onCanvasHover;

  @override
  int get hashCode => Object.hash(
    controller,
    selectedNodeId,
    selectedWidgetId,
    hoveredTarget,
    draggingNodeId,
    activeCursorOverride,
    activeDrag,
    dragFeedbackBuilder,
    widgetLabelBuilder,
    onCursorOverrideChanged,
    onDragKindChanged,
    onCanvasTap,
    onCanvasHover,
  );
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

// ====== Editable Split Container =================================================================

class const _EditableSplitContainerView({
  required final SplitContainer split,
  required final bool isRoot,
  required final List<Widget> paneSlots,
}) extends StatefulWidget {
  @override
  State<_EditableSplitContainerView> createState() => _EditableSplitContainerViewState();
}

class _EditableSplitContainerViewState extends State<_EditableSplitContainerView>
    with _NodeContextRegistrationMixin<_EditableSplitContainerView> {
  final GlobalKey _splitBoxKey = GlobalKey();

  @override
  String get registeredNodeId => widget.split.id;

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final edit = scope.edit!;
    final split = widget.split;
    final colorScheme = Theme.of(context).colorScheme;

    final isSelected = edit.selectedWidgetId == null && edit.selectedNodeId == split.id;
    final isHovered =
        !isSelected &&
        edit.activeCursorOverride == null &&
        !edit.isDraggingWidget &&
        !edit.isDraggingContainer &&
        edit.hoveredTarget?.widgetId == null &&
        edit.hoveredTarget?.nodeId == split.id;
    final isDraggingSelf = edit.draggingNodeId == split.id;
    final dimSelection = edit.isDraggingWidget || edit.isDraggingContainer;

    // Overlaid resize handles appended after panes so they win hits with zero layout shift.
    final slotChildren = <Widget>[
      ...widget.paneSlots,
      for (var i = 0; i < split.children.length - 1; i++)
        if (canResizeDivider(split.children[i].size, split.children[i + 1].size))
          SplitHandleSlot(
            key: ValueKey('handle_${split.id}_$i'),
            dividerIndex: i,
            child: _OverlayResizeHandle(
              splitId: split.id,
              dividerIndex: i,
              axis: split.axis,
              firstSize: split.children[i].size,
              secondSize: split.children[i + 1].size,
              firstBounds: split.children[i].bounds,
              secondBounds: split.children[i + 1].bounds,
              readPaneExtent: _extentOfPane,
            ),
          ),
    ];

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

    final dragNode = widget.isRoot ? null : _resolveCanvasDragNode(scope, split.id);

    // Opaque backdrop behind `body` catches empty gaps (padding, spacing, alignment margins)
    // without ever intercepting overlaid resize handles or child panes painted above it.
    final splitBackdrop = _wrapContainerDraggable(
      edit,
      dragNode,
      MouseRegion(
        cursor: edit.activeCursorOverride != null
            ? MouseCursor.defer
            : (dragNode != null ? SystemMouseCursors.grab : SystemMouseCursors.click),
        onEnter: (_) => edit.onCanvasHover(hitNodeId: split.id),
        onHover: (_) => edit.onCanvasHover(hitNodeId: split.id),
        onExit: (_) => edit.onCanvasHover(),
        child: GestureDetector(
          behavior: .opaque,
          onTap: () => edit.onCanvasTap(hitNodeId: split.id),
        ),
      ),
    );

    final body = isDraggingSelf ? Opacity(opacity: 0.30, child: splitBox) : splitBox;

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

  double? _extentOfPane(int index) {
    final renderObj = _splitBoxKey.currentContext?.findRenderObject();
    return renderObj is RenderSplitLayout ? renderObj.extentOfPane(index) : null;
  }
}

// ====== Resize Handles ===========================================================================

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
  bool get _isHorizontal => widget.axis == .horizontal;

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
    final edit = _LayoutTreeScope.of(context).edit!;
    final colorScheme = Theme.of(context).colorScheme;
    final cursor = edit.activeCursorOverride != null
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
        behavior: .opaque,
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

  void _onDragStart(Offset globalPosition) {
    final edit = _LayoutTreeScope.read(context)?.edit;
    final firstExtent = widget.readPaneExtent(widget.dividerIndex);
    final secondExtent = widget.readPaneExtent(widget.dividerIndex + 1);
    if (edit == null || firstExtent == null || secondExtent == null) return;

    final renderBox = context.findRenderObject() as RenderBox?;
    final rawScale = renderBox?.getTransformTo(null).getMaxScaleOnAxis() ?? 1.0;
    final scale = rawScale > 0 ? rawScale : 1.0;
    final setCursor = edit.onCursorOverrideChanged;
    _drag = _ActiveResize(
      startPointer: _isHorizontal ? globalPosition.dx : globalPosition.dy,
      scale: scale,
      firstStartSize: widget.firstSize,
      secondStartSize: widget.secondSize,
      firstBounds: widget.firstBounds,
      secondBounds: widget.secondBounds,
      firstStartExtent: firstExtent,
      secondStartExtent: secondExtent,
      edit: edit.controller,
      setCursor: setCursor,
    );

    edit.controller.beginResize();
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

// ====== Editable Group Container =================================================================

class const _EditableGroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatefulWidget {
  @override
  State<_EditableGroupContainerView> createState() => _EditableGroupContainerViewState();
}

class _EditableGroupContainerViewState extends State<_EditableGroupContainerView>
    with _NodeContextRegistrationMixin<_EditableGroupContainerView> {
  String? _hoveredWidgetId;
  String? _dropTargetWidgetId;
  bool _emptySpaceInsertBefore = false;

  @override
  String get registeredNodeId => widget.group.id;

  bool get _isHorizontal => widget.group.axis == .horizontal;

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

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final edit = scope.edit!;
    final group = widget.group;
    final colorScheme = Theme.of(context).colorScheme;
    final selectedWidgetId = edit.selectedWidgetId;

    final isSelected = selectedWidgetId == null && edit.selectedNodeId == group.id;
    final hasSelectedWidget =
        selectedWidgetId != null && group.items.any((i) => i.id == selectedWidgetId);
    final isContainerHovered =
        edit.activeCursorOverride == null &&
        !edit.isDraggingWidget &&
        !edit.isDraggingContainer &&
        edit.hoveredTarget?.widgetId == null &&
        edit.hoveredTarget?.nodeId == group.id;

    // Determine whether dragging inside this group should drag a widget or a container (either
    // this group or an ancestor SplitContainer selected/resolved under Figma top-down rules).
    final widgetDragsActive = hasSelectedWidget || (widget.isRoot && group.items.isNotEmpty);
    final dragNode = (!widgetDragsActive && !widget.isRoot)
        ? _resolveCanvasDragNode(scope, group.id)
        : null;
    final isDraggingSelf = edit.draggingNodeId == group.id;

    final targetContent = MouseRegion(
      cursor: edit.activeCursorOverride != null
          ? MouseCursor.defer
          : (dragNode != null ? SystemMouseCursors.grab : SystemMouseCursors.click),
      onEnter: (_) => edit.onCanvasHover(hitNodeId: group.id, hitWidgetId: _hoveredWidgetId),
      onHover: (_) => edit.onCanvasHover(hitNodeId: group.id, hitWidgetId: _hoveredWidgetId),
      onExit: (_) {
        _hoveredWidgetId = null;
        edit.onCanvasHover();
      },
      child: GestureDetector(
        behavior: .opaque,
        onTap: () => edit.onCanvasTap(hitNodeId: group.id),
        child: DragTarget<LayoutWidgetDragPayload>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) => _updateEmptySpaceInsertSide(details.offset),
          onLeave: (_) {
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
          },
          onAcceptWithDetails: (details) {
            final insertAtStart = _emptySpaceInsertBefore && group.items.isNotEmpty;
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
            edit.controller.placeWidget(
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
            return _buildBody(
              context,
              colorScheme: colorScheme,
              isSelected: isSelected,
              hasSelectedWidget: hasSelectedWidget,
              isContainerHovered: isContainerHovered,
              dimSelection: edit.isDraggingWidget || edit.isDraggingContainer,
              widgetDragsActive: widgetDragsActive,
              isDraggingSelf: isDraggingSelf,
              isWidgetDropHover: isWidgetDropHover,
              showEmptySpaceCaret: showEmptySpaceCaret,
            );
          },
        ),
      ),
    );

    return _wrapContainerDraggable(edit, dragNode, targetContent);
  }

  Widget _buildBody(
    BuildContext context, {
    required ColorScheme colorScheme,
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isContainerHovered,
    required bool dimSelection,
    required bool widgetDragsActive,
    required bool isDraggingSelf,
    required bool isWidgetDropHover,
    required bool showEmptySpaceCaret,
  }) {
    final group = widget.group;
    final frame = _resolveFrameStyle(
      colorScheme,
      isSelected: isSelected,
      hasSelectedWidget: hasSelectedWidget,
      isWidgetDropHover: isWidgetDropHover,
      isContainerHovered: isContainerHovered,
      dimSelection: dimSelection,
    );

    final inner = Stack(
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        if (group.items.isEmpty)
          Center(
            widthFactor: widget.widthSizing.fillsSpace ? null : 1.0,
            heightFactor: widget.heightSizing.fillsSpace ? null : 1.0,
            child: Padding(
              padding: const .symmetric(horizontal: 6, vertical: 4),
              child: Text(
                isWidgetDropHover
                    ? (widget.widthSizing.fillsSpace ? 'Drop widget here' : 'Drop here')
                    : 'Empty ${_isHorizontal ? 'Row' : 'Col'}',
                maxLines: 1,
                softWrap: false,
                overflow: .ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: frame.emptyLabelColor),
              ),
            ),
          )
        else
          _GroupFlexContent(
            group: group,
            widthSizing: widget.widthSizing,
            heightSizing: widget.heightSizing,
            isEditing: true,
            enableWidgetDrag: widgetDragsActive,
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
                      border: .all(color: frame.borderColor, width: frame.borderWidth),
                    ),
                  ),
          ),
        ),
      ],
    );

    return isDraggingSelf ? Opacity(opacity: 0.30, child: inner) : inner;
  }

  void _onWidgetHoverChanged(String itemId, bool hovered) {
    if (!mounted) return;
    if (hovered) {
      _hoveredWidgetId = itemId;
    } else if (_hoveredWidgetId == itemId) {
      _hoveredWidgetId = null;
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
    final before = _isBeforeMidpoint(context, globalOffset, widget.group.axis);
    if (before != null && _emptySpaceInsertBefore != before) {
      setState(() => _emptySpaceInsertBefore = before);
    }
  }

  _GroupFrameStyle _resolveFrameStyle(
    ColorScheme colorScheme, {
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isWidgetDropHover,
    required bool isContainerHovered,
    required bool dimSelection,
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

    if (!dimSelection && isContainerHovered) {
      return (
        borderColor: colorScheme.primary.withValues(alpha: 0.80),
        fillColor: colorScheme.primary.withValues(alpha: 0.04),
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
}

typedef _GroupFrameStyle = ({
  Color borderColor,
  Color fillColor,
  double borderWidth,
  bool dashed,
  Color emptyLabelColor,
});

// ====== Editable Group Widget ====================================================================

// Editable widget wrapper:
// - Wraps the real widget in IgnorePointer so taps delegate to Figma top-down selection
//   (double-click drills down, Ctrl+Click deep-selects the widget immediately).
// - Mounts a LayoutDraggable<LayoutWidgetDragPayload> only when widget dragging is active for the
//   owning group (never competing with an ancestor container's LayoutDraggable).
// - Detects leading-half vs trailing-half pointer hover during widget drags (or receives an
//   empty-space fallback from its parent group) and paints a 1D barbell insertion caret.
class const _EditableGroupWidget({
  required final LayoutWidgetItem item,
  required final int index,
  required final bool isFirst,
  required final bool isLast,
  required final String groupId,
  required final LayoutAxis axis,
  required final bool enableDrag,
  final bool? externalInsertBefore,
  final ValueChanged<bool>? onHoverChanged,
  final ValueChanged<bool>? onDropTargetChanged,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_EditableGroupWidget> createState() => _EditableGroupWidgetState();
}

class _EditableGroupWidgetState extends State<_EditableGroupWidget> {
  bool? _insertBefore; // null = no drag over; true = leading edge; false = trailing edge

  @override
  Widget build(BuildContext context) {
    final edit = _LayoutTreeScope.of(context).edit!;
    final colorScheme = Theme.of(context).colorScheme;
    final isSelected = edit.selectedWidgetId == widget.item.id;
    final isHovered =
        edit.activeCursorOverride == null &&
        !edit.isDraggingWidget &&
        !edit.isDraggingContainer &&
        edit.hoveredTarget?.widgetId == widget.item.id;
    final widgetLabel = edit.widgetLabelBuilder?.call(widget.item.type) ?? widget.item.type;

    final interactiveChild = GestureDetector(
      behavior: .opaque,
      onTap: () => edit.onCanvasTap(hitNodeId: widget.groupId, hitWidgetId: widget.item.id),
      child: MouseRegion(
        cursor: edit.activeCursorOverride != null
            ? MouseCursor.defer
            : (widget.enableDrag ? SystemMouseCursors.grab : MouseCursor.defer),
        onEnter: (_) {
          widget.onHoverChanged?.call(true);
          edit.onCanvasHover(hitNodeId: widget.groupId, hitWidgetId: widget.item.id);
        },
        onExit: (_) {
          widget.onHoverChanged?.call(false);
          edit.onCanvasHover(hitNodeId: widget.groupId);
        },
        child: IgnorePointer(child: widget.child),
      ),
    );

    final Widget content = widget.enableDrag
        ? Tooltip(
            message: '$widgetLabel — Drag to move · Esc for container',
            waitDuration: const Duration(milliseconds: 500),
            child: LayoutDraggable<LayoutWidgetDragPayload>(
              data: LayoutWidgetDragPayload(
                widgetType: widget.item.type,
                sourceWidgetId: widget.item.id,
              ),
              dragAnchorStrategy: pointerDragAnchorStrategy,
              onDragStarted: () {
                edit.controller.selectWidget(widget.item.id);
                edit.onDragKindChanged(
                  edit.controller.canRemoveWidget(widget.item.id) ? .widget : .lockedWidget,
                );
              },
              // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
              onDragCompleted: () => edit.onDragKindChanged(null),
              onDraggableCanceled: (_, _) => edit.onDragKindChanged(null),
              feedback:
                  edit.dragFeedbackBuilder?.call(context, widget.item.type) ??
                  ContainerDragFeedback(label: widgetLabel),
              childWhenDragging: Opacity(opacity: 0.25, child: IgnorePointer(child: widget.child)),
              child: interactiveChild,
            ),
          )
        : interactiveChild;

    return DragTarget<LayoutWidgetDragPayload>(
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
        edit.controller.placeWidget(
          payload: details.data,
          targetGroupId: widget.groupId,
          targetIndex: targetIdx,
        );
      },
      builder: (context, candidateData, _) {
        final directInsert = candidateData.isNotEmpty ? _insertBefore : null;
        final effectiveInsertBefore = directInsert ?? widget.externalInsertBefore;
        final showInsert = effectiveInsertBefore != null;
        final showSelected = isSelected && !edit.isDraggingContainer && !showInsert;

        return Stack(
          fit: .passthrough,
          clipBehavior: .none,
          children: [
            content,

            // Inset widget outline: solid tertiary when selected, dashed tertiary when hovered.
            if (showSelected || isHovered)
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

            // 1D barbell insertion caret + directional glow.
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
    );
  }

  void _updateInsertSide(Offset globalOffset) {
    final before = _isBeforeMidpoint(context, globalOffset, widget.axis);
    if (before != null && _insertBefore != before) {
      setState(() => _insertBefore = before);
    }
  }
}

// ====== Shared Edit Helpers & Drop Geometry ======================================================

mixin _NodeContextRegistrationMixin<T extends StatefulWidget> on State<T> {
  String get registeredNodeId;

  void Function(String id, BuildContext ctx)? _unregisterNodeContext;
  String? _registeredId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final edit = _LayoutTreeScope.read(context)?.edit;
    _unregisterNodeContext = edit?.onUnregisterNodeContext;
    _registerNode(edit?.onRegisterNodeContext);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_registeredId != registeredNodeId) {
      _registerNode(_LayoutTreeScope.read(context)?.edit?.onRegisterNodeContext);
    }
  }

  @override
  void dispose() {
    final id = _registeredId;
    if (id != null) {
      _unregisterNodeContext?.call(id, context);
      _registeredId = null;
    }
    super.dispose();
  }

  void _registerNode(void Function(String id, BuildContext ctx)? register) {
    final nextId = registeredNodeId;
    if (_registeredId != null && _registeredId != nextId) {
      _unregisterNodeContext?.call(_registeredId!, context);
    }
    _registeredId = nextId;
    register?.call(nextId, context);
  }
}

bool _isPrimaryModifierPressed() {
  final keyboard = HardwareKeyboard.instance;
  return keyboard.isControlPressed || keyboard.isMetaPressed;
}

bool? _isBeforeMidpoint(BuildContext context, Offset globalOffset, LayoutAxis axis) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  final local = box.globalToLocal(globalOffset);
  return axis == .horizontal ? local.dx < box.size.width / 2 : local.dy < box.size.height / 2;
}

// Resolves the draggable container owning [hitNodeId] under Figma top-down selection rules,
// or `null` when [hitNodeId] resolves to the immovable root container.
LayoutNode? _resolveCanvasDragNode(_LayoutTreeScope scope, String hitNodeId) {
  final edit = scope.edit!;
  final dragNodeId = LayoutOps.resolveCanvasSelection(
    root: scope.root,
    selectedNodeId: edit.selectedNodeId,
    selectedWidgetId: edit.selectedWidgetId,
    hitNodeId: hitNodeId,
    hitWidgetId: null,
  ).nodeId;
  return dragNodeId != scope.root.id ? LayoutOps.findNode(scope.root, dragNodeId) : null;
}

// Wraps [child] in a thresholded container [LayoutDraggable] when [dragNode] is non-null.
Widget _wrapContainerDraggable(_LayoutEditBridge edit, LayoutNode? dragNode, Widget child) {
  if (dragNode == null) return child;
  final controller = edit.controller;
  final descriptor = '${dragNode.displayName} · ${dragNode.size.shortLabel}';
  return LayoutDraggable<LayoutNodeDragPayload>(
    data: LayoutNodeDragPayload(nodeId: dragNode.id),
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () {
      controller.selectNode(dragNode.id);
      edit.onDragKindChanged(
        controller.canRemoveNode(dragNode.id) ? .container : .lockedContainer,
        containerNodeId: dragNode.id,
      );
    },
    onDragCompleted: () => edit.onDragKindChanged(null),
    onDraggableCanceled: (_, _) => edit.onDragKindChanged(null),
    feedback: ContainerDragFeedback(label: descriptor),
    child: child,
  );
}

_CanvasContainerDrop? _resolveCanvasContainerDrop({
  required LayoutEditController edit,
  required String sourceId,
  required Offset globalOffset,
  required RenderBox rootBox,
  required Rect? Function(String nodeId) rectOfNode,
}) {
  final root = edit.draft;
  if (LayoutOps.findNode(root, sourceId) == null) return null;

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
      .bottom => Rect.fromLTWH(rect.left, rect.bottom - thickness - offset, rect.width, thickness),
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
    final rect = rectOfNode(node.id);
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
  final target = _isPrimaryModifierPressed()
      ? deepestHit!
      : (LayoutOps.peerUnderLca(root, anchorId: sourceId, targetId: deepestHit!.id) ?? deepestHit!);

  if (target.id == sourceId || target.id == root.id) return null;
  final targetRect = rectOfNode(target.id);
  if (targetRect == null || targetRect.isEmpty) return null;

  final targetParent = LayoutOps.parentOf(root, target.id);
  final leftEdge = local.dx - targetRect.left;
  final rightEdge = targetRect.right - local.dx;
  final topEdge = local.dy - targetRect.top;
  final bottomEdge = targetRect.bottom - local.dy;

  // 4. Rank candidate edges using proportional bands (~28% per side, with a small floor for
  //    narrow/short panes) so large panes stay easy to dock, corners pick the closest edge
  //    naturally, and the center ~44% remains a clean swap zone.
  final horizontalBand = math.max(targetRect.width * 0.28, math.min(16.0, targetRect.width * 0.35));
  final verticalBand = math.max(targetRect.height * 0.28, math.min(16.0, targetRect.height * 0.35));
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
