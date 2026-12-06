import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/ui/layout_editor/bottom_bar.dart';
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

  @override
  Widget build(BuildContext context) {
    final editorConfig = ref.watch(appConfigProvider).layoutEditor;
    final leftBarWidth = ref
        .watch(editorConfig.leftBarWidth.provider)
        .clamp(_minLeftBarWidth, _maxLeftBarWidth);

    return MouseRegion(
      cursor: _cursorOverride ?? MouseCursor.defer,
      child: IgnorePointer(
        ignoring: _cursorOverride != null,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          child: Column(
            children: [
              const EditorTopBar(),
              Expanded(
                child: Stack(
                  children: [
                    Row(
                      children: [
                        SizedBox(width: leftBarWidth, child: const EditorLeftBar()),
                        const Expanded(child: EditorCanvas()),
                        const EditorRightBar(),
                      ],
                    ),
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
              const EditorBottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  void _resizeLeft(LayoutEditorConfig config, double deltaDx, double currentLeftBarWidth) {
    final next = (currentLeftBarWidth + deltaDx).clamp(_minLeftBarWidth, _maxLeftBarWidth);
    if (next != currentLeftBarWidth) {
      config.leftBarWidth.value = next;
    }
  }

  void _setCursorOverride(MouseCursor? cursor) {
    if (_cursorOverride != cursor && mounted) {
      setState(() => _cursorOverride = cursor);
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
            color: active
                ? colorScheme.primary
                : colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}
