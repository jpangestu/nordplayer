import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';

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

// ====== Widgets ==================================================================================

class const SidebarNavItem({
  super.key,
  required final String label,
  required final IconData icon,
  required final String route,
  final bool compact = false,
  final bool previewOnly = false,
}) extends StatelessWidget {
  bool _matchesPath(String? currentPath) {
    if (currentPath == null) return false;
    return currentPath == route || currentPath.startsWith('$route/');
  }

  Widget _buildItem(
    BuildContext context, {
    required bool isActive,
    GoRouter? router,
    String? currentPath,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = isActive
        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
        : Colors.transparent;
    final iconColor = isActive ? colorScheme.primary : colorScheme.onSurfaceVariant;
    final textColor = isActive ? colorScheme.onSurface : colorScheme.onSurfaceVariant;

    final labelText = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'inter',
        fontSize: 13,
        fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
        color: textColor,
      ),
    );

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (previewOnly || isActive) return;
          if (route == Routes.layoutEditorView) {
            router?.go(route, extra: currentPath);
          } else {
            router?.go(route);
          }
        },
        hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
        splashColor: colorScheme.onSurface.withValues(alpha: 0.1),
        highlightColor: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasBoundedWidth = constraints.hasBoundedWidth;
            final fillWidth = !compact && constraints.hasTightWidth;
            final labelWidget = hasBoundedWidth
                ? (fillWidth ? Expanded(child: labelText) : Flexible(child: labelText))
                : labelText;

            return SizedBox(
              height: 34,
              child: Padding(
                padding: EdgeInsets.only(left: compact ? 10 : 6, right: 10),
                child: Row(
                  mainAxisSize: fillWidth ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        width: 3,
                        height: isActive ? 16 : 0,
                        decoration: BoxDecoration(
                          color: isActive ? colorScheme.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Icon(icon, size: 16, color: iconColor),
                    const SizedBox(width: 10),
                    labelWidget,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (previewOnly) {
      return _buildItem(context, isActive: route == Routes.libraryView);
    }

    final router = GoRouter.maybeOf(context);
    if (router == null) {
      return _buildItem(context, isActive: false);
    }

    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final currentPath = router.routerDelegate.currentConfiguration.uri.path;
        return _buildItem(
          context,
          isActive: _matchesPath(currentPath),
          router: router,
          currentPath: currentPath,
        );
      },
    );
  }
}
