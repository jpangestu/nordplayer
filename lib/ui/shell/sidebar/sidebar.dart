import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_widgets.dart';

class const Sidebar({super.key}) extends ConsumerWidget {
  static const SidebarWidgetBuilder _widgetBuilder = SidebarWidgetBuilder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.sidebarLayout.provider);

    return AdaptiveSurface(
      elevation: .mid,
      child: LayoutTreeView(
        root: layoutRoot,
        widgetBuilder: _widgetBuilder.build,
        dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
      ),
    );
  }
}

// ====== Widget Builder ===========================================================================

/// Builds layout-managed [Sidebar] widgets.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so interacting with navigation
/// items in preview mode highlights an example active destination without navigating away from the
/// editor.
class const SidebarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = SidebarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    final (icon, route) = switch (widgetType) {
      SidebarWidgetType.navLibrary => (LucideIcons.libraryBig, Routes.libraryView),
      SidebarWidgetType.navArtists => (LucideIcons.users, Routes.artistsView),
      SidebarWidgetType.navAlbums => (LucideIcons.disc3, Routes.albumsView),
      SidebarWidgetType.navPlaylists => (LucideIcons.listMusic, Routes.playlistsView),
      SidebarWidgetType.navSettings => (LucideIcons.settings, Routes.settingsView),
      SidebarWidgetType.navLayoutEditor => (LucideIcons.layoutDashboard, Routes.layoutEditorView),
    };

    final navItem = SidebarNavItem(
      label: widgetType.label,
      icon: icon,
      route: route,
      compact: ctx.isHorizontalGroup,
      previewOnly: previewOnly,
    );
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: navItem) : navItem;
  }
}
