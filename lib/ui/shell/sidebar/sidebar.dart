import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

class const Sidebar({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AdaptiveSurface(
      elevation: .mid,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          TextButton(onPressed: () => context.go(Routes.libraryView), child: const Text('Library')),
          TextButton(
            onPressed: () => context.go(Routes.layoutEditorView),
            child: const Text('Layout Editor'),
          ),
        ],
      ),
    );
  }
}
