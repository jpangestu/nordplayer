import 'dart:async';

import 'package:app_performance_monitor/app_performance_monitor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_indicator.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_panel.dart';
import 'package:typed_config/typed_config.dart';

final class _MockAppPerformanceMonitor extends AppPerformanceMonitor {
  _MockAppPerformanceMonitor(this.currentSnapshot) : super.base() {
    _controller = StreamController<PerformanceMetrics>.broadcast(
      onListen: () {
        events.add('listen');
        activeListeners++;
      },
      onCancel: () {
        events.add('cancel');
        activeListeners--;
      },
    );
  }

  PerformanceMetrics currentSnapshot;
  final List<String> events = [];
  int activeListeners = 0;

  late final StreamController<PerformanceMetrics> _controller;

  @override
  PerformanceMetrics snapshot() {
    events.add('snapshot');
    return currentSnapshot;
  }

  @override
  Stream<PerformanceMetrics> stream({
    Duration interval = const Duration(milliseconds: 500),
    bool emitImmediately = true,
  }) {
    events.add('stream(emitImmediately:$emitImmediately)');
    return _controller.stream;
  }

  void emit(PerformanceMetrics next) {
    currentSnapshot = next;
    _controller.add(next);
  }

  @override
  void reset() => events.add('reset');

  @override
  void dispose() => unawaited(_controller.close());
}

PerformanceMetrics _snapshot({
  double fps = 60.0,
  double uptimeMs = 45_200.0,
  double? timeToFirstFrameMs = 320.0,
  bool includeResources = true,
  bool includeGpu = true,
  bool includeIo = true,
}) {
  return PerformanceMetrics(
    timestamp: DateTime.utc(2026, 12, 27, 9),
    frames: FrameMetrics(
      fps: fps,
      refreshRateHz: 120.0,
      avgUiMs: 2.1,
      avgRasterMs: 4.3,
      avgTotalMs: 6.4,
      p95TotalMs: 10.5,
      p99TotalMs: 14.2,
      maxTotalMs: 18.7,
      jankFrameCount: 2,
      history: const [
        FrameSample(uiMs: 1.5, rasterMs: 3.0, totalMs: 4.5),
        FrameSample(uiMs: 3.2, rasterMs: 5.2, totalMs: 8.4),
      ],
    ),
    resources: includeResources
        ? ResourceMetrics(
            timestamp: DateTime.utc(2026, 12, 27, 9),
            cpuUsagePercent: 4.5,
            gpu: includeGpu
                ? const GpuMetrics(
                    usagePercent: 12.3,
                    vram: ByteSize(128 * 1024 * 1024),
                    shared: ByteSize(32 * 1024 * 1024),
                  )
                : null,
            memory: const MemoryMetrics(
              private: ByteSize(100 * 1024 * 1024),
              rss: ByteSize(150 * 1024 * 1024),
              peakRss: ByteSize(256 * 1024 * 1024),
              committed: ByteSize(200 * 1024 * 1024),
              totalSystem: ByteSize(16 * 1024 * 1024 * 1024),
            ),
            io: includeIo
                ? const IoMetrics(
                    readPerSec: ByteSize(2 * 1024 * 1024),
                    writePerSec: ByteSize(512 * 1024),
                    totalRead: ByteSize(10 * 1024 * 1024),
                    totalWrite: ByteSize(4 * 1024 * 1024),
                  )
                : null,
          )
        : null,
    imageCache: const ImageCacheMetrics(
      imageCount: 3,
      maxImageCount: 12,
      usedMemory: ByteSize(4 * 1024 * 1024),
      maxMemory: ByteSize(8 * 1024 * 1024),
      liveImageCount: 2,
      pendingImageCount: 1,
    ),
    startup: StartupMetrics(
      processStartTime: DateTime.utc(2026, 12, 27, 8, 59),
      timeToFirstFrameMs: timeToFirstFrameMs,
      uptimeMs: uptimeMs,
    ),
  );
}

