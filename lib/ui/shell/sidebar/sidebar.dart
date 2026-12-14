import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_widgets.dart';

class const Sidebar({super.key}) extends ConsumerWidget {
  static const SidebarWidgetBuilder _widgetBuilder = SidebarWidgetBuilder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.sidebarLayout.provider);

    return AdaptiveSurface(
      elevation: .mid,
      child: LayoutTreeView(
        root: layoutRoot,
        widgetBuilder: _widgetBuilder.build,
        dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
      ),
    );
  }
}
