import 'package:app_performance_monitor/app_performance_monitor.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:app_performance_monitor/app_performance_monitor.dart'
    show FrameSample, PerformanceMetrics;

/// Individual metrics surfaced in the title bar readout and performance panel.
enum const PerformanceMetric(
  final String label, {
  final bool defaultVisible = false,
  final bool isSubRow = false,
}) {
  frameRate('Frame Rate', defaultVisible: true),
  frameTime('Frame Latency', defaultVisible: true),
  uiTime('UI Build', isSubRow: true),
  rasterTime('GPU Raster', isSubRow: true),
  averageFrameTime('Avg Frame Time'),
  p95FrameTime('P95 Frame Time'),
  p99FrameTime('P99 Frame Time'),
  maxFrameTime('Slowest Frame'),
  jankFrames('Jank Frames'),
  cpuUsage('CPU Usage', defaultVisible: true),
  gpuUsage('GPU Usage', defaultVisible: true),
  gpuVram('GPU VRAM'),
  gpuShared('GPU Shared'),
  ramPrivate('RAM (Private)'),
  ramRss('RAM (RSS)', defaultVisible: true),
  ramPeakRss('RAM (Peak RSS)'),
  ramCommitted('RAM (Committed)'),
  ramTotal('System RAM Total'),
  ioRead('I/O Read'),
  ioWrite('I/O Write'),
  imageCache('Image Cache'),
  timeToFirstFrame('First Frame'),
  uptime('Uptime');

  /// Formats this metric for display.
  ///
  /// When [compact] is `true`, uses concise self-labeling values suited for the
  /// title bar readout; otherwise formats for a labeled panel row.
  String format(PerformanceMetrics metrics, {bool compact = false}) {
    final frames = metrics.frames;
    final resources = metrics.resources;
    final gpu = resources?.gpu;
    final memory = resources?.memory;
    final io = resources?.io;
    final cache = metrics.imageCache;
    final startup = metrics.startup;

    return switch (this) {
      frameRate =>
        frames == null
            ? '-'
            : compact
            ? '${frames.fps.round()} FPS'
            : '${frames.fps.round()} / ${frames.refreshRateHz.round()} Hz',
      frameTime =>
        frames == null ? '-' : '${(frames.latest?.totalMs ?? 0.0).toStringAsFixed(1)} ms',
      uiTime => frames == null ? '-' : '${(frames.latest?.uiMs ?? 0.0).toStringAsFixed(1)} ms',
      rasterTime =>
        frames == null ? '-' : '${(frames.latest?.rasterMs ?? 0.0).toStringAsFixed(1)} ms',
      averageFrameTime => frames == null ? '-' : '${frames.avgTotalMs.toStringAsFixed(1)} ms',
      p95FrameTime => frames == null ? '-' : '${frames.p95TotalMs.toStringAsFixed(1)} ms',
      p99FrameTime => frames == null ? '-' : '${frames.p99TotalMs.toStringAsFixed(1)} ms',
      maxFrameTime => frames == null ? '-' : '${frames.maxTotalMs.toStringAsFixed(1)} ms',
      jankFrames =>
        frames == null
            ? '-'
            : (compact ? '${frames.jankFrameCount} jank' : '${frames.jankFrameCount}'),
      cpuUsage => resources == null ? '-' : '${resources.cpuUsagePercent.toStringAsFixed(1)}%',
      gpuUsage => gpu == null ? '-' : '${gpu.usagePercent.toStringAsFixed(1)}%',
      gpuVram => gpu?.vram.format() ?? '-',
      gpuShared => gpu?.shared.format() ?? '-',
      ramPrivate => memory?.private.format() ?? '-',
      ramRss => memory?.rss.format() ?? '-',
      ramPeakRss => memory?.peakRss.format() ?? '-',
      ramCommitted => memory?.committed.format() ?? '-',
      ramTotal => memory?.totalSystem.format() ?? '-',
      ioRead =>
        io == null
            ? '-'
            : compact
            ? 'R ${io.readPerSec.format()}/s'
            : '${io.readPerSec.format()}/s (${io.totalRead.format()})',
      ioWrite =>
        io == null
            ? '-'
            : compact
            ? 'W ${io.writePerSec.format()}/s'
            : '${io.writePerSec.format()}/s (${io.totalWrite.format()})',
      imageCache =>
        cache == null
            ? '-'
            : '${cache.usedMemory.format()} (${cache.imageCount}/${cache.maxImageCount})',
      timeToFirstFrame => switch (startup?.timeToFirstFrameMs) {
        final ms? => '${ms.toStringAsFixed(0)} ms',
        null => '-',
      },
      uptime => startup == null ? '-' : _formatUptime(startup.uptimeMs),
    };
  }

  /// Whether this metric has data available on the current platform and snapshot.
  bool isAvailable(PerformanceMetrics metrics) => switch (this) {
    frameRate ||
    frameTime ||
    uiTime ||
    rasterTime ||
    averageFrameTime ||
    p95FrameTime ||
    p99FrameTime ||
    maxFrameTime ||
    jankFrames => metrics.frames != null,
    cpuUsage ||
    ramPrivate ||
    ramRss ||
    ramPeakRss ||
    ramCommitted ||
    ramTotal => metrics.resources != null,
    gpuUsage || gpuVram || gpuShared => metrics.resources?.gpu != null,
    ioRead || ioWrite => metrics.resources?.io != null,
    imageCache => metrics.imageCache != null,
    timeToFirstFrame => metrics.startup?.timeToFirstFrameMs != null,
    uptime => metrics.startup != null,
  };

  static String _formatUptime(double uptimeMs) {
    if (uptimeMs < 59_950.0) {
      return '${(uptimeMs / 1000.0).toStringAsFixed(1)} s';
    }
    final totalSeconds = (uptimeMs / 1000.0).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }
}

/// Live performance and OS resource metrics streamed from [AppPerformanceMonitor].
final performanceMetricsProvider =
    NotifierProvider.autoDispose<PerformanceMetricsNotifier, PerformanceMetrics>(
      PerformanceMetricsNotifier.new,
    );

/// Manages the [AppPerformanceMonitor] stream subscription and reset actions.
class PerformanceMetricsNotifier extends Notifier<PerformanceMetrics> {
  static const Duration _interval = Duration(milliseconds: kDebugMode || kProfileMode ? 500 : 1000);

  @override
  PerformanceMetrics build() {
    final monitor = AppPerformanceMonitor.instance;
    // Subscribe before taking the initial snapshot so frame collection is owned by the stream
    // lifecycle and automatically stops when all listeners cancel.
    final subscription = monitor
        .stream(interval: _interval, emitImmediately: false)
        .listen((metrics) => state = metrics);

    ref.onDispose(subscription.cancel);

    return monitor.snapshot();
  }

  /// Resets frame history and OS resource sampling baselines.
  void resetStats() {
    final monitor = AppPerformanceMonitor.instance;
    monitor.reset();
    state = monitor.snapshot();
  }
}
