import 'package:nordplayer/core/layout/layout.dart';

/// Dockable panel types available inside the main [Shell].
enum const ShellPanelType(final String label) {
  sidebar('Sidebar'),
  content('Main Content'),
  playerBar('Player Bar');

  static ShellPanelType? tryFromName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Default height of the Player Bar pane in [defaultShellLayout].
const double defaultPlayerBarHeight = 84.0;

/// Resolves the Player Bar pane's fixed height from [shellRoot], falling back to
/// [defaultPlayerBarHeight] if the panel is absent or not fixed-height.
double resolvePlayerBarHeight(LayoutNode shellRoot) {
  GroupContainer? findPlayerBarGroup(LayoutNode node) {
    return switch (node) {
      GroupContainer(:final items) =>
        items.any((i) => i.type == ShellPanelType.playerBar.name) ? node : null,
      SplitContainer(:final children) =>
        children.map(findPlayerBarGroup).whereType<GroupContainer>().firstOrNull,
    };
  }

  final group = findPlayerBarGroup(shellRoot);
  if (group == null) return defaultPlayerBarHeight;

  final path = LayoutOps.pathTo(shellRoot, group.id);
  for (var i = path.length - 1; i >= 1; i--) {
    final parent = path[i - 1];
    final child = path[i];
    if (parent is SplitContainer && parent.axis == LayoutAxis.vertical) {
      if (child.size case FixedSize(:final pixels, :final minExtent, :final maxExtent)) {
        return pixels.clamp(minExtent, maxExtent ?? double.infinity);
      }
      break;
    }
  }
  return defaultPlayerBarHeight;
}

/// Default Nordplayer shell layout: Sidebar (300px) + Main Content above, Player Bar below.
const LayoutNode defaultShellLayout = SplitContainer(
  id: 'shell_root',
  axis: LayoutAxis.vertical,
  children: [
    SplitContainer(
      id: 'shell_body',
      size: FlexSize(1.0, minExtent: 16.0),
      axis: LayoutAxis.horizontal,
      children: [
        GroupContainer(
          id: 'shell_sidebar',
          size: FixedSize(300.0, minExtent: 180.0, maxExtent: 480.0),
          axis: LayoutAxis.vertical,
          mainAlignment: LayoutAlign.start,
          crossAlignment: LayoutCrossAlign.stretch,
          spacing: 0.0,
          items: [LayoutWidgetItem(id: 'w_sidebar', type: 'sidebar')],
        ),
        GroupContainer(
          id: 'shell_content',
          size: FlexSize(1.0, minExtent: 280.0),
          axis: LayoutAxis.vertical,
          mainAlignment: LayoutAlign.start,
          crossAlignment: LayoutCrossAlign.stretch,
          spacing: 0.0,
          items: [LayoutWidgetItem(id: 'w_content', type: 'content')],
        ),
      ],
    ),
    GroupContainer(
      id: 'shell_player_bar',
      size: FixedSize(defaultPlayerBarHeight, minExtent: 64.0, maxExtent: 140.0),
      axis: LayoutAxis.horizontal,
      mainAlignment: LayoutAlign.center,
      crossAlignment: LayoutCrossAlign.stretch,
      spacing: 0.0,
      items: [LayoutWidgetItem(id: 'w_player_bar', type: 'playerBar')],
    ),
  ],
);
