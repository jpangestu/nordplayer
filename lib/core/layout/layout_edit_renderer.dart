part of 'layout_renderer.dart';

// ====== Resize Handles ==========================================================================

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

  void _onDragStart(Offset globalPosition) {
    final scope = _LayoutTreeScope.read(context);
    final edit = scope?.editController;
    final firstExtent = widget.readPaneExtent(widget.dividerIndex);
    final secondExtent = widget.readPaneExtent(widget.dividerIndex + 1);
    if (edit == null || firstExtent == null || secondExtent == null) return;

    final renderBox = context.findRenderObject() as RenderBox?;
    final rawScale = renderBox?.getTransformTo(null).getMaxScaleOnAxis() ?? 1.0;
    final scale = rawScale > 0 ? rawScale : 1.0;
    final setCursor = scope!.onCursorOverrideChanged;
    _drag = _ActiveResize(
      startPointer: _isHorizontal ? globalPosition.dx : globalPosition.dy,
      scale: scale,
      firstStartSize: widget.firstSize,
      secondStartSize: widget.secondSize,
      firstBounds: widget.firstBounds,
      secondBounds: widget.secondBounds,
      firstStartExtent: firstExtent,
      secondStartExtent: secondExtent,
      edit: edit,
      setCursor: setCursor,
    );

    edit.beginResize();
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
    final scope = _LayoutTreeScope.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final cursor = scope.activeCursorOverride != null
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
}

// ====== Editable Group Container ================================================================

typedef _GroupFrameStyle = ({
  Color borderColor,
  Color fillColor,
  double borderWidth,
  bool dashed,
  Color emptyLabelColor,
});

class const _EditableGroupContainerView({
  required final GroupContainer group,
  required final bool isRoot,
  required final _AxisSizing widthSizing,
  required final _AxisSizing heightSizing,
}) extends StatefulWidget {
  @override
  State<_EditableGroupContainerView> createState() => _EditableGroupContainerViewState();
}

class _EditableGroupContainerViewState extends State<_EditableGroupContainerView> {
  String? _hoveredWidgetId;
  String? _dropTargetWidgetId;
  bool _emptySpaceInsertBefore = false;
  void Function(String id, BuildContext ctx)? _unregister;

  bool get _isHorizontal => widget.group.axis == .horizontal;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _LayoutTreeScope.read(context);
    _unregister = scope?.onUnregisterNodeContext;
    scope?.onRegisterNodeContext?.call(widget.group.id, context);
  }

  @override
  void didUpdateWidget(_EditableGroupContainerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group.id != widget.group.id) {
      _unregister?.call(oldWidget.group.id, context);
      _LayoutTreeScope.read(context)?.onRegisterNodeContext?.call(widget.group.id, context);
    }
    if (_hoveredWidgetId != null && !widget.group.items.any((i) => i.id == _hoveredWidgetId)) {
      _hoveredWidgetId = null;
    }
    if (_dropTargetWidgetId != null &&
        !widget.group.items.any((i) => i.id == _dropTargetWidgetId)) {
      _dropTargetWidgetId = null;
    }
  }

  @override
  void dispose() {
    _unregister?.call(widget.group.id, context);
    super.dispose();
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
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalOffset);
    final before = _isHorizontal ? local.dx < box.size.width / 2 : local.dy < box.size.height / 2;
    if (_emptySpaceInsertBefore != before) {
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

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final group = widget.group;
    final edit = scope.editController!;
    final colorScheme = Theme.of(context).colorScheme;
    final selectedNodeId = scope.selectedNodeId ?? scope.root.id;
    final selectedWidgetId = scope.selectedWidgetId;

    final isSelected = selectedWidgetId == null && selectedNodeId == group.id;
    final hasSelectedWidget =
        selectedWidgetId != null && group.items.any((i) => i.id == selectedWidgetId);
    final isContainerHovered =
        scope.activeCursorOverride == null &&
        !scope.isDraggingWidget &&
        !scope.isDraggingContainer &&
        scope.hoveredTarget?.widgetId == null &&
        scope.hoveredTarget?.nodeId == group.id;

    // Determine whether dragging inside this group should drag a widget or a container (either
    // this group or an ancestor SplitContainer selected/resolved under Figma top-down rules).
    final widgetDragsActive = hasSelectedWidget || (widget.isRoot && group.items.isNotEmpty);
    final dragNode = (!widgetDragsActive && !widget.isRoot)
        ? _resolveCanvasDragNode(scope, group.id)
        : null;
    final isDraggingSelf = scope.draggingNodeId == group.id;

    Widget buildBody({required bool isWidgetDropHover, required bool showEmptySpaceCaret}) {
      final dimSelection = scope.isDraggingWidget || scope.isDraggingContainer;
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

    Widget targetContent = MouseRegion(
      cursor: scope.activeCursorOverride != null
          ? MouseCursor.defer
          : (dragNode != null ? SystemMouseCursors.grab : SystemMouseCursors.click),
      onEnter: (_) => scope.onCanvasHover?.call(hitNodeId: group.id, hitWidgetId: _hoveredWidgetId),
      onHover: (_) => scope.onCanvasHover?.call(hitNodeId: group.id, hitWidgetId: _hoveredWidgetId),
      onExit: (_) {
        _hoveredWidgetId = null;
        scope.onCanvasHover?.call();
      },
      child: GestureDetector(
        behavior: .opaque,
        onTap: () => scope.onCanvasTap?.call(hitNodeId: group.id),
        child: DragTarget<LayoutWidgetDragPayload>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) => _updateEmptySpaceInsertSide(details.offset),
          onLeave: (_) {
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
          },
          onAcceptWithDetails: (details) {
            final insertAtStart = _emptySpaceInsertBefore && group.items.isNotEmpty;
            if (_dropTargetWidgetId != null) setState(() => _dropTargetWidgetId = null);
            edit.placeWidget(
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
            return buildBody(
              isWidgetDropHover: isWidgetDropHover,
              showEmptySpaceCaret: showEmptySpaceCaret,
            );
          },
        ),
      ),
    );

    return _wrapContainerDraggable(scope, dragNode, targetContent);
  }
}

