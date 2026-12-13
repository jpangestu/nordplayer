import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/core/window/drag_to_move_area.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_widgets.dart';

class const TitleBar({super.key}) extends ConsumerWidget {
  static const double _resizeHitboxHeight = 4.0;
  static const TitleBarWidgetBuilder _widgetBuilder = TitleBarWidgetBuilder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeWindow = ref.read(nativeWindowProvider);
    final isMaximized = ref.watch(isWindowMaximizedProvider);
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.titleBarLayout.provider);

    final colorScheme = Theme.of(context).colorScheme;
    final appConfig = ref.watch(appConfigProvider);
    final windowBackdropType = ref.watch(appConfig.windowBackdrop.type.provider);
    final isSolidSurface =
        windowBackdropType == WindowBackdropType.solid ||
        windowBackdropType == WindowBackdropType.platformStyle;
    final backgroundColor = isSolidSurface
        ? colorScheme.surfaceContainer
        : colorScheme.surfaceContainer.withValues(
            alpha: (ref.watch(appConfig.windowBackdrop.themeOverlayOpacity.provider) + 0.4).clamp(
              0.0,
              1.0,
            ),
          );

    return Container(
      height: defaultTitleBarHeight,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant, width: 1)),
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: DragToMoveArea(child: SizedBox.expand())),
          Positioned.fill(
            child: LayoutTreeView(
              root: layoutRoot,
              widgetBuilder: _widgetBuilder.build,
              dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
            ),
          ),

          // Custom resize hitbox at the very top of the window when not maximized.
          if (!isMaximized)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: _resizeHitboxHeight,
              child: Row(
                children: [
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeft,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanStart: (_) => nativeWindow.startResizing(WindowResizeEdge.topLeft),
                      child: const SizedBox(width: 8, height: _resizeHitboxHeight),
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
                      child: const SizedBox(width: 8, height: _resizeHitboxHeight),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
