import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';

/// Compact inline readout of enabled performance metrics in the title bar.
class const PerformanceIndicator({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appConfig = ref.watch(appConfigProvider);
    final metricsVisibility = ref.watch(appConfig.performanceMetrics.metricsVisibility.provider);

    final enabledMetrics = [
      for (final metric in PerformanceMetric.values)
        if (metricsVisibility[metric.name] ?? metric.defaultVisible) metric,
    ];
    if (enabledMetrics.isEmpty) {
      return const SizedBox.shrink();
    }

    final metrics = ref.watch(performanceMetricsProvider);
    final visibleMetrics = enabledMetrics.where((metric) => metric.isAvailable(metrics));
    if (visibleMetrics.isEmpty) {
      return const SizedBox.shrink();
    }

    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final color = isFocused ? colorScheme.onSurface : colorScheme.onSurface.withValues(alpha: 0.5);
    final text = visibleMetrics.map((metric) => metric.format(metrics, compact: true)).join(' | ');

    return Padding(
      padding: const .symmetric(horizontal: 6),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'jetbrains_mono',
          fontSize: 11,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
