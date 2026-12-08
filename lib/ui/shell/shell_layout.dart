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
          gap: 0.0,
          items: [LayoutWidgetItem(id: 'w_sidebar', type: 'sidebar')],
        ),
        GroupContainer(
          id: 'shell_content',
          size: FlexSize(1.0, minExtent: 280.0),
          axis: LayoutAxis.vertical,
          mainAlignment: LayoutAlign.start,
          crossAlignment: LayoutCrossAlign.stretch,
          gap: 0.0,
          items: [LayoutWidgetItem(id: 'w_content', type: 'content')],
        ),
      ],
    ),
    GroupContainer(
      id: 'shell_player_bar',
      size: FixedSize(84.0, minExtent: 64.0, maxExtent: 140.0),
      axis: LayoutAxis.horizontal,
      mainAlignment: LayoutAlign.center,
      crossAlignment: LayoutCrossAlign.stretch,
      gap: 0.0,
      items: [LayoutWidgetItem(id: 'w_player_bar', type: 'playerBar')],
    ),
  ],
);
