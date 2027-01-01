import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/left_bar/tree_panel.dart';
import 'package:nordplayer/ui/layout_editor/left_bar/widgets_panel.dart';

/// Dock switcher hosting the layout editor's Tree View and Widgets panels.
class const EditorLeftBar({super.key, required final EditorLeftPanel activePanel})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surfaceContainerLow,
      child: IndexedStack(
        index: activePanel.index,
        children: [
          ExcludeFocus(
            excluding: activePanel != .tree,
            child: EditorTreePanel(isActive: activePanel == .tree),
          ),
          const EditorWidgetsPanel(),
        ],
      ),
    );
  }
}
