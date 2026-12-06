import 'package:material_ui/material_ui.dart';

class const EditorRightBar({super.key, final double width = 240.0}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(left: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: const SizedBox.shrink(),
    );
  }
}
