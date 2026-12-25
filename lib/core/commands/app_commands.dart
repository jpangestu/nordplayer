import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/commands/command_models.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/theme/theme.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';
import 'package:typed_config/typed_config.dart';

/// Builds the full list of commands available in the command palette.
///
/// Only invoked while the palette is open so closed windows incur zero watch overhead.
List<PaletteCommand> buildAppCommands(WidgetRef ref) {
  final appConfig = ref.watch(appConfigProvider);
  final staticTheme = ref.read(staticThemeProvider);
  final trackedDirs = ref.watch(appConfig.library.directories.provider);
  final ignoredDirs = ref.watch(appConfig.library.ignoredDirectories.provider);
  final currentTrack = ref.watch(currentTrackProvider);

  return [
    // ====== Backdrop =============================================================================
    _enumConfigCommand<WindowBackdropType>(
      id: 'backdrop.type',
      category: 'Backdrop',
      title: 'Type',
      entry: appConfig.windowBackdrop.type,
      values: const [
        WindowBackdropType.solid,
        WindowBackdropType.platformStyle,
        WindowBackdropType.albumArt,
      ],
      keywords: const ['background', 'window', 'solid', 'mica', 'acrylic', 'album art'],
      livePreview: true,
    ),
    if (Platform.isWindows)
      _enumConfigCommand<WindowsWindowStyle>(
        id: 'backdrop.windowsStyle',
        category: 'Backdrop',
        title: 'Windows Style',
        entry: appConfig.windowBackdrop.platformStyle.windows,
        values: WindowsWindowStyle.values,
        keywords: const ['platform', 'acrylic', 'mica', 'translucent', 'glass', 'dwm'],
        livePreview: true,
      ),
    _doubleConfigCommand(
      id: 'backdrop.albumArt.blur',
      category: 'Backdrop',
      title: 'Album Art Blur',
      entry: appConfig.windowBackdrop.albumArt.blurRadius,
      min: 0,
      max: 100,
      unit: 'px',
      presets: const [0, 10, 20, 40, 60, 80, 100],
      keywords: const ['radius', 'background', 'soft'],
      livePreview: true,
    ),
    _enumConfigCommand<BoxFit>(
      id: 'backdrop.albumArt.fit',
      category: 'Backdrop',
      title: 'Album Art Fit',
      entry: appConfig.windowBackdrop.albumArt.fit,
      values: const [BoxFit.cover, BoxFit.contain, BoxFit.fill, BoxFit.fitWidth],
      keywords: const ['cover', 'contain', 'fill', 'aspect', 'scale', 'stretch', 'crop'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'backdrop.overlayOpacity',
      category: 'Backdrop',
      title: 'Theme Overlay Opacity',
      entry: appConfig.windowBackdrop.themeOverlayOpacity,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['tint', 'dim', 'darken', 'alpha', 'transparency', 'background'],
      livePreview: true,
    ),

    // ====== Library ==============================================================================
    PaletteCommand(
      id: 'library.directories.add',
      category: 'Library',
      title: 'Add Directories',
      keywords: const ['directory', 'folder', 'folders', 'music', 'path', 'tracks', 'scan'],
      execution: CommandAction(
        onRun: () async {
          final libraryDirectories = ref.read(libraryDirectoriesProvider);
          final indexer = ref.read(libraryIndexerProvider);
          final paths = await getDirectoryPaths(confirmButtonText: 'Add Folders');
          final validPaths = [
            for (final path in paths)
              if (path != null && path.isNotEmpty) path,
          ];
          if (validPaths.isEmpty) return;
          final results = libraryDirectories.addDirectories(validPaths);
          if (results.any((r) => r is AddDirectoryAdded || r is AddDirectoryUnignored)) {
            await indexer.scanLibrary();
          }
        },
      ),
    ),
    if (trackedDirs.isNotEmpty)
      PaletteCommand(
        id: 'library.directories.remove',
        category: 'Library',
        title: 'Remove Directory',
        keywords: const ['folder', 'music', 'path', 'delete'],
        execution: CommandSubmenu(
          searchable: true,
          itemsBuilder: () {
            final dirs = ref.read(appConfig.library.directories.provider);
            return [
              for (final dir in dirs)
                PaletteCommand(
                  id: 'library.directories.remove.$dir',
                  category: '',
                  title: dir,
                  execution: CommandAction(
                    onRun: () {
                      final indexer = ref.read(libraryIndexerProvider);
                      if (ref.read(libraryDirectoriesProvider).removeDirectory(dir)) {
                        unawaited(indexer.scanLibrary());
                      }
                    },
                  ),
                ),
            ];
          },
        ),
      ),
    if (trackedDirs.isNotEmpty)
      PaletteCommand(
        id: 'library.ignoredDirectories.add',
        category: 'Library',
        title: 'Ignore Directories',
        keywords: const ['directory', 'exclude', 'folder', 'folders', 'skip', 'hide'],
        execution: CommandAction(
          onRun: () async {
            final libraryDirectories = ref.read(libraryDirectoriesProvider);
            final indexer = ref.read(libraryIndexerProvider);
            final paths = await getDirectoryPaths(confirmButtonText: 'Ignore Folders');
            final validPaths = [
              for (final path in paths)
                if (path != null && path.isNotEmpty) path,
            ];
            if (validPaths.isEmpty) return;
            final results = libraryDirectories.addIgnoredDirectories(validPaths);
            if (results.any((r) => r is AddIgnoredDirectoryAdded)) {
              await indexer.scanLibrary();
            }
          },
        ),
      ),
    if (ignoredDirs.isNotEmpty)
      PaletteCommand(
        id: 'library.ignoredDirectories.remove',
        category: 'Library',
        title: 'Remove Ignored Directory',
        keywords: const ['unignore', 'exclude', 'folder', 'restore'],
        execution: CommandSubmenu(
          searchable: true,
          itemsBuilder: () {
            final dirs = ref.read(appConfig.library.ignoredDirectories.provider);
            return [
              for (final dir in dirs)
                PaletteCommand(
                  id: 'library.ignoredDirectories.remove.$dir',
                  category: '',
                  title: dir,
                  execution: CommandAction(
                    onRun: () {
                      final indexer = ref.read(libraryIndexerProvider);
                      if (ref.read(libraryDirectoriesProvider).removeIgnoredDirectory(dir)) {
                        unawaited(indexer.scanLibrary());
                      }
                    },
                  ),
                ),
            ];
          },
        ),
      ),
    if (trackedDirs.isNotEmpty) ...[
      PaletteCommand(
        id: 'library.scan',
        category: 'Library',
        title: 'Scan Library',
        keywords: const ['rescan', 'index', 'refresh', 'music', 'folders', 'tracks'],
        execution: CommandAction(onRun: () => ref.read(libraryIndexerProvider).scanLibrary()),
      ),
      PaletteCommand(
        id: 'library.reindex',
        category: 'Library',
        title: 'Reindex Metadata',
        keywords: const ['tags', 'refresh', 'artists', 'albums', 'rebuild'],
        execution: CommandAction(onRun: () => ref.read(libraryIndexerProvider).reindexAll()),
      ),
    ],
    PaletteCommand(
      id: 'library.watchDirectories.toggle',
      category: 'Library',
      title: 'Toggle Watch Directories',
      currentValue: ref.watch(appConfig.library.watchDirectories.provider) ? 'On' : 'Off',
      keywords: const ['auto', 'scan', 'monitor', 'filesystem', 'folders'],
      execution: CommandAction(
        onRun: () =>
            appConfig.library.watchDirectories.value = !appConfig.library.watchDirectories.value,
      ),
    ),

    // ====== Lyrics ===============================================================================
    PaletteCommand(
      id: 'lyrics.fetchOnline.toggle',
      category: 'Lyrics',
      title: 'Toggle Online Lyrics',
      currentValue: ref.watch(appConfig.nowPlaying.fetchOnlineLyrics.provider) ? 'On' : 'Off',
      keywords: const ['lrclib', 'online', 'fetch', 'download', 'network', 'synced'],
      execution: CommandAction(
        onRun: () => appConfig.nowPlaying.fetchOnlineLyrics.value =
            !appConfig.nowPlaying.fetchOnlineLyrics.value,
      ),
    ),
    if (currentTrack != null) ...[
      PaletteCommand(
        id: 'lyrics.fetchFromLrclib',
        category: 'Lyrics',
        title: 'Fetch from LRCLIB',
        keywords: const ['lrclib', 'online', 'word', 'upgrade', 'download', 'fetch'],
        execution: CommandAction(
          onRun: () async {
            final container = ProviderScope.containerOf(ref.context, listen: false);
            final repo = ref.read(lyricsRepositoryProvider);
            await repo.fetchOnline(currentTrack);
            container.invalidate(currentLyricsProvider);
          },
        ),
      ),
      PaletteCommand(
        id: 'lyrics.reload',
        category: 'Lyrics',
        title: 'Reload Lyrics',
        keywords: const ['lrclib', 'refresh', 'reload', 'retry', 'cache'],
        execution: CommandAction(
          onRun: () async {
            final container = ProviderScope.containerOf(ref.context, listen: false);
            final repo = ref.read(lyricsRepositoryProvider);
            final lrclib = ref.read(lrclibLyricsSourceProvider);
            if (int.tryParse(currentTrack.id) case final dbId?) {
              await lrclib.clearTrackCache(dbId);
            }
            repo.invalidate(currentTrack.uri);
            container.invalidate(currentLyricsProvider);
          },
        ),
      ),
    ],
    PaletteCommand(
      id: 'lyrics.cache.clear',
      category: 'Lyrics',
      title: 'Clear Cached Lyrics',
      keywords: const ['lrclib', 'cache', 'delete', 'reset', 'database'],
      execution: CommandAction(
        onRun: () async {
          final container = ProviderScope.containerOf(ref.context, listen: false);
          final repo = ref.read(lyricsRepositoryProvider);
          final lrclib = ref.read(lrclibLyricsSourceProvider);
          await lrclib.clearAllCache();
          repo.clearCache();
          container.invalidate(currentLyricsProvider);
        },
      ),
    ),

    // ====== Navigation ===========================================================================
    _navigationCommand(
      id: 'nav.library',
      title: 'Go to Library',
      route: Routes.libraryView,
      keywords: const ['open', 'view', 'page', 'music', 'songs', 'tracks', 'home'],
    ),
    _navigationCommand(
      id: 'nav.artists',
      title: 'Go to Artists',
      route: Routes.artistsView,
      keywords: const ['open', 'view', 'page'],
    ),
    _navigationCommand(
      id: 'nav.albums',
      title: 'Go to Albums',
      route: Routes.albumsView,
      keywords: const ['open', 'view', 'page'],
    ),
    _navigationCommand(
      id: 'nav.playlists',
      title: 'Go to Playlists',
      route: Routes.playlistsView,
      keywords: const ['open', 'view', 'page'],
    ),
    _navigationCommand(
      id: 'nav.settings',
      title: 'Go to Settings',
      route: Routes.settingsView,
      keywords: const ['open', 'view', 'page', 'preferences', 'config', 'options'],
    ),
    _navigationCommand(
      id: 'nav.layoutEditor',
      title: 'Open Layout Editor',
      route: Routes.layoutEditorView,
      keywords: const ['go', 'view', 'customize', 'panels', 'arrange', 'shell'],
    ),
    _navigationCommand(
      id: 'nav.nowPlaying',
      title: 'Open Now Playing',
      route: Routes.nowPlayingView,
      keywords: const ['go', 'view', 'lyrics', 'expand', 'player', 'fullscreen'],
    ),

    // ====== Performance Panel ====================================================================
    PaletteCommand(
      id: 'performancePanel.metrics',
      category: 'Performance Panel',
      title: 'Toggle Metrics',
      keywords: const [
        'fps',
        'cpu',
        'gpu',
        'ram',
        'vram',
        'memory',
        'frame time',
        'stats',
        'monitor',
        'overlay',
      ],
      execution: CommandSubmenu(
        itemsBuilder: () {
          final visibility = ref.read(appConfig.performanceMetrics.metricsVisibility.provider);
          return [
            for (final metric in PerformanceMetric.values)
              PaletteCommand(
                id: 'performancePanel.metric.${metric.key}',
                category: '',
                title: metric.label,
                currentValue: (visibility[metric.key] ?? metric.defaultVisible) ? 'On' : 'Off',
                execution: CommandAction(
                  closeOnRun: false,
                  onRun: () {
                    final current = ref.read(
                      appConfig.performanceMetrics.metricsVisibility.provider,
                    );
                    final isShown = current[metric.key] ?? metric.defaultVisible;
                    appConfig.performanceMetrics.metricsVisibility.value = {
                      ...current,
                      metric.key: !isShown,
                    };
                  },
                ),
              ),
          ];
        },
      ),
    ),
    PaletteCommand(
      id: 'performancePanel.reset',
      category: 'Performance Panel',
      title: 'Reset Stats',
      keywords: const ['fps', 'frame time', 'metrics', 'min', 'max', 'clear'],
      execution: CommandAction(
        onRun: () => ref.read(performanceMetricsProvider.notifier).resetStats(),
      ),
    ),

    // ====== Playback =============================================================================
    PaletteCommand(
      id: 'playback.togglePlayPause',
      category: 'Playback',
      title: 'Play / Pause',
      keywords: const ['resume', 'toggle'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).togglePlayPause()),
    ),
    PaletteCommand(
      id: 'playback.next',
      category: 'Playback',
      title: 'Next Track',
      keywords: const ['skip', 'forward'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).skipNext()),
    ),
    PaletteCommand(
      id: 'playback.previous',
      category: 'Playback',
      title: 'Previous Track',
      keywords: const ['back', 'restart'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).skipPrevious()),
    ),
    PaletteCommand(
      id: 'playback.stop',
      category: 'Playback',
      title: 'Stop',
      keywords: const ['halt', 'end'],
      execution: CommandAction(
        onRun: () => ref.read(playbackControllerProvider).stop(keepQueue: true),
      ),
    ),
    PaletteCommand(
      id: 'playback.clearQueue',
      category: 'Playback',
      title: 'Clear Queue',
      keywords: const ['empty', 'reset', 'playlist', 'tracks'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).clearQueue()),
    ),
    PaletteCommand(
      id: 'playback.shuffle',
      category: 'Playback',
      title: 'Toggle Shuffle',
      currentValue: ref.watch(appConfig.audio.isShuffle.provider) ? 'On' : 'Off',
      keywords: const ['random', 'order'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).toggleShuffle()),
    ),
    _enumConfigCommand<PlaybackRepeatMode>(
      id: 'playback.repeat',
      category: 'Playback',
      title: 'Repeat Mode',
      entry: appConfig.audio.repeatMode,
      values: PlaybackRepeatMode.values,
      onApply: (mode) => ref.read(playbackControllerProvider).setRepeatMode(mode),
      keywords: const ['loop', 'all', 'one', 'off'],
    ),
    PaletteCommand(
      id: 'playback.mute',
      category: 'Playback',
      title: 'Toggle Mute',
      currentValue: ref.watch(appConfig.audio.isMuted.provider) ? 'Muted' : 'Unmuted',
      keywords: const ['silence', 'sound', 'audio', 'volume', 'unmute'],
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).toggleMute()),
    ),
    PaletteCommand(
      id: 'playback.volume',
      category: 'Playback',
      title: 'Volume',
      keywords: const ['audio', 'sound', 'level'],
      execution: CommandNumberInput(
        placeholder: 'Enter volume (0–100%)',
        min: 0,
        max: 100,
        currentValue: ref.read(appConfig.audio.volume.provider).clamp(0.0, 100.0),
        unit: '%',
        presets: const [0, 25, 50, 75, 100],
        onSubmit: (value) => ref.read(playbackControllerProvider).setVolume(value),
      ),
    ),
    _enumConfigCommand<AudioGaplessMode>(
      id: 'playback.gapless',
      category: 'Playback',
      title: 'Gapless Mode',
      entry: appConfig.audio.gapless,
      values: AudioGaplessMode.values,
      labelOf: (mode) => switch (mode) {
        AudioGaplessMode.off => 'Off',
        AudioGaplessMode.weak => 'Weak',
        AudioGaplessMode.yes => 'Strict',
      },
      onApply: (mode) => ref.read(playbackControllerProvider).setGapless(mode),
      keywords: const ['audio', 'seamless', 'transition', 'strict', 'weak'],
    ),
    _enumConfigCommand<AudioReplayGainMode>(
      id: 'playback.replayGain',
      category: 'Playback',
      title: 'ReplayGain Mode',
      entry: appConfig.audio.replayGain,
      values: AudioReplayGainMode.values,
      onApply: (mode) => ref.read(playbackControllerProvider).setReplayGain(mode),
      keywords: const ['loudness', 'normalization', 'volume', 'audio', 'album', 'track'],
    ),

    // ====== Surface ==============================================================================
    _doubleConfigCommand(
      id: 'surface.opacityLow',
      category: 'Surface',
      title: 'Low Elevation Opacity',
      entry: appConfig.surface.opacityLow,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['alpha', 'transparency', 'translucency', 'panel', 'card'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.opacityMid',
      category: 'Surface',
      title: 'Mid Elevation Opacity',
      entry: appConfig.surface.opacityMid,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const [
        'alpha',
        'transparency',
        'translucency',
        'sidebar',
        'player bar',
        'title bar',
      ],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.opacityHigh',
      category: 'Surface',
      title: 'High Elevation Opacity',
      entry: appConfig.surface.opacityHigh,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const [
        'alpha',
        'transparency',
        'translucency',
        'menu',
        'popover',
        'dialog',
        'command palette',
        'overlay',
      ],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.blurRadius',
      category: 'Surface',
      title: 'Blur Radius',
      entry: appConfig.surface.blurRadius,
      min: 0,
      max: 100,
      unit: 'px',
      presets: const [0, 10, 20, 40, 60, 100],
      keywords: const ['frosted', 'glass', 'backdrop filter', 'transparency', 'acrylic'],
      livePreview: true,
    ),

    // ====== Theme ================================================================================
    _enumConfigCommand<ThemeMode>(
      id: 'theme.mode',
      category: 'Theme',
      title: 'Mode',
      entry: appConfig.themeMode,
      values: ThemeMode.values,
      keywords: const ['dark', 'light', 'system', 'appearance'],
      livePreview: true,
    ),
    PaletteCommand(
      id: 'theme.color',
      category: 'Theme',
      title: 'Color Theme',
      keywords: [
        for (final theme in availableThemes) theme.name.toLowerCase(),
        'palette',
        'fallback',
        'static',
      ],
      execution: CommandSubmenu(
        searchable: true,
        beginPreview: () {
          final original = appConfig.colorTheme.value;
          return () => appConfig.colorTheme.value = original;
        },
        itemsBuilder: () {
          final committedName = staticTheme.name.toLowerCase();
          return [
            for (final theme in availableThemes)
              PaletteCommand(
                id: 'theme.color.${theme.name.toLowerCase()}',
                category: '',
                title: theme.name,
                isSelected: committedName == theme.name.toLowerCase(),
                onPreview: () => appConfig.colorTheme.value = theme.name.toLowerCase(),
                execution: CommandAction(
                  onRun: () => appConfig.colorTheme.value = theme.name.toLowerCase(),
                ),
              ),
          ];
        },
      ),
    ),
    PaletteCommand(
      id: 'theme.dynamicTheme.toggle',
      category: 'Theme',
      title: 'Toggle Dynamic Theme',
      currentValue: ref.watch(appConfig.dynamicColorTheme.enabled.provider) ? 'On' : 'Off',
      keywords: const ['material you', 'album art', 'adaptive', 'dynamic theme'],
      execution: CommandAction(
        onRun: () =>
            appConfig.dynamicColorTheme.enabled.value = !appConfig.dynamicColorTheme.enabled.value,
      ),
    ),
    _enumConfigCommand<DynamicSchemeVariant>(
      id: 'theme.dynamicTheme.style',
      category: 'Theme',
      title: 'Dynamic Theme Style',
      entry: appConfig.dynamicColorTheme.variant,
      values: const [
        DynamicSchemeVariant.neutral,
        DynamicSchemeVariant.tonalSpot,
        DynamicSchemeVariant.content,
        DynamicSchemeVariant.vibrant,
      ],
      keywords: const [
        'material you',
        'neutral',
        'tonal spot',
        'content',
        'vibrant',
        'variant',
        'scheme',
      ],
      livePreview: true,
    ),
    _enumConfigCommand<DynamicThemeContrast>(
      id: 'theme.dynamicTheme.contrast',
      category: 'Theme',
      title: 'Dynamic Theme Contrast',
      entry: appConfig.dynamicColorTheme.contrast,
      values: DynamicThemeContrast.values,
      labelOf: (contrast) => switch (contrast) {
        DynamicThemeContrast.standard => 'Standard',
        DynamicThemeContrast.mediumLow => 'Medium-Low',
        DynamicThemeContrast.medium => 'Medium',
        DynamicThemeContrast.mediumHigh => 'Medium-High',
        DynamicThemeContrast.high => 'High',
      },
      keywords: const ['accessibility', 'material you', 'standard', 'medium', 'high'],
      livePreview: true,
    ),
  ];
}

