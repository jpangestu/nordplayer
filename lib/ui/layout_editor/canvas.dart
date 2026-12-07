import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout_edit_controller.dart';
import 'package:nordplayer/core/layout/layout_node.dart';
import 'package:nordplayer/core/layout/layout_renderer.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

class const EditorCanvas({
  super.key,
  required final LayoutNode root,
  required final LayoutEditController editController,
  required final void Function(MouseCursor? value) onCursorOverrideChanged,
  final bool isPreview = false,
}) extends ConsumerWidget {
  static const IconData _widgetIcon = LucideIcons.layoutGrid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surface,
      child: LayoutTreeView(
        root: root,
        widgetBuilder: _buildPreviewWidget,
        dragFeedbackBuilder: _buildDragFeedback,
        editController: isPreview ? null : editController,
        onCursorOverrideChanged: onCursorOverrideChanged,
      ),
    );
  }

  String _panelLabel(String widgetType) {
    return switch (ShellPanelType.tryFromName(widgetType)) {
      ShellPanelType.sidebar => 'Sidebar',
      ShellPanelType.content => 'Main Content',
      ShellPanelType.playerBar => 'Player Bar',
      null => widgetType,
    };
  }

  Widget _buildPreviewWidget(
    BuildContext context,
    LayoutWidgetItem item,
    LayoutWidgetRenderContext renderContext,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = _panelLabel(item.type);

    final card = Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_widgetIcon, size: 15, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );

    if (renderContext.isHorizontalGroup) {
      final sized = SizedBox(
        height: renderContext.hasBoundedHeight ? double.infinity : 84.0,
        child: card,
      );
      return renderContext.hasBoundedWidth
          ? Expanded(child: sized)
          : SizedBox(width: 240.0, child: sized);
    }

    final sized = SizedBox(
      width: renderContext.hasBoundedWidth ? double.infinity : 240.0,
      child: card,
    );
    return renderContext.hasBoundedHeight
        ? Expanded(child: sized)
        : SizedBox(height: 160.0, child: sized);
  }

  Widget _buildDragFeedback(BuildContext context, String widgetType) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = _panelLabel(widgetType);

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colorScheme.tertiary.withValues(alpha: 0.7)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_widgetIcon, size: 14, color: colorScheme.tertiary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
