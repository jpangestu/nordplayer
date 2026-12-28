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

// ====== Editable Group Container & Container Drag/Drop ==========================================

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
  required final bool hasBoundedWidth,
  required final bool hasBoundedHeight,
}) extends StatefulWidget {
  @override
  State<_EditableGroupContainerView> createState() => _EditableGroupContainerViewState();
}

class _EditableGroupContainerViewState extends State<_EditableGroupContainerView> {
  bool _hovered = false;
  bool _badgeHovered = false;
  String? _hoveredWidgetId;
  String? _dropTargetWidgetId;
  bool _emptySpaceInsertBefore = false;
  LayoutDropZone? _nodeDropZone;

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

  void _onWidgetHoverChanged(String itemId, bool hovered) {
    if (!mounted) return;
    if (hovered) {
      if (_hoveredWidgetId != itemId) setState(() => _hoveredWidgetId = itemId);
    } else if (_hoveredWidgetId == itemId) {
      setState(() => _hoveredWidgetId = null);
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

  void _updateNodeDropZone(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.width <= 0 || box.size.height <= 0) return;
    final local = box.globalToLocal(globalOffset);
    final nx = (local.dx / box.size.width).clamp(0.0, 1.0);
    final ny = (local.dy / box.size.height).clamp(0.0, 1.0);

    final dLeft = nx;
    final dRight = 1.0 - nx;
    final dTop = ny;
    final dBottom = 1.0 - ny;
    final minEdge = math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));

    final LayoutDropZone nextZone;
    if (minEdge >= 0.28) {
      nextZone = .swap;
    } else if (minEdge == dLeft) {
      nextZone = .left;
    } else if (minEdge == dRight) {
      nextZone = .right;
    } else if (minEdge == dTop) {
      nextZone = .top;
    } else {
      nextZone = .bottom;
    }

