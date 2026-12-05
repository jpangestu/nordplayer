import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

class const Sidebar({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const AdaptiveSurface(elevation: .mid, child: Placeholder());
  }
}