void main() {
  late AppPerformanceMonitor originalMonitor;
  late _MockAppPerformanceMonitor mockMonitor;

  setUp(() {
    originalMonitor = AppPerformanceMonitor.instance;
    mockMonitor = _MockAppPerformanceMonitor(_snapshot());
    AppPerformanceMonitor.instance = mockMonitor;
  });

  tearDown(() {
    mockMonitor.dispose();
    AppPerformanceMonitor.instance = originalMonitor;
  });

  group('PerformanceMetric', () {
    test('formats compact vs detailed values, uptime boundaries, and null fallbacks', () {
      final metrics = _snapshot();

      expect(PerformanceMetric.frameRate.format(metrics, compact: true), '60 FPS');
      expect(PerformanceMetric.frameRate.format(metrics), '60 / 120 Hz');
      expect(PerformanceMetric.jankFrames.format(metrics, compact: true), '2 jank');
      expect(PerformanceMetric.jankFrames.format(metrics), '2');
      expect(PerformanceMetric.ioRead.format(metrics, compact: true), 'R 2.0 MB/s');
      expect(PerformanceMetric.ioRead.format(metrics), '2.0 MB/s (10.0 MB)');
      expect(PerformanceMetric.ioWrite.format(metrics, compact: true), 'W 512.0 KB/s');
      expect(PerformanceMetric.ioWrite.format(metrics), '512.0 KB/s (4.0 MB)');
      expect(PerformanceMetric.imageCache.format(metrics), '4.0 MB (3/12)');

      expect(PerformanceMetric.uptime.format(_snapshot(uptimeMs: 45_200)), '45.2 s');
      expect(PerformanceMetric.uptime.format(_snapshot(uptimeMs: 59_990)), '1m 00s');
      expect(PerformanceMetric.uptime.format(_snapshot(uptimeMs: 125_000)), '2m 05s');
      expect(PerformanceMetric.uptime.format(_snapshot(uptimeMs: 3_840_000)), '1h 04m');

      final empty = PerformanceMetrics(timestamp: DateTime.utc(2026, 12, 27, 9));
      for (final metric in PerformanceMetric.values) {
        expect(metric.format(empty), '-');
        expect(metric.format(empty, compact: true), '-');
      }
    });

    test('reports availability accurately when optional metric groups are null', () {
      final noResources = _snapshot(includeResources: false, timeToFirstFrameMs: null);
      expect(PerformanceMetric.values.where((m) => m.isAvailable(noResources)).toList(), [
        PerformanceMetric.frameRate,
        PerformanceMetric.frameTime,
        PerformanceMetric.uiTime,
        PerformanceMetric.rasterTime,
        PerformanceMetric.averageFrameTime,
        PerformanceMetric.p95FrameTime,
        PerformanceMetric.p99FrameTime,
        PerformanceMetric.maxFrameTime,
        PerformanceMetric.jankFrames,
        PerformanceMetric.imageCache,
        PerformanceMetric.uptime,
      ]);

      final noGpuOrIo = _snapshot(includeGpu: false, includeIo: false);
      expect(PerformanceMetric.cpuUsage.isAvailable(noGpuOrIo), isTrue);
      expect(PerformanceMetric.gpuUsage.isAvailable(noGpuOrIo), isFalse);
      expect(PerformanceMetric.gpuVram.isAvailable(noGpuOrIo), isFalse);
      expect(PerformanceMetric.ioRead.isAvailable(noGpuOrIo), isFalse);
      expect(PerformanceMetric.ioWrite.isAvailable(noGpuOrIo), isFalse);
    });
  });

  group('performanceMetricsProvider', () {
    test('subscribes before snapshot, receives updates, resets, and disposes cleanly', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final sub = container.listen(performanceMetricsProvider, (_, _) {});
      expect(sub.read().frames?.fps, 60.0);
      expect(mockMonitor.events, ['stream(emitImmediately:false)', 'listen', 'snapshot']);
      expect(mockMonitor.activeListeners, 1);

      mockMonitor.emit(_snapshot(fps: 118.0));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(performanceMetricsProvider).frames?.fps, 118.0);

      mockMonitor.currentSnapshot = _snapshot(fps: 0.0);
      container.read(performanceMetricsProvider.notifier).resetStats();
      expect(mockMonitor.events.where((e) => e == 'reset'), hasLength(1));
      expect(container.read(performanceMetricsProvider).frames?.fps, 0.0);

      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(mockMonitor.activeListeners, 0);
    });
  });

  group('PerformanceIndicator & PerformancePanel widgets', () {
    late AppConfig appConfig;

    setUp(() {
      appConfig = TypedConfig.inMemory(
        create: AppConfig.new,
        saveDefaultValues: false,
        schemaVersion: AppConfig.schemaVersion,
      );
    });

    tearDown(() {
      appConfig.dispose();
    });

    Widget wrapWithApp(Widget child) {
      return ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(appConfig),
          isWindowFocusedProvider.overrideWithValue(true),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );
    }

    testWidgets('PerformanceIndicator formats default visible metrics and omits unavailable ones', (
      tester,
    ) async {
      mockMonitor.currentSnapshot = _snapshot(includeGpu: false);
      await tester.pumpWidget(wrapWithApp(const PerformanceIndicator()));

      expect(find.text('60 FPS | 8.4 ms | 4.5% | 150.0 MB'), findsOneWidget);
    });

    testWidgets('PerformanceIndicator does not subscribe when all metrics are hidden', (
      tester,
    ) async {
      appConfig.performanceMetrics.metricsVisibility.value = {
        for (final metric in PerformanceMetric.values) metric.name: false,
      };

      await tester.pumpWidget(wrapWithApp(const PerformanceIndicator()));

      expect(find.byType(Text), findsNothing);
      expect(mockMonitor.events, isEmpty);
    });

    testWidgets('PerformancePanel renders sections, toggles visibility, and resets stats', (
      tester,
    ) async {
      await tester.pumpWidget(wrapWithApp(const PerformancePanel()));

      expect(find.text('PERFORMANCE METRICS'), findsOneWidget);
      expect(find.text('60 / 120 Hz'), findsOneWidget);
      expect(find.text('256.0 MB'), findsOneWidget);
      expect(find.text('4.0 MB (3/12)'), findsOneWidget);
      expect(find.text('320 ms'), findsOneWidget);

      await tester.tap(find.byIcon(LucideIcons.rotateCcw));
      await tester.pump();
      expect(mockMonitor.events.where((e) => e == 'reset'), hasLength(1));

      expect(find.byIcon(LucideIcons.eye), findsNothing);
      await tester.tap(find.byIcon(LucideIcons.settings2));
      await tester.pump();
      expect(find.byIcon(LucideIcons.eye), findsWidgets);

      final initialVisible =
          appConfig.performanceMetrics.metricsVisibility.value[PerformanceMetric.frameRate.name];
      await tester.tap(find.byIcon(LucideIcons.eye).first);
      await tester.pump();
      expect(
        appConfig.performanceMetrics.metricsVisibility.value[PerformanceMetric.frameRate.name],
        isNot(initialVisible),
      );
    });

    testWidgets('PerformancePanel omits OS resource rows when resources are null', (tester) async {
      mockMonitor.currentSnapshot = _snapshot(includeResources: false);
      await tester.pumpWidget(wrapWithApp(const PerformancePanel()));

      expect(find.text('Frame Rate'), findsOneWidget);
      expect(find.text('CPU Usage'), findsNothing);
      expect(find.text('RAM (RSS)'), findsNothing);
    });
  });
}