    if (_nodeDropZone != nextZone) {
      setState(() => _nodeDropZone = nextZone);
    }
  }

  _GroupFrameStyle _resolveFrameStyle(
    ColorScheme colorScheme, {
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isWidgetDropHover,
    required bool isContainerHovered,
    required bool dimSelection,
    required bool hasActiveCursorOverride,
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

    if (!dimSelection && !hasActiveCursorOverride && (isContainerHovered || _badgeHovered)) {
      return (
        borderColor: colorScheme.primary.withValues(alpha: _badgeHovered ? 0.90 : 0.80),
        fillColor: colorScheme.primary.withValues(alpha: _badgeHovered ? 0.06 : 0.04),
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

  Widget _buildGroupBody(
    BuildContext context,
    _LayoutTreeScope scope, {
    required bool isSelected,
    required bool hasSelectedWidget,
    required bool isWidgetDropHover,
    required bool showEmptySpaceCaret,
    required LayoutDropZone? nodeZone,
  }) {
    final group = widget.group;
    final colorScheme = Theme.of(context).colorScheme;
    final canDragContainer = !widget.isRoot;
    final dimSelection = scope.isDraggingWidget;
    final isContainerHovered = _hovered && _hoveredWidgetId == null;
    final frame = _resolveFrameStyle(
      colorScheme,
      isSelected: isSelected,
      hasSelectedWidget: hasSelectedWidget,
      isWidgetDropHover: isWidgetDropHover,
      isContainerHovered: isContainerHovered,
      dimSelection: dimSelection,
      hasActiveCursorOverride: scope.activeCursorOverride != null,
    );

    return Stack(
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        if (group.items.isEmpty)
          Center(
            widthFactor: widget.hasBoundedWidth ? null : 1.0,
            heightFactor: widget.hasBoundedHeight ? null : 1.0,
            child: Padding(
              padding: const .symmetric(horizontal: 6, vertical: 4),
              child: Text(
                isWidgetDropHover
                    ? (widget.hasBoundedWidth ? 'Drop widget here' : 'Drop here')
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
            hasBoundedWidth: widget.hasBoundedWidth,
            hasBoundedHeight: widget.hasBoundedHeight,
            isEditing: true,
            suppressWidgetHover: _badgeHovered,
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

        if (nodeZone != null) ContainerDropPreview(zone: nodeZone),

        if (isSelected ||
            hasSelectedWidget ||
            isContainerHovered ||
            _badgeHovered ||
            canDragContainer)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 14) return const SizedBox.shrink();
                return Align(
                  alignment: .topLeft,
                  child: AnimatedOpacity(
                    opacity: dimSelection
                        ? 0.25
                        : (isSelected || _badgeHovered || isContainerHovered)
                        ? 1.0
                        : hasSelectedWidget
                        ? 0.80
                        : 0.50,
                    duration: const Duration(milliseconds: 110),
                    child: ContainerTagBadge(
                      group: group,
                      isSelected: isSelected,
                      isHovered: _badgeHovered,
                      canDrag: canDragContainer,
                      availableWidth: constraints.maxWidth,
                      hasCursorOverride: scope.activeCursorOverride != null,
                      onSelect: () => scope.editController?.selectNode(group.id),
                      onHoverChanged: (hovered) => setState(() => _badgeHovered = hovered),
                      onDragStarted: () {
                        if (_badgeHovered) setState(() => _badgeHovered = false);
                        scope.onDragKindChanged?.call(
                          (scope.editController?.canRemoveNode(group.id) ?? false)
                              ? .container
                              : .lockedContainer,
                        );
                      },
                      onDragEnded: () => scope.onDragKindChanged?.call(null),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _LayoutTreeScope.of(context);
    final group = widget.group;
    final edit = scope.editController!;
    final isSelected = scope.selectedWidgetId == null && scope.selectedNodeId == group.id;
    final hasSelectedWidget =
        scope.selectedWidgetId != null && group.items.any((i) => i.id == scope.selectedWidgetId);

    return MouseRegion(
      cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _hoveredWidgetId = null;
      }),
      child: GestureDetector(
        behavior: .translucent,
        onTap: () => edit.selectNode(group.id),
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
            return DragTarget<LayoutNodeDragPayload>(
              onWillAcceptWithDetails: (d) => d.data.nodeId != group.id,
              onMove: (details) => _updateNodeDropZone(details.offset),
              onLeave: (_) {
                if (_nodeDropZone != null) setState(() => _nodeDropZone = null);
              },
              onAcceptWithDetails: (details) {
                final LayoutDropZone zone = _nodeDropZone ?? .swap;
                setState(() => _nodeDropZone = null);
                edit.moveNode(sourceId: details.data.nodeId, targetId: group.id, zone: zone);
              },
              builder: (context, nodeCandidates, _) => _buildGroupBody(
                context,
                scope,
                isSelected: isSelected,
                hasSelectedWidget: hasSelectedWidget,
                isWidgetDropHover: isWidgetDropHover,
                showEmptySpaceCaret: showEmptySpaceCaret,
                nodeZone: nodeCandidates.isNotEmpty ? _nodeDropZone : null,
              ),
            );
          },
        ),
      ),
    );
  }
}

class const _RootEdgeDropStrip({required final LayoutDropZone zone}) extends StatelessWidget {
  static const double _stripThickness = 12.0;

  @override
  Widget build(BuildContext context) {
    final editController = _LayoutTreeScope.of(context).editController!;
    final colorScheme = Theme.of(context).colorScheme;
    final isTop = zone == .top;
    final isBottom = zone == .bottom;
    final isLeft = zone == .left;
    final isRight = zone == .right;

    return Positioned(
      top: isBottom ? null : 0,
      bottom: isTop ? null : 0,
      left: isRight ? null : 0,
      right: isLeft ? null : 0,
      height: (isTop || isBottom) ? _stripThickness : null,
      width: (isLeft || isRight) ? _stripThickness : null,
      child: DragTarget<LayoutNodeDragPayload>(
        onWillAcceptWithDetails: (_) => true,
        onAcceptWithDetails: (d) => editController.moveNode(sourceId: d.data.nodeId, zone: zone),
        builder: (context, candidates, _) {
          if (candidates.isEmpty) return const SizedBox.expand();
          return IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.45),
                border: .all(color: colorScheme.primary, width: 1.5),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ====== Editable Group Widget ===================================================================

// Editable widget wrapper:
// - Wraps the real widget in IgnorePointer so single-clicks select it, zero-lag double-clicks
//   select its parent GroupContainer, and drags move it.
// - Paints an inset rounded dashed (hover) or solid (selected) outline inside the outer container
//   frame so container and widget chrome never collide.
// - Detects leading-half vs trailing-half pointer hover during widget drags (or receives an
//   empty-space fallback from its parent group) and paints a 1D barbell insertion caret.
class const _EditableGroupWidget({
  required final LayoutWidgetItem item,
  required final int index,
  required final bool isFirst,
  required final bool isLast,
  required final String groupId,
  required final LayoutAxis axis,
  final bool suppressHover = false,
  final bool? externalInsertBefore,
  final ValueChanged<bool>? onHoverChanged,
  final ValueChanged<bool>? onDropTargetChanged,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_EditableGroupWidget> createState() => _EditableGroupWidgetState();
}

class _EditableGroupWidgetState extends State<_EditableGroupWidget> {
  bool _hovered = false;
  bool? _insertBefore; // null = no drag over; true = leading edge; false = trailing edge
  DateTime? _lastTapTime;

  bool get _isHorizontal => widget.axis == .horizontal;

  @override
  void didUpdateWidget(_EditableGroupWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _lastTapTime = null;
    }
  }

  void _handleTap(LayoutEditController editController, {required bool isSelected}) {
    final now = DateTime.now();
    final isDoubleTap =
        isSelected && _lastTapTime != null && now.difference(_lastTapTime!) <= kDoubleTapTimeout;

    if (isDoubleTap) {
      _lastTapTime = null;
      editController.selectNode(widget.groupId);
      return;
    }

    _lastTapTime = now;
    editController.selectWidget(widget.item.id);
  }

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
    final widgetLabel = scope.widgetLabelBuilder?.call(widget.item.type) ?? widget.item.type;

    final interactiveChild = GestureDetector(
      behavior: .opaque,
      onTap: () => _handleTap(editController, isSelected: isSelected),
      child: MouseRegion(
        cursor: scope.activeCursorOverride != null ? MouseCursor.defer : SystemMouseCursors.grab,
        child: IgnorePointer(child: widget.child),
      ),
    );

    final draggable = Tooltip(
      message: '$widgetLabel — Drag to move · Double-click for container',
      waitDuration: const Duration(milliseconds: 500),
      child: Draggable<LayoutWidgetDragPayload>(
        data: LayoutWidgetDragPayload(widgetType: widget.item.type, sourceWidgetId: widget.item.id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () {
          _lastTapTime = null;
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
    );

    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHoverChanged?.call(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onHoverChanged?.call(false);
      },
      child: DragTarget<LayoutWidgetDragPayload>(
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
          final showWidgetHover =
              _hovered && !widget.suppressHover && scope.activeCursorOverride == null;
          final showSelected = isSelected && !scope.isDraggingContainer && !showInsert;

          return Stack(
            fit: .passthrough,
            clipBehavior: .none,
            children: [
              draggable,

              // Inset widget outline: solid tertiary when selected, dashed tertiary when hovered.
              if (showSelected || showWidgetHover)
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
      ),
    );
  }
}
