import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';

class PerformanceIndicator extends ConsumerWidget {
  const PerformanceIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appConfig = ref.watch(appConfigProvider);
    final metricsVisibility = ref.watch(appConfig.performance.metricsVisibility.provider);
    final perfMetrics = ref.watch(performanceMetricsProvider);

    final visibleMetrics = PerformanceMetric.values.where((metric) {
      final isVisible = metricsVisibility[metric.key] ?? metric.defaultVisible;
      return isVisible && metric.isAvailable(perfMetrics);
    });

    if (visibleMetrics.isEmpty) {
      return const SizedBox.shrink();
    }

    final text = visibleMetrics.map((metric) => metric.format(perfMetrics)).join(' | ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: 'jetbrains_mono', fontSize: 11),
      ),
    );
  }
}
