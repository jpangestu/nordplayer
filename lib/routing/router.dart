import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/layout_editor.dart';
import 'package:nordplayer/ui/library/library_view.dart';
import 'package:nordplayer/ui/shell/shell.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar.dart';
import 'package:nordplayer/ui/shell/window_backdrop.dart';

abstract final class Routes {
  static const libraryView = '/library';
  static const tracksView = '/tracks';
  static const playlistsView = '/playlists';
  static const albumsView = '/albums';
  static const artistsView = '/artists';
  static const layoutEditorView = '/layoutEditor';
}

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

final router = GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: Routes.libraryView,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => Shell(child: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.libraryView, builder: (context, state) => const LibraryView()),
          ],
        ),
      ],
    ),
    GoRoute(
      path: Routes.layoutEditorView,
      builder: (context, state) => const WindowBackdrop(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              TitleBar(),
              Expanded(child: LayoutEditor()),
            ],
          ),
        ),
      ),
    ),
  ],
);
