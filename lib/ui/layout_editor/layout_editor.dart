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
  static const double _maxLeftBarWidth = 280.0;

  MouseCursor? _cursorOverride;
  bool _isPreview = false;
  bool _showLeftBar = true;
  bool _showRightBar = true;

  late final LayoutEditController _editController;

  @override
  void initState() {
    super.initState();
    _editController = LayoutEditController(maxNestingDepth: 3);
    _editController.enter(ref.read(layoutConfigProvider).shellLayout.value);
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editorConfig = ref.watch(appConfigProvider).layoutEditor;
    final leftBarWidth = ref
        .watch(editorConfig.leftBarWidth.provider)
        .clamp(_minLeftBarWidth, _maxLeftBarWidth);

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

            return Column(
              children: [
                EditorTopBar(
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
                Expanded(
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          if (_showLeftBar)
                            SizedBox(
                              width: leftBarWidth,
                              child: EditorLeftBar(
                                root: root,
                                controller: _editController,
                                selectedNodeId: editState.selectedNode?.id,
                                isPreview: _isPreview,
                              ),
                            ),
                          Expanded(
                            child: EditorCanvas(
                              root: root,
                              editController: _editController,
                              isPreview: _isPreview,
                              onCursorOverrideChanged: _setCursorOverride,
                            ),
                          ),
                          if (_showRightBar)
                            EditorRightBar(
                              root: root,
                              selectedNode: editState.selectedNode,
                              controller: _editController,
                              isPreview: _isPreview,
                            ),
                        ],
                      ),
                      if (_showLeftBar)
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: leftBarWidth - _halfHit,
                          width: _handleHitWidth,
                          child: _VerticalResizeHandle(
                            onDragDelta: (dx) => _resizeLeft(editorConfig, dx, leftBarWidth),
                            onDoubleTap: editorConfig.leftBarWidth.reset,
                            onDragActiveChanged: (active) =>
                                _setCursorOverride(active ? SystemMouseCursors.resizeColumn : null),
                          ),
                        ),
                    ],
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

  void _resizeLeft(LayoutEditorConfig config, double deltaDx, double currentLeftBarWidth) {
    final next = (currentLeftBarWidth + deltaDx).clamp(_minLeftBarWidth, _maxLeftBarWidth);
    if (next != currentLeftBarWidth) {
      config.leftBarWidth.value = next;
    }
  }
}

class const _VerticalResizeHandle({
  required final ValueChanged<double> onDragDelta,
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
