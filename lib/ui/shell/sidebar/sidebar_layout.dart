/// @docImport 'package:nordplayer/ui/shell/sidebar/sidebar.dart';
library;

import 'package:nordplayer/core/layout/layout.dart';

/// Dockable widget types available inside the [Sidebar].
enum SidebarWidgetType(final String label) {
  navLibrary('Library'),
  navArtists('Artists'),
  navAlbums('Albums'),
  navPlaylists('Playlists'),
  navSettings('Settings'),
  navLayoutEditor('Layout Editor');

  static SidebarWidgetType? tryFromName(String name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// Default Nordplayer sidebar layout:
/// - Top (1fr): Primary navigation items (Library, Artists, Albums, Playlists)
/// - Bottom (fit-content): Footer actions (Settings, Layout Editor)
const LayoutNode defaultSidebarLayout = SplitContainer(
  id: 'sb_root',
  name: 'Sidebar',
  axis: .vertical,
  spacing: 8.0,
  padding: .symmetric(horizontal: 8.0, vertical: 12.0),
  children: [
    GroupContainer(
      id: 'sb_nav',
      name: 'Navigation',
      size: FlexSize(1.0),
      axis: .vertical,
      mainAlignment: .start,
      crossAlignment: .stretch,
      spacing: 2.0,
      items: [
        LayoutWidgetItem(id: 'sb_w_library', type: 'navLibrary'),
        LayoutWidgetItem(id: 'sb_w_artists', type: 'navArtists'),
        LayoutWidgetItem(id: 'sb_w_albums', type: 'navAlbums'),
        LayoutWidgetItem(id: 'sb_w_playlists', type: 'navPlaylists'),
      ],
    ),
    GroupContainer(
      id: 'sb_footer',
      name: 'Footer',
      size: FitContentSize(),
      axis: .vertical,
      mainAlignment: .end,
      crossAlignment: .stretch,
      spacing: 2.0,
      items: [
        LayoutWidgetItem(id: 'sb_w_settings', type: 'navSettings'),
        LayoutWidgetItem(id: 'sb_w_layout_editor', type: 'navLayoutEditor'),
      ],
    ),
  ],
);
