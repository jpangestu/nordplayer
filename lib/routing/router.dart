import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/albums/albums_view.dart';
import 'package:nordplayer/ui/artists/artists_view.dart';
import 'package:nordplayer/ui/layout_editor/layout_editor.dart';
import 'package:nordplayer/ui/library/library_view.dart';
import 'package:nordplayer/ui/now_playing/now_playing_view.dart';
import 'package:nordplayer/ui/playlists/playlists_view.dart';
import 'package:nordplayer/ui/settings/settings_view.dart';
import 'package:nordplayer/ui/shell/shell.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar.dart';

abstract final class Routes {
  static const libraryView = '/library';
  static const tracksView = '/tracks';
  static const playlistsView = '/playlists';
  static const albumsView = '/albums';
  static const artistsView = '/artists';
  static const settingsView = '/settings';
  static const layoutEditorView = '/layoutEditor';
  static const nowPlayingView = '/nowPlaying';
}

String _resolveReturnLocation(Object? extra) {
  if (extra is String &&
      extra.isNotEmpty &&
      extra != Routes.layoutEditorView &&
      extra != Routes.nowPlayingView) {
    return extra;
  }
  return Routes.libraryView;
}

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

final router = GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: Routes.libraryView,
  routes: [
    StatefulShellRoute.indexedStack(
      pageBuilder: (context, state, navigationShell) => NoTransitionPage(
        key: state.pageKey,
        child: Shell(child: navigationShell),
      ),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.libraryView, builder: (context, state) => const LibraryView()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.artistsView, builder: (context, state) => const ArtistsView()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.albumsView, builder: (context, state) => const AlbumsView()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.playlistsView, builder: (context, state) => const PlaylistsView()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.settingsView, builder: (context, state) => const SettingsView()),
          ],
        ),
      ],
    ),
    GoRoute(
      path: Routes.layoutEditorView,
      pageBuilder: (context, state) {
        final returnLocation = _resolveReturnLocation(state.extra);
        return NoTransitionPage(
          key: state.pageKey,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                const TitleBar(),
                Expanded(child: LayoutEditor(returnLocation: returnLocation)),
              ],
            ),
          ),
        );
      },
    ),
    GoRoute(
      path: Routes.nowPlayingView,
      pageBuilder: (context, state) {
        final returnLocation = _resolveReturnLocation(state.extra);
        return NoTransitionPage(
          key: state.pageKey,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                const TitleBar(),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
                Expanded(child: NowPlayingView(returnLocation: returnLocation)),
              ],
            ),
          ),
        );
      },
    ),
  ],
);
