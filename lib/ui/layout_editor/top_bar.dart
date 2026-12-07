import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/routing/router.dart';

class const EditorTopBar({
  super.key,
  required final LayoutEditController controller,
  required final bool isDirty,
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

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Container(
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
          ),
          const Spacer(),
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
