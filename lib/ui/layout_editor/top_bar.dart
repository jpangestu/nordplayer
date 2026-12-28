import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/shared/popover.dart';

class const EditorTopBar({
  super.key,
  required final LayoutZone activeZone,
  required final Set<LayoutZone> dirtyZones,
  required final Set<LayoutZone> nonDefaultZones,
  final bool justSaved = false,
  required final ValueChanged<LayoutZone> onSelectZone,
  required final LayoutEditController controller,
  required final bool isPreview,
  required final bool showLeftBar,
  required final bool showRightBar,
  required final VoidCallback onSave,
  required final VoidCallback onRevert,
  required final ValueChanged<LayoutZone> onResetZoneToDefault,
  required final VoidCallback onTogglePreview,
  required final VoidCallback onToggleLeftBar,
  required final VoidCallback onToggleRightBar,
  required final VoidCallback onClose,
  final double height = 44.0,
}) extends StatelessWidget {
  static const Size _toolbarButtonSize = Size(26, 24);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasAnyDirty = dirtyZones.isNotEmpty;
    final isActiveDirty = dirtyZones.contains(activeZone);
    final showSavedCheck = justSaved && !hasAnyDirty;

    final saveTooltip = showSavedCheck
        ? 'Saved'
        : !hasAnyDirty
        ? 'No unsaved changes'
        : 'Save ${dirtyZones.map((z) => z.label).join(', ')} (Ctrl+S)';

    final leftControls = Container(
      height: 30,
      padding: const .symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: .circular(999),
        border: .all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          EditorIconButton(
            icon: LucideIcons.undo2,
            tooltip: isPreview ? 'Exit preview to undo' : 'Undo (Ctrl+Z)',
            color: colorScheme.onSurface,
            iconSize: 15,
            size: _toolbarButtonSize,
            onPressed: !isPreview && controller.canUndo ? controller.undo : null,
          ),
          const SizedBox(width: 2),
          EditorIconButton(
            icon: LucideIcons.redo2,
            tooltip: isPreview ? 'Exit preview to redo' : 'Redo (Ctrl+Y)',
            color: colorScheme.onSurface,
            iconSize: 15,
            size: _toolbarButtonSize,
            onPressed: !isPreview && controller.canRedo ? controller.redo : null,
          ),
          const _ToolbarDivider(),
          _SaveToolbarButton(
            tooltip: saveTooltip,
            showSavedCheck: showSavedCheck,
            onPressed: hasAnyDirty ? onSave : null,
          ),
          const SizedBox(width: 2),
          EditorIconButton(
            icon: LucideIcons.rotateCcw,
            tooltip: isPreview
                ? 'Exit preview to revert'
                : isActiveDirty
                ? 'Revert ${activeZone.label} changes'
                : 'No unsaved changes in ${activeZone.label}',
            color: colorScheme.onSurface,
            iconSize: 15,
            size: _toolbarButtonSize,
            onPressed: !isPreview && isActiveDirty ? onRevert : null,
          ),
          const _ToolbarDivider(),
          EditorIconButton(
            icon: isPreview ? LucideIcons.eyeOff : LucideIcons.eye,
            tooltip: isPreview ? 'Exit preview (Ctrl+P)' : 'Preview layout (Ctrl+P)',
            color: isPreview ? colorScheme.primary : colorScheme.onSurface,
            iconSize: 15,
            size: _toolbarButtonSize,
            onPressed: onTogglePreview,
          ),
        ],
      ),
    );

    final rightControls = Row(
      mainAxisSize: .min,
      children: [
        EditorIconButton(
          icon: LucideIcons.panelLeft,
          tooltip: showLeftBar ? 'Hide left sidebar (Ctrl+B)' : 'Show left sidebar (Ctrl+B)',
          color: colorScheme.onSurface,
          muted: !showLeftBar,
          iconSize: 15,
          size: _toolbarButtonSize,
          onPressed: onToggleLeftBar,
        ),
        const SizedBox(width: 2),
        EditorIconButton(
          icon: LucideIcons.panelRight,
          tooltip: showRightBar
              ? 'Hide right sidebar (Ctrl+Shift+B)'
              : 'Show right sidebar (Ctrl+Shift+B)',
          color: colorScheme.onSurface,
          muted: !showRightBar,
          iconSize: 15,
          size: _toolbarButtonSize,
          onPressed: onToggleRightBar,
        ),
        const _ToolbarDivider(),
        EditorIconButton(
          icon: LucideIcons.x,
          tooltip: 'Close editor',
          iconSize: 15,
          size: _toolbarButtonSize,
          onPressed: onClose,
        ),
      ],
    );

    return Container(
      height: height,
      padding: const .symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: .centerLeft,
              child: FittedBox(fit: .scaleDown, alignment: .centerLeft, child: leftControls),
            ),
          ),
          const SizedBox(width: 8),
          _ZoneSwitcher(
            activeZone: activeZone,
            dirtyZones: dirtyZones,
            nonDefaultZones: nonDefaultZones,
            isPreview: isPreview,
            onSelectZone: onSelectZone,
            onResetZone: onResetZoneToDefault,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(alignment: .centerRight, child: rightControls),
          ),
        ],
      ),
    );
  }
}

