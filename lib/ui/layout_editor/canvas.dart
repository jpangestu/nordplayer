import 'package:material_ui/material_ui.dart';

class const EditorCanvas({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(color: colorScheme.surface, child: const SizedBox.shrink());
  }
}
