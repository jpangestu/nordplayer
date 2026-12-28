import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

/// Renders a live, non-editable embedded [LayoutTreeView] preview (such as the pinned Title Bar,
/// Sidebar, or Player Bar inside the Shell canvas), reflecting unsaved drafts in real time.
class const ShellEmbeddedPreview({
  super.key,
  required final LayoutNode root,
  required final LayoutItemBuilder widgetBuilder,
  required final bool interactive,
  final BoxBorder? border,
  final bool repaintBoundary = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final content = ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainer,
          border: border ?? .all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: IgnorePointer(
          ignoring: !interactive,
          child: Material(
            type: .transparency,
            child: LayoutTreeView(root: root, widgetBuilder: widgetBuilder),
          ),
        ),
      ),
    );

    return repaintBoundary ? RepaintBoundary(child: content) : content;
  }
}

/// Renders a preview of a [ShellPanelType] inside the Layout Editor's Shell canvas.
///
/// - [ShellPanelType.sidebar] renders the live Sidebar widget tree using [sidebarRoot]
///   (reflecting unsaved Sidebar edits in real time).
/// - [ShellPanelType.playerBar] renders the live Player Bar widget tree using [playerBarRoot]
///   (reflecting unsaved Player Bar edits in real time).
/// - Other panels render a labeled placeholder card.
class const ShellPanelPreview({
  super.key,
  required final ShellPanelType? panelType,
  required final String fallbackLabel,
  required final LayoutNode sidebarRoot,
  required final LayoutItemBuilder sidebarWidgetBuilder,
  required final LayoutNode playerBarRoot,
  required final LayoutItemBuilder playerBarWidgetBuilder,
  required final bool isPreview,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return switch (panelType) {
      .sidebar => ShellEmbeddedPreview(
        root: sidebarRoot,
        widgetBuilder: sidebarWidgetBuilder,
        interactive: isPreview,
      ),
      .playerBar => ShellEmbeddedPreview(
        root: playerBarRoot,
        widgetBuilder: playerBarWidgetBuilder,
        interactive: isPreview,
      ),
      .content || null => _ShellPlaceholderCard(label: fallbackLabel),
    };
  }
}

class const _ShellPlaceholderCard({required final String label}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: .all(color: colorScheme.outlineVariant),
      ),
      alignment: .center,
      padding: const .all(12),
      child: FittedBox(
        fit: .scaleDown,
        child: Row(
          mainAxisSize: .min,
          children: [
            Icon(editorWidgetIcon, size: 15, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
