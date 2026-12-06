import 'package:material_ui/material_ui.dart';

class const EditorBottomBar({super.key, final double height = 26.0}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: const Row(children: []),
    );
  }
}
