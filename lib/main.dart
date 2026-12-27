import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:app_performance_monitor/app_performance_monitor.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/database/database.dart';
import 'package:nordplayer/theme/theme.dart';
import 'package:nordplayer/ui/command_palette/command_palette_host.dart';
import 'package:nordplayer/ui/shell/window_backdrop.dart';
import 'package:nordplayer/utils/directory_helper.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

import 'routing/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize early so first-frame startup timing is captured before frame 1 rasterizes.
  AppPerformanceMonitor.instance;
  // Cap decoded image cache tightly (each cached texture multiplies ~4-6x in Windows GPU/WDDM RAM).
  PaintingBinding.instance.imageCache
    ..maximumSize = 12
    ..maximumSizeBytes = 8 * 1024 * 1024;
  MpvAudioKit.ensureInitialized();

  final appSupportDir = await getConfigDirectory();
  final appConfigFile = File(p.join(appSupportDir.path, 'config.json'));
  final appConfig = await TypedConfig.initialize(
    configFile: appConfigFile,
    create: AppConfig.new,
    watchConfigFile: true,
    saveDefaultValues: true,
    schemaVersion: AppConfig.schemaVersion,
  );

  final layoutDir = await getLayoutDirectory();
  final layoutConfigFile = File(p.join(layoutDir.path, 'layout.json'));
  final layoutConfig = await TypedConfig.initialize(
    configFile: layoutConfigFile,
    create: LayoutConfig.new,
    watchConfigFile: true,
    saveDefaultValues: true,
    schemaVersion: LayoutConfig.schemaVersion,
  );

  final databaseDir = await getDatabaseDirectory();
  final appDatabase = await AppDatabase.open(path: p.join(databaseDir.path, 'nordplayer.db'));

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWith((ref) {
          ref.onDispose(appConfig.dispose);
          return appConfig;
        }),
        layoutConfigProvider.overrideWith((ref) {
          ref.onDispose(layoutConfig.dispose);
          return layoutConfig;
        }),
        appDatabaseProvider.overrideWith((ref) {
          ref.onDispose(() => unawaited(appDatabase.close()));
          return appDatabase;
        }),
      ],
      child: const NordplayerApp(),
    ),
  );
}

class NordplayerApp extends ConsumerStatefulWidget {
  const NordplayerApp({super.key});

  @override
  ConsumerState<NordplayerApp> createState() => _NordplayerAppState();
}

class _NordplayerAppState extends ConsumerState<NordplayerApp> with WidgetsBindingObserver {
  static const MethodChannel _windowLifecycleChannel = MethodChannel('nordplayer/lifecycle');

  late final AppLifecycleListener _lifecycleListener;
  Future<void>? _cleanupFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (Platform.isWindows) {
      _windowLifecycleChannel.setMethodCallHandler((call) async {
        if (call.method == 'onCloseRequested') {
          await _cleanupBeforeExit();
          return true;
        }
        return null;
      });
    }

