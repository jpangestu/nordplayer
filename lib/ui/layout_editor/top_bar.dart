import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/shared/popover.dart';

class const EditorTopBar({
  super.key,
  required final LayoutZone activeZone,
  required final Set<LayoutZone> dirtyZones,
  required final ValueChanged<LayoutZone> onSelectZone,
  required final LayoutEditController controller,
  required final bool isPreview,
  required final bool showLeftBar,
  required final bool showRightBar,
  required final VoidCallback onSave,
  required final VoidCallback onRevert,
  required final VoidCallback onTogglePreview,
  required final VoidCallback onToggleLeftBar,
  required final VoidCallback onToggleRightBar,
  final double height = 44.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDirty = dirtyZones.contains(activeZone);

    final leftControls = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToolbarIconButton(
            icon: LucideIcons.undo2,
            tooltip: 'Undo',
            onPressed: !isPreview && controller.canUndo ? controller.undo : null,
          ),
          const SizedBox(width: 2),
          _ToolbarIconButton(
            icon: LucideIcons.redo2,
            tooltip: 'Redo',
            onPressed: !isPreview && controller.canRedo ? controller.redo : null,
          ),
          const _ToolbarDivider(),
          _ToolbarIconButton(
            icon: LucideIcons.save,
            tooltip: isDirty ? 'Save layout' : 'No unsaved changes',
            color: colorScheme.primary,
            onPressed: isDirty ? onSave : null,
          ),
          const SizedBox(width: 2),
          _ToolbarIconButton(
            icon: LucideIcons.rotateCcw,
            tooltip: isDirty ? 'Revert unsaved changes' : 'No unsaved changes',
            onPressed: isDirty ? onRevert : null,
          ),
          const _ToolbarDivider(),
          _ToolbarIconButton(
            icon: isPreview ? LucideIcons.eyeOff : LucideIcons.eye,
            tooltip: isPreview ? 'Exit preview' : 'Preview layout',
            color: isPreview ? colorScheme.primary : null,
            onPressed: onTogglePreview,
          ),
        ],
      ),
    );

    final rightControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ToolbarIconButton(
          icon: LucideIcons.panelLeft,
          tooltip: showLeftBar ? 'Hide left sidebar' : 'Show left sidebar',
          muted: !showLeftBar,
          onPressed: onToggleLeftBar,
        ),
        const SizedBox(width: 2),
        _ToolbarIconButton(
          icon: LucideIcons.panelRight,
          tooltip: showRightBar ? 'Hide right sidebar' : 'Show right sidebar',
          muted: !showRightBar,
          onPressed: onToggleRightBar,
        ),
        const _ToolbarDivider(),
        _ToolbarIconButton(
          icon: LucideIcons.x,
          tooltip: 'Close editor',
          color: colorScheme.onSurfaceVariant,
          onPressed: () => context.go(Routes.libraryView),
        ),
      ],
    );

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: leftControls,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ZoneSwitcher(activeZone: activeZone, dirtyZones: dirtyZones, onSelectZone: onSelectZone),
          const SizedBox(width: 8),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: rightControls),
          ),
        ],
      ),
    );
  }
}

class const _ZoneSwitcher({
  required final LayoutZone activeZone,
  required final Set<LayoutZone> dirtyZones,
  required final ValueChanged<LayoutZone> onSelectZone,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasAnyDirty = dirtyZones.isNotEmpty;

    return Popover(
      preferredAlignment: PopoverAlignment.center,
      offset: const Offset(0, 6),
      padding: const EdgeInsets.all(6),
      anchorBuilder: (context, controller, _) {
        final isOpen = controller.isShowing;
        return Tooltip(
          message: 'Switch layout zone',
          waitDuration: const Duration(milliseconds: 400),
          child: Material(
            color: colorScheme.surfaceContainerHigh,
            shape: StadiumBorder(
              side: BorderSide(color: isOpen ? colorScheme.primary : colorScheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: controller.toggle,
              hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
              splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
              child: SizedBox(
                height: 30,
                child: Padding(
                  padding: const EdgeInsets.only(left: 11, right: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(activeZone.icon, size: 13.5, color: colorScheme.primary),
                      const SizedBox(width: 7),
                      Text(
                        activeZone.label,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (hasAnyDirty) ...[const SizedBox(width: 6), const _DirtyDot()],
                      const SizedBox(width: 5),
                      Icon(
                        isOpen ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      popoverBuilder: (context, controller) {
        return SizedBox(
          width: 248,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                child: Text(
                  'LAYOUT ZONE',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.7,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ),
              for (final zone in LayoutZone.values)
                _ZoneOptionRow(
                  zone: zone,
                  isSelected: zone == activeZone,
                  isDirty: dirtyZones.contains(zone),
                  onTap: () {
                    controller.hide();
                    onSelectZone(zone);
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class const _ZoneOptionRow({
  required final LayoutZone zone,
  required final bool isSelected,
  required final bool isDirty,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Icon(
                  zone.icon,
                  size: 15,
                  color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(
                            zone.label,
                            style: TextStyle(
                              fontFamily: 'inter',
                              fontSize: 12.5,
                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (isDirty) ...[const SizedBox(width: 6), const _DirtyDot()],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        zone.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected) ...[
                  const SizedBox(width: 6),
                  Icon(LucideIcons.check, size: 14, color: colorScheme.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class const _DirtyDot() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        shape: BoxShape.circle,
      ),
    );
  }
}

class const _ToolbarDivider() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 14,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class const _ToolbarIconButton({
  required final IconData icon,
  required final String tooltip,
  required final VoidCallback? onPressed,
  final Color? color,
  final bool muted = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final foreground = color ?? colorScheme.onSurface;
    final iconColor = !enabled
        ? colorScheme.onSurface.withValues(alpha: 0.32)
        : muted
        ? foreground.withValues(alpha: 0.45)
        : foreground;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(4),
          hoverColor: foreground.withValues(alpha: 0.10),
          splashColor: foreground.withValues(alpha: 0.14),
          child: SizedBox(width: 26, height: 24, child: Icon(icon, size: 15, color: iconColor)),
        ),
      ),
    );
  }
}
