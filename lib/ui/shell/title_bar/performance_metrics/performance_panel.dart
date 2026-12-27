import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';

/// Popover panel showing live performance metrics, a frame-time chart, and readout toggles.
class const PerformancePanel({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<PerformancePanel> createState() => _PerformancePanelState();
}

class _PerformancePanelState extends ConsumerState<PerformancePanel> {
  bool _isInEditMode = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final appConfig = ref.watch(appConfigProvider);
    final metricsVisibility = ref.watch(appConfig.performanceMetrics.metricsVisibility.provider);
    final metrics = ref.watch(performanceMetricsProvider);
    final dividerColor = colorScheme.outlineVariant.withValues(alpha: 0.4);

    Widget buildRow(PerformanceMetric metric) {
      final isVisible = metricsVisibility[metric.name] ?? metric.defaultVisible;
      return _MetricRow(
        metric: metric,
        metrics: metrics,
        isVisible: isVisible,
        onToggle: _isInEditMode
            ? () {
                appConfig.performanceMetrics.metricsVisibility.value = {
                  ...appConfig.performanceMetrics.metricsVisibility.value,
                  metric.name: !isVisible,
                };
              }
            : null,
      );
    }

    final sections = <List<Widget>>[
      if (metrics.frames case final frames?)
        [
          buildRow(.frameRate),
          buildRow(.frameTime),
          buildRow(.uiTime),
          buildRow(.rasterTime),
          buildRow(.averageFrameTime),
          buildRow(.p95FrameTime),
          buildRow(.p99FrameTime),
          buildRow(.maxFrameTime),
          buildRow(.jankFrames),
          const SizedBox(height: 6),
          RepaintBoundary(
            child: Container(
              height: 32,
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colorScheme.onSurface.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(4),
              ),
              child: CustomPaint(
                painter: _FrameHistoryPainter(
                  history: frames.history,
                  budgetMs: frames.frameBudgetMs,
                  okColor: colorScheme.primary.withValues(alpha: 0.8),
                  jankColor: colorScheme.error.withValues(alpha: 0.9),
                  budgetLineColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                ),
              ),
            ),
          ),
        ],
      if (metrics.resources case final resources?)
        [
          buildRow(.cpuUsage),
          if (resources.gpu != null) ...[
            buildRow(.gpuUsage),
            buildRow(.gpuVram),
            buildRow(.gpuShared),
          ],
          buildRow(.ramPrivate),
          buildRow(.ramRss),
          buildRow(.ramPeakRss),
          buildRow(.ramCommitted),
          buildRow(.ramTotal),
          if (resources.io != null) ...[buildRow(.ioRead), buildRow(.ioWrite)],
        ],
      if (metrics.imageCache != null) [buildRow(.imageCache)],
      if (metrics.startup case final startup?)
        [if (startup.timeToFirstFrameMs != null) buildRow(.timeToFirstFrame), buildRow(.uptime)],
    ];

    return Container(
      padding: const .only(left: 16, right: 16, top: 4, bottom: 12),
      width: _isInEditMode ? 296 : 280,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'PERFORMANCE METRICS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              IconButton(
                visualDensity: .compact,
                tooltip: _isInEditMode ? 'Done editing' : 'Edit readout metrics',
                onPressed: () => setState(() => _isInEditMode = !_isInEditMode),
                icon: Icon(
                  LucideIcons.settings2,
                  color: _isInEditMode ? colorScheme.primary : null,
                ),
                iconSize: 14,
              ),
              IconButton(
                visualDensity: .compact,
                tooltip: 'Reset stats',
                onPressed: () => ref.read(performanceMetricsProvider.notifier).resetStats(),
                icon: const Icon(LucideIcons.rotateCcw),
                iconSize: 14,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < sections.length; i++) ...[
                    if (i > 0) Divider(height: 14, thickness: 1, color: dividerColor),
                    ...sections[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class const _MetricRow({
  required final PerformanceMetric metric,
  required final PerformanceMetrics metrics,
  final bool isVisible = false,
  final VoidCallback? onToggle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final labelColor = metric.isSubRow
        ? colorScheme.onSurfaceVariant.withValues(alpha: 0.8)
        : colorScheme.onSurfaceVariant;
    final valueColor = metric.isSubRow
        ? colorScheme.onSurface.withValues(alpha: 0.9)
        : colorScheme.onSurface;
    final verticalPadding = metric.isSubRow ? 1.5 : 3.0;

    return Padding(
      padding: .only(
        left: metric.isSubRow ? 8.0 : 0.0,
        top: verticalPadding,
        bottom: verticalPadding,
      ),
      child: Row(
        children: [
          if (onToggle != null) ...[
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onToggle,
                child: Icon(isVisible ? LucideIcons.eye : LucideIcons.eyeClosed, size: 11),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              metric.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (metric.isSubRow ? theme.textTheme.bodySmall : theme.textTheme.labelLarge)
                  ?.copyWith(fontWeight: FontWeight.w400, color: labelColor),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            metric.format(metrics),
            style: TextStyle(
              fontFamily: 'jetbrains_mono',
              fontSize: metric.isSubRow ? 11 : 12,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class const _FrameHistoryPainter({
  required final List<FrameSample> history,
  required final double budgetMs,
  required final Color okColor,
  required final Color jankColor,
  required final Color budgetLineColor,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final maxMs = budgetMs * 2.0;
    final budgetY = size.height / 2;

    final budgetPaint = Paint()
      ..color = budgetLineColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, budgetY), Offset(size.width, budgetY), budgetPaint);

    if (history.isEmpty) return;

    final barWidth = size.width / history.length;
    final drawWidth = barWidth > 1.5 ? barWidth - 0.5 : barWidth;
    final okPaint = Paint()..color = okColor;
    final jankPaint = Paint()..color = jankColor;

    for (var i = 0; i < history.length; i++) {
      final sample = history[i];
      final fraction = (sample.totalMs / maxMs).clamp(0.0, 1.0);
      final barHeight = fraction * size.height;
      final rect = Rect.fromLTWH(i * barWidth, size.height - barHeight, drawWidth, barHeight);
      canvas.drawRect(rect, sample.isJank(budgetMs) ? jankPaint : okPaint);
    }
  }

  @override
  bool shouldRepaint(_FrameHistoryPainter oldDelegate) =>
      oldDelegate.history != history ||
      oldDelegate.budgetMs != budgetMs ||
      oldDelegate.okColor != okColor ||
      oldDelegate.jankColor != jankColor ||
      oldDelegate.budgetLineColor != budgetLineColor;
}
