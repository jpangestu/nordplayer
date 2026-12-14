import 'package:material_ui/material_ui.dart' hide LayoutWidgetBuilder;
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

/// Renders a live, non-editable Title Bar strip pinned at the top of the Shell canvas preview
/// (reflecting unsaved Title Bar edits in real time).
class const ShellPinnedTitleBarPreview({
  super.key,
  required final LayoutNode root,
  required final LayoutWidgetBuilder widgetBuilder,
  required final bool interactive,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: ClipRect(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            border: Border(bottom: BorderSide(color: colorScheme.outlineVariant, width: 1)),
          ),
          child: IgnorePointer(
            ignoring: !interactive,
            child: Material(
              type: MaterialType.transparency,
              child: LayoutTreeView(
                root: root,
                widgetBuilder: widgetBuilder,
                dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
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
  required final LayoutWidgetBuilder sidebarWidgetBuilder,
  required final LayoutNode playerBarRoot,
  required final LayoutWidgetBuilder playerBarWidgetBuilder,
  required final bool isPreview,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return switch (panelType) {
      ShellPanelType.sidebar => _ShellEmbeddedLayoutPreview(
        root: sidebarRoot,
        widgetBuilder: sidebarWidgetBuilder,
        interactive: isPreview,
      ),
      ShellPanelType.playerBar => _ShellEmbeddedLayoutPreview(
        root: playerBarRoot,
        widgetBuilder: playerBarWidgetBuilder,
        interactive: isPreview,
      ),
      ShellPanelType.content || null => _ShellPlaceholderCard(label: fallbackLabel),
    };
  }
}

class const _ShellEmbeddedLayoutPreview({
  required final LayoutNode root,
  required final LayoutWidgetBuilder widgetBuilder,
  required final bool interactive,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: ClipRect(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: IgnorePointer(
            ignoring: !interactive,
            child: Material(
              type: MaterialType.transparency,
              child: LayoutTreeView(
                root: root,
                widgetBuilder: widgetBuilder,
                dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _ShellPlaceholderCard({required final String label}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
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
            Icon(editorWidgetIcon, size: 15, color: colorScheme.onSurfaceVariant),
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
  }
}
