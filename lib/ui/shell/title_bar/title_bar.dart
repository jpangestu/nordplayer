import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/core/window/drag_to_move_area.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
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

    return AdaptiveSurface(
      elevation: .mid,
      height: defaultTitleBarHeight,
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

// ====== Widget Builder ===========================================================================

/// Builds layout-managed [TitleBar] widgets.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so interacting with window controls
/// in preview mode cannot minimize, maximize, or close the live application window.
class const TitleBarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = TitleBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    return switch (widgetType) {
      TitleBarWidgetType.appLogo => IgnorePointer(
        ignoring: !ctx.isEditing,
        child: const TitleBarAppLogo(),
      ),
      TitleBarWidgetType.appTitle => _wrapFlexibleHorizontal(
        IgnorePointer(ignoring: !ctx.isEditing, child: const TitleBarAppTitle()),
        ctx,
      ),
      TitleBarWidgetType.performanceIndicator => _wrapFlexibleHorizontal(
        IgnorePointer(
          ignoring: !ctx.isEditing,
          child: TitleBarPerformanceIndicator(showPlaceholderWhenEmpty: ctx.isEditing),
        ),
        ctx,
      ),
      TitleBarWidgetType.backgroundTasksButton => TitleBarBackgroundTasksButton(
        showWhenEmpty: previewOnly || ctx.isEditing,
      ),
      TitleBarWidgetType.performanceButton => const TitleBarPerformanceButton(),
      TitleBarWidgetType.windowControls => TitleBarWindowControls(interactive: !previewOnly),
    };
  }

  Widget _wrapFlexibleHorizontal(Widget child, LayoutWidgetRenderContext ctx) {
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: child) : child;
  }
}
