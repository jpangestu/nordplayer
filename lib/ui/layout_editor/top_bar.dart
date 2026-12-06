import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/routing/router.dart';

class const EditorTopBar({super.key, final double height = 44.0}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      child: Row(
        children: [
          const Spacer(),
          IconButton(
            icon: Icon(LucideIcons.x, size: 16, color: colorScheme.primary),
            onPressed: () => context.go(Routes.libraryView),
          ),
        ],
      ),
    );
  }
}
