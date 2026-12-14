import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/routing/router.dart';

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
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: fillWidth ? MainAxisSize.max : MainAxisSize.min,
                  children: [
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
