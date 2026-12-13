import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/ui/shared/popover.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_indicator.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_panel.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/window_control/breeze.dart';
import 'package:nordplayer/ui/shell/title_bar/window_control/windows11.dart';

// ====== Widget Builder ===========================================================================

/// Builds layout-managed [TitleBar] components.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so interacting with window controls
/// in preview mode cannot minimize, maximize, or close the live application window.
class const TitleBarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = TitleBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    return switch (widgetType) {
      TitleBarWidgetType.appLogo => IgnorePointer(
        ignoring: !ctx.isEditing,
        child: const TitleBarAppLogo(),
      ),
      TitleBarWidgetType.appTitle => _wrapFlexibleHorizontal(
        IgnorePointer(ignoring: !ctx.isEditing, child: const TitleBarAppTitle()),
        ctx,
      ),
      TitleBarWidgetType.performanceIndicator => _wrapFlexibleHorizontal(
        IgnorePointer(
          ignoring: !ctx.isEditing,
          child: TitleBarPerformanceIndicator(showPlaceholderWhenEmpty: ctx.isEditing),
        ),
        ctx,
      ),
      TitleBarWidgetType.performanceButton => const TitleBarPerformanceButton(),
      TitleBarWidgetType.windowControls => TitleBarWindowControls(interactive: !previewOnly),
    };
  }

  Widget _wrapFlexibleHorizontal(Widget child, LayoutWidgetRenderContext ctx) {
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: child) : child;
  }
}

// ====== Components ===============================================================================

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
    final metricsVisibility = ref.watch(appConfig.performance.metricsVisibility.provider);
    final perfMetrics = ref.watch(performanceMetricsProvider);
    final hasVisibleMetrics = PerformanceMetric.values.any((metric) {
      final isVisible = metricsVisibility[metric.key] ?? metric.defaultVisible;
      return isVisible && metric.isAvailable(perfMetrics);
    });
    if (hasVisibleMetrics) {
      return const RepaintBoundary(child: PerformanceIndicator());
    }

    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        '60 FPS',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'jetbrains_mono',
          fontSize: 11,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
        ),
      ),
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
