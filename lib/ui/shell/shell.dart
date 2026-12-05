import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar.dart';
import 'package:nordplayer/ui/shell/window_backdrop.dart';

class const Shell({super.key, required final Widget child}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  // Stable GlobalKeys preserve panel state (e.g. active playback in PlayerBar or router scroll
  // position) across layout tree updates.
  final GlobalKey _sidebarKey = GlobalKey(debugLabel: 'shell_sidebar');
  final GlobalKey _mainContentKey = GlobalKey(debugLabel: 'shell_content');
  final GlobalKey _playerBarKey = GlobalKey(debugLabel: 'shell_player_bar');

  Widget _wrapFillPanel(
    Widget panel,
    LayoutWidgetRenderContext layoutContext, {
    double fallbackWidth = 260.0,
    double fallbackHeight = 220.0,
  }) {
    if (layoutContext.isHorizontalGroup) {
      final sized = SizedBox(
        height: layoutContext.hasBoundedHeight ? double.infinity : fallbackHeight,
        child: panel,
      );
      return layoutContext.hasBoundedWidth
          ? Expanded(child: sized)
          : SizedBox(width: fallbackWidth, child: sized);
    } else {
      final sized = SizedBox(
        width: layoutContext.hasBoundedWidth ? double.infinity : fallbackWidth,
        child: panel,
      );
      return layoutContext.hasBoundedHeight
          ? Expanded(child: sized)
          : SizedBox(height: fallbackHeight, child: sized);
    }
  }

  Widget _buildShellWidget(
    BuildContext context,
    LayoutWidgetItem item,
    LayoutWidgetRenderContext ctx,
  ) {
    final panelType = ShellPanelType.tryFromName(item.type);
    if (panelType == null) return const SizedBox.shrink();

    return switch (panelType) {
      ShellPanelType.sidebar => _wrapFillPanel(
        Sidebar(key: _sidebarKey),
        ctx,
        fallbackWidth: 280.0,
        fallbackHeight: 220.0,
      ),
      ShellPanelType.content => _wrapFillPanel(
        ClipRect(key: _mainContentKey, child: widget.child),
        ctx,
        fallbackWidth: 360.0,
        fallbackHeight: 240.0,
      ),
      ShellPanelType.playerBar => _wrapFillPanel(
        PlayerBar(key: _playerBarKey),
        ctx,
        fallbackWidth: 520.0,
        fallbackHeight: 84.0,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.shellLayout.provider);
    final cursorOverride = ref.watch(cursorOverrideProvider);

    return MouseRegion(
      cursor: cursorOverride ?? MouseCursor.defer,
      child: IgnorePointer(
        ignoring: cursorOverride != null,
        child: WindowBackdrop(
          child: Material(
            type: .transparency,
            child: Column(
              children: [
                const TitleBar(),
                Expanded(
                  child: LayoutTreeView(
                    root: layoutRoot,
                    widgetBuilder: _buildShellWidget,
                    dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
                    onCursorOverrideChanged: (cursor) =>
                        ref.read(cursorOverrideProvider.notifier).set(cursor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final cursorOverrideProvider = NotifierProvider<CursorOverrideNotifier, MouseCursor?>(
  CursorOverrideNotifier.new,
);

class CursorOverrideNotifier extends Notifier<MouseCursor?> {
  @override
  MouseCursor? build() => null;

  void set(MouseCursor? cursor) => state = cursor;
}
