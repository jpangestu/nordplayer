import 'package:material_ui/material_ui.dart' show EdgeInsets;
import 'package:nordplayer/core/layout/layout.dart';

/// Dockable widget types available inside the [Sidebar].
enum const SidebarWidgetType(final String label) {
  navLibrary('Library'),
  navArtists('Artists'),
  navAlbums('Albums'),
  navPlaylists('Playlists'),
  navSettings('Settings'),
  navLayoutEditor('Layout Editor');

  static SidebarWidgetType? tryFromName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Default Nordplayer sidebar layout:
/// - Top (1fr): Primary navigation items (Library, Artists, Albums, Playlists)
/// - Bottom (fit-content): Footer actions (Settings, Layout Editor)
const LayoutNode defaultSidebarLayout = SplitContainer(
  id: 'sb_root',
  name: 'Sidebar',
  axis: LayoutAxis.vertical,
  spacing: 8.0,
  padding: EdgeInsets.all(10.0),
  children: [
    GroupContainer(
      id: 'sb_nav',
      name: 'Navigation',
      size: FlexSize(1.0, minExtent: 0.0),
      axis: LayoutAxis.vertical,
      mainAlignment: LayoutAlign.start,
      crossAlignment: LayoutCrossAlign.stretch,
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
      axis: LayoutAxis.vertical,
      mainAlignment: LayoutAlign.end,
      crossAlignment: LayoutCrossAlign.stretch,
      spacing: 2.0,
      items: [
        LayoutWidgetItem(id: 'sb_w_settings', type: 'navSettings'),
        LayoutWidgetItem(id: 'sb_w_layout_editor', type: 'navLayoutEditor'),
      ],
    ),
  ],
);