    _lifecycleListener = AppLifecycleListener(
      onExitRequested: () async {
        await _cleanupBeforeExit();
        return AppExitResponse.exit;
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final preferredMode = ref.read(appConfigProvider).themeMode.value;
      _applyLiveWindowTheme(ref.read(appThemeProvider), preferredMode);
      _saveStartupWindowTheme(ref.read(staticThemeProvider), preferredMode);

      // Start filesystem watchers and run an incremental startup scan when folders are configured.
      if (Platform.isWindows) {
        ref.read(windowsTaskbarControlsProvider).start();
      }
      ref.read(libraryWatcherProvider).start();
      if (ref.read(appConfigProvider).library.directories.value.isNotEmpty) {
        unawaited(
          ref
              .read(libraryIndexerProvider)
              .scanLibrary()
              .catchError((Object _) => const LibraryScanSummary()),
        );
      }
    });
  }

  @override
  void didChangePlatformBrightness() {
    if (!mounted) return;
    final appConfig = ref.read(appConfigProvider);
    if (appConfig.themeMode.value == ThemeMode.system) {
      _applyLiveWindowTheme(ref.read(appThemeProvider), ThemeMode.system);
      _saveStartupWindowTheme(ref.read(staticThemeProvider), ThemeMode.system);
    }
  }

  Future<void> _cleanupBeforeExit() {
    if (_cleanupFuture != null) {
      return _cleanupFuture!;
    }
    _cleanupFuture = _runCleanup();
    return _cleanupFuture!;
  }

  Future<void> _runCleanup() async {
    // Tear down native audio resources, watchers, DB, and flush debounced config changes before exit.
    if (Platform.isWindows && ref.read(windowsTaskbarControlsProvider.exists)) {
      ref.read(windowsTaskbarControlsProvider).dispose();
    }
    if (ref.read(libraryWatcherProvider.exists)) {
      ref.read(libraryWatcherProvider).dispose();
    }

    Future<void> runSafe(Future<void> Function() task) async {
      try {
        await task();
      } on Object {
        // Best effort: one failing teardown step must not block remaining resource cleanup.
      }
    }

    await Future.wait([
      if (ref.read(playbackControllerProvider.exists))
        runSafe(() => ref.read(playbackControllerProvider).dispose()),
      runSafe(() => ref.read(appDatabaseProvider).close()),
      runSafe(() => ref.read(appConfigProvider).flush()),
      runSafe(() => ref.read(layoutConfigProvider).flush()),
    ]);
    await runSafe(() async => AppPerformanceMonitor.instance.dispose());
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      _windowLifecycleChannel.setMethodCallHandler(null);
    }
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.watch(appConfigProvider);
    final themeMode = ref.watch(appConfig.themeMode.provider);
    final appTheme = ref.watch(appThemeProvider);

    // Update live DWM theme from active theme; persist only the static fallback theme for startup.
    ref.listen(appThemeProvider, (_, nextTheme) {
      _applyLiveWindowTheme(nextTheme, ref.read(appConfig.themeMode.provider));
    });
    ref.listen(staticThemeProvider, (_, nextStaticTheme) {
      _saveStartupWindowTheme(nextStaticTheme, ref.read(appConfig.themeMode.provider));
    });
    ref.listen(appConfig.themeMode.provider, (_, nextMode) {
      _applyLiveWindowTheme(ref.read(appThemeProvider), nextMode);
      _saveStartupWindowTheme(ref.read(staticThemeProvider), nextMode);
    });

    return MaterialApp.router(
      routerConfig: router,
      theme: appTheme.lightTheme,
      darkTheme: appTheme.darkTheme,
      themeMode: appTheme.resolveThemeMode(themeMode),
      themeAnimationDuration: const Duration(milliseconds: 500),
      themeAnimationCurve: Curves.easeInOutCubic,
      title: 'Nordplayer',
      // Mount WindowBackdrop once above the router so route switches never remount it or
      // redundantly reconfigure DWM / re-decode blurred album art.
      builder: (context, child) =>
          WindowBackdrop(child: CommandPaletteHost(child: child ?? const SizedBox.shrink())),
    );
  }

  ({Color surface, bool isDark})? _resolveSurfaceAndBrightness(
    AppTheme appTheme,
    ThemeMode preferredMode,
  ) {
    final effectiveMode = appTheme.resolveThemeMode(preferredMode);
    final isDark =
        effectiveMode == ThemeMode.dark ||
        (effectiveMode == ThemeMode.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark);

    final palette = isDark ? (appTheme.dark ?? appTheme.light) : (appTheme.light ?? appTheme.dark);
    if (palette == null) return null;
    return (surface: palette.surface, isDark: isDark);
  }

  void _applyLiveWindowTheme(AppTheme appTheme, ThemeMode preferredMode) {
    final resolved = _resolveSurfaceAndBrightness(appTheme, preferredMode);
    if (resolved != null) {
      NativeWindow.instance.updateWindowThemeColor(
        color: resolved.surface,
        isDark: resolved.isDark,
      );
    }
  }

  void _saveStartupWindowTheme(AppTheme staticTheme, ThemeMode preferredMode) {
    final resolved = _resolveSurfaceAndBrightness(staticTheme, preferredMode);
    if (resolved != null) {
      NativeWindow.instance.saveThemeColorForStartup(
        color: resolved.surface,
        isDark: resolved.isDark,
      );
    }
  }
}
