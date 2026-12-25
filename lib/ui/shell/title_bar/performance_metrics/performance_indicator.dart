import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';

class const PerformanceIndicator({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appConfig = ref.watch(appConfigProvider);
    final metricsVisibility = ref.watch(appConfig.performanceMetrics.metricsVisibility.provider);
    final perfMetrics = ref.watch(performanceMetricsProvider);

    final visibleMetrics = PerformanceMetric.values.where((metric) {
      final isVisible = metricsVisibility[metric.key] ?? metric.defaultVisible;
      return isVisible && metric.isAvailable(perfMetrics);
    });

    if (visibleMetrics.isEmpty) {
      return const SizedBox.shrink();
    }

    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final color = isFocused ? colorScheme.onSurface : colorScheme.onSurface.withValues(alpha: 0.5);
    final text = visibleMetrics.map((metric) => metric.format(perfMetrics)).join(' | ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: 'jetbrains_mono', fontSize: 11, color: color),
      ),
    );
  }
}
