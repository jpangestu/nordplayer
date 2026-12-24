import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/window/native_window.dart';

/// A widget that initiates native window dragging when a pan gesture begins.
class DragToMoveArea extends ConsumerWidget {
  final Widget child;
  final VoidCallback? onDoubleTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  const DragToMoveArea({super.key, required this.child, this.onDoubleTap, this.onSecondaryTapUp});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeWindow = ref.read(nativeWindowProvider);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => nativeWindow.startDragging(),
      onDoubleTap: onDoubleTap ?? nativeWindow.toggleMaximize,
      onSecondaryTapUp:
          onSecondaryTapUp ?? (details) => nativeWindow.popUpWindowMenu(details.globalPosition),
      child: child,
    );
  }
}

/// Custom top-edge resize hitbox strip for frameless windows.
///
/// Renders nothing when the window is maximized.
class const TopWindowResizeArea({super.key, final double height = 4.0}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMaximized = ref.watch(isWindowMaximizedProvider);
    if (isMaximized) return const SizedBox.shrink();

    final nativeWindow = ref.read(nativeWindowProvider);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.resizeUpLeft,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => nativeWindow.startResizing(WindowResizeEdge.topLeft),
              child: const SizedBox(width: 8),
            ),
          ),
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUp,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => nativeWindow.startResizing(WindowResizeEdge.top),
                onDoubleTap: nativeWindow.toggleMaximize,
              ),
            ),
          ),
          MouseRegion(
            cursor: SystemMouseCursors.resizeUpRight,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => nativeWindow.startResizing(WindowResizeEdge.topRight),
              child: const SizedBox(width: 8),
            ),
          ),
        ],
      ),
    );
  }
}
