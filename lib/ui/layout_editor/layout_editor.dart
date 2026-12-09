import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas.dart';
import 'package:nordplayer/ui/layout_editor/left_bar.dart';
import 'package:nordplayer/ui/layout_editor/right_bar.dart';
import 'package:nordplayer/ui/layout_editor/top_bar.dart';

class const LayoutEditor({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends ConsumerState<LayoutEditor> {
  static const double _handleHitWidth = 7.0;
  static const double _halfHit = (_handleHitWidth + 1.0) / 2;
  static const double _minLeftBarWidth = 180.0;
  static const double _maxLeftBarWidth = 400.0;

  MouseCursor? _cursorOverride;
  bool _isDraggingCanvasWidget = false;
  bool _isPreview = false;
  bool _showLeftBar = true;
  bool _showRightBar = true;

  late final LayoutEditController _editController;
  late final ValueNotifier<double> _leftBarWidth;

  @override
  void initState() {
    super.initState();
    _editController = LayoutEditController(maxNestingDepth: 3);
    _editController.enter(ref.read(layoutConfigProvider).shellLayout.value);
    final initialWidth = ref.read(appConfigProvider).layoutEditor.leftBarWidth.value;
    _leftBarWidth = ValueNotifier<double>(initialWidth.clamp(_minLeftBarWidth, _maxLeftBarWidth));
  }

  @override
  void dispose() {
    _leftBarWidth.dispose();
    _editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editorConfig = ref.read(appConfigProvider).layoutEditor;
    ref.listen<double>(editorConfig.leftBarWidth.provider, (_, next) {
      final clamped = next.clamp(_minLeftBarWidth, _maxLeftBarWidth);
      if (_leftBarWidth.value != clamped) {
        _leftBarWidth.value = clamped;
      }
    });

    final layoutConfig = ref.read(layoutConfigProvider);
    final currentLayout = ref.watch(layoutConfig.shellLayout.provider);

    return MouseRegion(
      cursor: _cursorOverride ?? MouseCursor.defer,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: ValueListenableBuilder<LayoutEditState>(
          valueListenable: _editController,
          builder: (context, editState, _) {
            final root = editState.draft ?? currentLayout;
            final isDirty = root != currentLayout;

            final leftBar = _showLeftBar
                ? RepaintBoundary(
                    child: EditorLeftBar(
                      root: root,
                      controller: _editController,
                      selectedNodeId: editState.selectedNode?.id,
                      onCursorOverrideChanged: _setCursorOverride,
                      isDraggingCanvasWidget: _isDraggingCanvasWidget,
                      isPreview: _isPreview,
                    ),
                  )
                : null;
            final canvas = Expanded(
              child: RepaintBoundary(
                child: EditorCanvas(
                  root: root,
                  editController: _editController,
                  isPreview: _isPreview,
                  onCursorOverrideChanged: _setCursorOverride,
                  onWidgetDragChanged: _setDraggingCanvasWidget,
                ),
              ),
            );
            final rightBar = _showRightBar
                ? RepaintBoundary(
                    child: EditorRightBar(
                      root: root,
                      selectedNode: editState.selectedNode,
                      controller: _editController,
                      isPreview: _isPreview,
                    ),
                  )
                : null;
            final resizeHandle = _showLeftBar
                ? _VerticalResizeHandle(
                    onDragDelta: _resizeLeft,
                    onDragEnd: () => _commitLeftBarWidth(editorConfig),
                    onDoubleTap: () => _resetLeftBarWidth(editorConfig),
                    onDragActiveChanged: (active) =>
                        _setCursorOverride(active ? SystemMouseCursors.resizeColumn : null),
                  )
                : null;

            return Column(
              children: [
                RepaintBoundary(
                  child: EditorTopBar(
                    controller: _editController,
                    isDirty: isDirty,
                    isPreview: _isPreview,
                    showLeftBar: _showLeftBar,
                    showRightBar: _showRightBar,
                    onSave: () => _saveLayout(layoutConfig),
                    onRevert: () => _editController.push(currentLayout),
                    onTogglePreview: () => setState(() => _isPreview = !_isPreview),
                    onToggleLeftBar: () => setState(() => _showLeftBar = !_showLeftBar),
                    onToggleRightBar: () => setState(() => _showRightBar = !_showRightBar),
                  ),
                ),
                Expanded(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _leftBarWidth,
                    builder: (_, width, _) => Stack(
                      children: [
                        Row(
                          children: [
                            if (leftBar != null) SizedBox(width: width, child: leftBar),
                            canvas,
                            ?rightBar,
                          ],
                        ),
                        if (resizeHandle != null)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: width - _halfHit,
                            width: _handleHitWidth,
                            child: resizeHandle,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _saveLayout(LayoutConfig layoutConfig) {
    final draft = _editController.draft;
    if (draft == null) return;
    layoutConfig.shellLayout.value = draft;
  }

  void _setCursorOverride(MouseCursor? cursor) {
    if (_cursorOverride != cursor && mounted) {
      setState(() => _cursorOverride = cursor);
    }
  }

  void _setDraggingCanvasWidget(bool dragging) {
    if (_isDraggingCanvasWidget != dragging && mounted) {
      setState(() => _isDraggingCanvasWidget = dragging);
    }
  }

  void _resizeLeft(double deltaDx) {
    final next = (_leftBarWidth.value + deltaDx).clamp(_minLeftBarWidth, _maxLeftBarWidth);
    if (next != _leftBarWidth.value) {
      _leftBarWidth.value = next;
    }
  }

  void _commitLeftBarWidth(LayoutEditorConfig config) {
    if (config.leftBarWidth.value != _leftBarWidth.value) {
      config.leftBarWidth.value = _leftBarWidth.value;
    }
  }

  void _resetLeftBarWidth(LayoutEditorConfig config) {
    config.leftBarWidth.reset();
    _leftBarWidth.value = config.leftBarWidth.value.clamp(_minLeftBarWidth, _maxLeftBarWidth);
  }
}

class const _VerticalResizeHandle({
  required final ValueChanged<double> onDragDelta,
  required final VoidCallback onDragEnd,
  required final VoidCallback onDoubleTap,
  required final ValueChanged<bool> onDragActiveChanged,
}) extends StatefulWidget {
  @override
  State<_VerticalResizeHandle> createState() => _VerticalResizeHandleState();
}

class _VerticalResizeHandleState extends State<_VerticalResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  void _endDrag() {
    if (_dragging) {
      setState(() => _dragging = false);
      widget.onDragActiveChanged(false);
      widget.onDragEnd();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = _hovered || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onDoubleTap,
        onHorizontalDragStart: (_) {
          setState(() => _dragging = true);
          widget.onDragActiveChanged(true);
        },
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) => _endDrag(),
        onHorizontalDragCancel: _endDrag,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: active ? 2.0 : 1.0,
            color: active ? colorScheme.primary : colorScheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}