// ====== Helpers ==================================================================================

PaletteCommand _enumConfigCommand<T extends Enum>({
  required String id,
  required String category,
  required String title,
  required ConfigEntry<T> entry,
  required List<T> values,
  String Function(T value)? labelOf,
  void Function(T value)? onApply,
  String? shortcutLabel,
  List<String> keywords = const [],
  bool livePreview = false,
}) {
  final current = entry.value;
  final apply = onApply ?? (value) => entry.value = value;
  final format =
      labelOf ??
      (Enum value) {
        final spaced = value.name.replaceAllMapped(RegExp('([A-Z])'), (m) => ' ${m[1]}');
        return spaced[0].toUpperCase() + spaced.substring(1);
      };

  return PaletteCommand(
    id: id,
    category: category,
    title: title,
    shortcutLabel: shortcutLabel,
    keywords: keywords,
    execution: CommandSubmenu(
      beginPreview: livePreview
          ? () {
              final original = entry.value;
              return () => apply(original);
            }
          : null,
      itemsBuilder: () {
        final selected = livePreview ? current : entry.value;
        return [
          for (final option in values)
            PaletteCommand(
              id: '$id.${option.name}',
              category: '',
              title: format(option),
              isSelected: selected == option,
              onPreview: livePreview ? () => apply(option) : null,
              execution: CommandAction(onRun: () => apply(option)),
            ),
        ];
      },
    ),
  );
}