class const _SaveToolbarButton({
  required final String tooltip,
  required final bool showSavedCheck,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final foreground = colorScheme.primary;
    final iconColor = showSavedCheck || enabled
        ? foreground
        : colorScheme.onSurface.withValues(alpha: 0.32);

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: Colors.transparent,
        borderRadius: .circular(4),
        child: InkWell(
          onTap: onPressed,
          borderRadius: .circular(4),
          hoverColor: foreground.withValues(alpha: 0.10),
          splashColor: foreground.withValues(alpha: 0.14),
          child: SizedBox(
            width: 26,
            height: 24,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              child: Icon(
                showSavedCheck ? LucideIcons.check : LucideIcons.save,
                key: ValueKey(showSavedCheck),
                size: 15,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _ZoneSwitcher({
  required final LayoutZone activeZone,
  required final Set<LayoutZone> dirtyZones,
  required final Set<LayoutZone> nonDefaultZones,
  required final bool isPreview,
  required final ValueChanged<LayoutZone> onSelectZone,
  required final ValueChanged<LayoutZone> onResetZone,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final hasAnyDirty = dirtyZones.isNotEmpty;

    return Popover(
      preferredAlignment: .center,
      offset: const Offset(0, 6),
      padding: const .all(6),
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
            clipBehavior: .antiAlias,
            child: InkWell(
              onTap: controller.toggle,
              hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
              splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
              child: SizedBox(
                height: 30,
                child: Padding(
                  padding: const .only(left: 11, right: 9),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Icon(activeZone.icon, size: 13.5, color: colorScheme.primary),
                      const SizedBox(width: 7),
                      Text(
                        activeZone.label,
                        style: textTheme.labelLarge?.copyWith(fontWeight: .w600),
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
          width: 268,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Padding(
                padding: const .fromLTRB(8, 4, 8, 6),
                child: Text(
                  'LAYOUT ZONE',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: .w600,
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
                  isNonDefault: nonDefaultZones.contains(zone),
                  isPreview: isPreview,
                  onTap: () {
                    controller.hide();
                    onSelectZone(zone);
                  },
                  onReset: () => onResetZone(zone),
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
  required final bool isNonDefault,
  required final bool isPreview,
  required final VoidCallback onTap,
  required final VoidCallback onReset,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const .symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: .circular(6),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
          child: Padding(
            padding: const .symmetric(horizontal: 8, vertical: 7),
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
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              zone.label,
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(fontWeight: isSelected ? .w600 : .w500),
                            ),
                          ),
                          if (isDirty) ...[const SizedBox(width: 6), const _DirtyDot()],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        zone.description,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8)),
                      ),
                    ],
                  ),
                ),
                if (isNonDefault) ...[
                  const SizedBox(width: 6),
                  EditorIconButton(
                    icon: LucideIcons.rotateCcwSquare,
                    tooltip: isPreview ? 'Exit preview to reset' : 'Reset ${zone.label} to default',
                    iconSize: 13.5,
                    size: const Size(24, 24),
                    borderRadius: 5,
                    onPressed: isPreview ? null : onReset,
                  ),
                ],
                const SizedBox(width: 6),
                SizedBox(
                  width: 14,
                  child: isSelected
                      ? Icon(LucideIcons.check, size: 14, color: colorScheme.primary)
                      : null,
                ),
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
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: .circle),
    );
  }
}

class const _ToolbarDivider() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 14,
      margin: const .symmetric(horizontal: 5),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}