// ====== Editable Group Widget ===================================================================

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

  bool get _isHorizontal => widget.axis == .horizontal;

  void _updateInsertSide(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalOffset);
    final before = _isHorizontal ? local.dx < box.size.width / 2 : local.dy < box.size.height / 2;
    if (_insertBefore != before) {
      setState(() => _insertBefore = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final editController = scope.editController!;
    final onDragKindChanged = scope.onDragKindChanged;
    final colorScheme = Theme.of(context).colorScheme;
    final isSelected = scope.selectedWidgetId == widget.item.id;
    final isHovered =
        scope.activeCursorOverride == null &&
        !scope.isDraggingWidget &&
        !scope.isDraggingContainer &&
        scope.hoveredTarget?.widgetId == widget.item.id;
    final widgetLabel = scope.widgetLabelBuilder?.call(widget.item.type) ?? widget.item.type;

    final interactiveChild = GestureDetector(
      behavior: .opaque,
      onTap: () => scope.onCanvasTap?.call(hitNodeId: widget.groupId, hitWidgetId: widget.item.id),
      child: MouseRegion(
        cursor: scope.activeCursorOverride != null
            ? MouseCursor.defer
            : (widget.enableDrag ? SystemMouseCursors.grab : MouseCursor.defer),
        onEnter: (_) {
          widget.onHoverChanged?.call(true);
          scope.onCanvasHover?.call(hitNodeId: widget.groupId, hitWidgetId: widget.item.id);
        },
        onExit: (_) {
          widget.onHoverChanged?.call(false);
          scope.onCanvasHover?.call(hitNodeId: widget.groupId);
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
                editController.selectWidget(widget.item.id);
                onDragKindChanged?.call(
                  editController.canRemoveWidget(widget.item.id) ? .widget : .lockedWidget,
                );
              },
              // Use completed + canceled (not onDragEnd) because Flutter skips onDragEnd if unmounted.
              onDragCompleted: () => onDragKindChanged?.call(null),
              onDraggableCanceled: (_, _) => onDragKindChanged?.call(null),
              feedback:
                  scope.dragFeedbackBuilder?.call(context, widget.item.type) ??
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
        editController.placeWidget(
          payload: details.data,
          targetGroupId: widget.groupId,
          targetIndex: targetIdx,
        );
      },
      builder: (context, candidateData, _) {
        final directInsert = candidateData.isNotEmpty ? _insertBefore : null;
        final effectiveInsertBefore = directInsert ?? widget.externalInsertBefore;
        final showInsert = effectiveInsertBefore != null;
        final showSelected = isSelected && !scope.isDraggingContainer && !showInsert;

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

            // 1D barbell insertion caret + directional glow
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
}
