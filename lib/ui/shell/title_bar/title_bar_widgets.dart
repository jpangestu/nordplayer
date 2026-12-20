import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/ui/shared/popover.dart';
import 'package:nordplayer/ui/shell/title_bar/background_tasks/background_tasks_panel.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_indicator.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_panel.dart';
import 'package:nordplayer/ui/shell/title_bar/window_control/breeze.dart';
import 'package:nordplayer/ui/shell/title_bar/window_control/windows11.dart';

class const TitleBarAppLogo({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final color = isFocused ? colorScheme.onSurface : colorScheme.onSurface.withValues(alpha: 0.5);

    return SvgPicture.asset(
      'assets/icons/nordplayer_logo_white_transparent.svg',
      width: 20,
      height: 20,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

class const TitleBarAppTitle({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final color = isFocused ? colorScheme.onSurface : colorScheme.onSurface.withValues(alpha: 0.5);

    return Text(
      'Nordplayer',
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'inter',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }
}

class const TitleBarPerformanceIndicator({super.key, final bool showPlaceholderWhenEmpty = false})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!showPlaceholderWhenEmpty) {
      return const RepaintBoundary(child: PerformanceIndicator());
    }

    final appConfig = ref.watch(appConfigProvider);
    final metricsVisibility = ref.watch(appConfig.performanceMetrics.metricsVisibility.provider);
    final perfMetrics = ref.watch(performanceMetricsProvider);
    final hasVisibleMetrics = PerformanceMetric.values.any((metric) {
      final isVisible = metricsVisibility[metric.key] ?? metric.defaultVisible;
      return isVisible && metric.isAvailable(perfMetrics);
    });

    return hasVisibleMetrics
        ? const RepaintBoundary(child: PerformanceIndicator())
        : const SizedBox.shrink();
  }
}

class const TitleBarBackgroundTasksButton({super.key, final bool showWhenEmpty = false})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(backgroundTasksProvider);
    if (tasks.isEmpty && !showWhenEmpty) {
      return const SizedBox.shrink();
    }

    var isRunning = false;
    var hasFailed = false;
    var hasIndeterminate = false;
    var processed = 0;
    var total = 0;
    for (final task in tasks) {
      switch (task.status) {
        case BackgroundTaskStatus.running:
          isRunning = true;
          if (task.isIndeterminate) hasIndeterminate = true;
          processed += task.processed;
          total += task.total;
        case BackgroundTaskStatus.failed:
          hasFailed = true;
        case BackgroundTaskStatus.completed:
          break;
      }
    }

    final double? progress = isRunning
        ? (!hasIndeterminate && total > 0 ? (processed / total).clamp(0.0, 1.0) : null)
        : 1.0;

    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final baseColor = hasFailed && !isRunning
        ? colorScheme.error
        : tasks.isNotEmpty
        ? colorScheme.primary
        : colorScheme.onSurface;
    final accentColor = baseColor.withValues(alpha: isFocused ? 1.0 : 0.5);

    final centerIcon = isRunning
        ? _SpinningSyncIcon(color: accentColor)
        : Icon(hasFailed ? LucideIcons.x : LucideIcons.check, size: 10, color: accentColor);

    final indicator = RepaintBoundary(
      child: SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 1.8,
                color: accentColor,
                backgroundColor: isRunning ? colorScheme.onSurface.withValues(alpha: 0.12) : null,
              ),
            ),
            centerIcon,
          ],
        ),
      ),
    );

    return Popover(
      anchorWidget: indicator,
      preferredAlignment: .center,
      offset: const Offset(0, 0),
      popoverBuilder: (context, controller) => BackgroundTasksPanel(controller: controller),
    );
  }
}

class const _SpinningSyncIcon({required final Color color}) extends StatefulWidget {
  @override
  State<_SpinningSyncIcon> createState() => _SpinningSyncIconState();
}

class _SpinningSyncIconState extends State<_SpinningSyncIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Icon(LucideIcons.refreshCw, size: 9.5, color: widget.color),
    );
  }
}

class const TitleBarPerformanceButton({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFocused = ref.watch(isWindowFocusedProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final color = isFocused ? colorScheme.onSurface : colorScheme.onSurface.withValues(alpha: 0.5);

    return Popover(
      anchorWidget: SizedBox(
        width: 24,
        height: 24,
        child: Center(child: Icon(LucideIcons.monitorActivity, size: 14, color: color)),
      ),
      preferredAlignment: .center,
      offset: const Offset(0, 0),
      popoverBuilder: (context, controller) => const PerformancePanel(),
    );
  }
}

class const TitleBarWindowControls({super.key, final bool interactive = true})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final controls = Platform.isLinux
        ? const BreezeWindowControl()
        : const Windows11WindowControl();

    if (interactive) return controls;
    return IgnorePointer(child: controls);
  }
}