PaletteCommand _doubleConfigCommand({
  required String id,
  required String category,
  required String title,
  required ConfigEntry<double> entry,
  required double min,
  required double max,
  double scale = 1.0,
  String unit = '',
  required List<double> presets,
  String? shortcutLabel,
  List<String> keywords = const [],
  bool livePreview = false,
}) {
  final current = (entry.value * scale).clamp(min, max);
  void applyScaled(double value) => entry.value = (value / scale).clamp(min / scale, max / scale);

  return PaletteCommand(
    id: id,
    category: category,
    title: title,
    shortcutLabel: shortcutLabel,
    keywords: keywords,
    execution: CommandNumberInput(
      placeholder:
          'Enter ${title.toLowerCase()} (${formatPaletteNumber(min)}–${formatPaletteNumber(max)}$unit)',
      min: min,
      max: max,
      currentValue: current,
      unit: unit,
      presets: presets,
      onSubmit: applyScaled,
      beginPreview: livePreview
          ? () {
              final original = entry.value;
              return () => entry.value = original;
            }
          : null,
      onPreview: livePreview ? applyScaled : null,
    ),
  );
}

/// Formats a numeric value cleanly without trailing `.0` for whole numbers.
String formatPaletteNumber(double value) {
  final rounded = value.roundToDouble();
  if ((value - rounded).abs() < 0.005) {
    return rounded.toInt().toString();
  }
  return value.toStringAsFixed(1);
}

PaletteCommand _navigationCommand({
  required String id,
  required String title,
  required String route,
  List<String> keywords = const [],
}) {
  return PaletteCommand(
    id: id,
    category: 'Navigation',
    title: title,
    keywords: keywords,
    execution: CommandAction(
      onRun: () {
        if (route == Routes.layoutEditorView || route == Routes.nowPlayingView) {
          final currentPath = router.routerDelegate.currentConfiguration.uri.path;
          if (currentPath != route) {
            router.go(route, extra: currentPath);
          }
        } else {
          router.go(route);
        }
      },
    ),
  );
}
