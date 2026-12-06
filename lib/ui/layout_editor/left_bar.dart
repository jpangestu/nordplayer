import 'package:material_ui/material_ui.dart';

class const EditorLeftBar({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(color: colorScheme.surfaceContainerLow, child: const SizedBox.shrink());
  }
}
