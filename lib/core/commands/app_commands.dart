import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/commands/command_models.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/theme/app_theme.dart';
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart';
import 'package:typed_config/typed_config.dart';

const int _maxCommandHistory = 20;
const XTypeGroup _audioFileTypes = XTypeGroup(
  label: 'Audio Files',
  extensions: <String>['mp3', 'flac', 'ogg'],
);

/// Tracks most recently executed root command IDs (most recent first).
final NotifierProvider<CommandHistoryNotifier, List<String>> commandHistoryProvider =
    NotifierProvider<CommandHistoryNotifier, List<String>>(CommandHistoryNotifier.new);

class CommandHistoryNotifier extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void record(String commandId) {
    state = [
      commandId,
      for (final id in state)
        if (id != commandId) id,
    ].take(_maxCommandHistory).toList(growable: false);
  }
}

/// Builds the full list of commands available in the command palette.
///
/// Only invoked while the palette is open so closed windows incur zero watch overhead.
List<PaletteCommand> buildAppCommands(WidgetRef ref) {
  final appConfig = ref.watch(appConfigProvider);
  final staticTheme = ref.read(staticThemeProvider);
  final dynamicThemeEnabled = ref.watch(appConfig.dynamicColorTheme.enabled.provider);
  final isShuffle = ref.watch(appConfig.audio.isShuffle.provider);
  final isMuted = ref.watch(appConfig.audio.isMuted.provider);
  final volume = ref.read(appConfig.audio.volume.provider);

  return [
    // ====== Theme ================================================================================
    _enumConfigCommand<ThemeMode>(
      id: 'theme.mode',
      category: 'Theme',
      title: 'Set Theme Mode',
      entry: appConfig.themeMode,
      values: ThemeMode.values,
      keywords: const ['dark', 'light', 'system', 'appearance'],
      livePreview: true,
    ),
    PaletteCommand(
      id: 'theme.color',
      category: 'Theme',
      title: 'Set Color Theme',
      keywords: const ['nord', 'graphite', 'fallback', 'static'],
      execution: CommandSubmenu(
        placeholder: 'Select color theme',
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
      id: 'theme.dynamic.toggle',
      category: 'Theme',
      title: 'Toggle Dynamic Album Theme',
      currentValue: dynamicThemeEnabled ? 'On' : 'Off',
      keywords: const ['material you', 'album art', 'adaptive'],
      execution: CommandAction(
        onRun: () =>
            appConfig.dynamicColorTheme.enabled.value = !appConfig.dynamicColorTheme.enabled.value,
      ),
    ),
    _enumConfigCommand<DynamicSchemeVariant>(
      id: 'theme.dynamic.variant',
      category: 'Theme',
      title: 'Set Dynamic Scheme Style',
      entry: appConfig.dynamicColorTheme.variant,
      values: const [
        DynamicSchemeVariant.neutral,
        DynamicSchemeVariant.tonalSpot,
        DynamicSchemeVariant.content,
        DynamicSchemeVariant.vibrant,
      ],
      keywords: const ['material you', 'tonal spot', 'fidelity', 'content', 'vibrant'],
      livePreview: true,
    ),
    _enumConfigCommand<DynamicThemeContrast>(
      id: 'theme.dynamic.contrast',
      category: 'Theme',
      title: 'Set Dynamic Contrast',
      entry: appConfig.dynamicColorTheme.contrast,
      values: DynamicThemeContrast.values,
      keywords: const ['accessibility', 'material you'],
      livePreview: true,
    ),

    // ====== Backdrop =============================================================================
    _enumConfigCommand<WindowBackdropType>(
      id: 'backdrop.type',
      category: 'Backdrop',
      title: 'Set Window Background',
      entry: appConfig.windowBackdrop.type,
      values: const [
        WindowBackdropType.solid,
        WindowBackdropType.platformStyle,
        WindowBackdropType.albumArt,
      ],
      keywords: const ['background', 'solid', 'mica', 'acrylic', 'album art'],
      livePreview: true,
    ),
    if (Platform.isWindows)
      _enumConfigCommand<WindowsWindowStyle>(
        id: 'backdrop.windowsStyle',
        category: 'Backdrop',
        title: 'Set Windows Platform Style',
        entry: appConfig.windowBackdrop.platformStyle.windows,
        values: WindowsWindowStyle.values,
        keywords: const ['acrylic', 'mica', 'translucent'],
        livePreview: true,
      ),
    _doubleConfigCommand(
      id: 'backdrop.albumArt.blur',
      category: 'Backdrop',
      title: 'Set Album Art Blur',
      entry: appConfig.windowBackdrop.albumArt.blurRadius,
      min: 0,
      max: 100,
      unit: 'px',
      presets: const [0, 10, 20, 40, 60, 80, 100],
      keywords: const ['blur', 'radius', 'background'],
      livePreview: true,
    ),
    _enumConfigCommand<BoxFit>(
      id: 'backdrop.albumArt.fit',
      category: 'Backdrop',
      title: 'Set Album Art Fit',
      entry: appConfig.windowBackdrop.albumArt.fit,
      values: const [BoxFit.cover, BoxFit.contain, BoxFit.fill, BoxFit.fitWidth],
      keywords: const ['cover', 'contain', 'fill', 'aspect'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'backdrop.overlayOpacity',
      category: 'Backdrop',
      title: 'Set Theme Overlay Opacity',
      entry: appConfig.windowBackdrop.themeOverlayOpacity,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['tint', 'dim', 'alpha'],
      livePreview: true,
    ),

    // ====== Surface ==============================================================================
    _doubleConfigCommand(
      id: 'surface.opacityLow',
      category: 'Surface',
      title: 'Set Low Elevation Opacity',
      entry: appConfig.surface.opacityLow,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['alpha', 'translucency', 'panel'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.opacityMid',
      category: 'Surface',
      title: 'Set Mid Elevation Opacity',
      entry: appConfig.surface.opacityMid,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['alpha', 'sidebar', 'player bar', 'title bar'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.opacityHigh',
      category: 'Surface',
      title: 'Set High Elevation Opacity',
      entry: appConfig.surface.opacityHigh,
      min: 0,
      max: 100,
      scale: 100,
      unit: '%',
      presets: const [0, 20, 40, 60, 80, 100],
      keywords: const ['alpha', 'menu', 'popover', 'dialog'],
      livePreview: true,
    ),
    _doubleConfigCommand(
      id: 'surface.blurRadius',
      category: 'Surface',
      title: 'Set Surface Blur Radius',
      entry: appConfig.surface.blurRadius,
      min: 0,
      max: 100,
      unit: 'px',
      presets: const [0, 10, 20, 40, 60, 100],
      keywords: const ['frosted', 'glass', 'backdrop filter'],
      livePreview: true,
    ),

    // ====== Playback =============================================================================
    PaletteCommand(
      id: 'playback.openFiles',
      category: 'Playback',
      title: 'Open Audio Files…',
      keywords: const ['mp3', 'flac', 'ogg', 'load'],
      execution: CommandAction(
        onRun: () async {
          final files = await openFiles(acceptedTypeGroups: const <XTypeGroup>[_audioFileTypes]);
          final tracks = [
            for (final file in files)
              if (file.path.isNotEmpty) AudioTrack.fromFilePath(file.path),
          ];
          if (tracks.isEmpty) return;
          await ref
              .read(playbackControllerProvider)
              .openTracks(tracks, initialIndex: 0, play: true);
        },
      ),
    ),
    PaletteCommand(
      id: 'playback.addFiles',
      category: 'Playback',
      title: 'Add Audio Files to Queue…',
      keywords: const ['append', 'enqueue', 'mp3', 'flac', 'ogg'],
      execution: CommandAction(
        onRun: () async {
          final files = await openFiles(acceptedTypeGroups: const <XTypeGroup>[_audioFileTypes]);
          final tracks = [
            for (final file in files)
              if (file.path.isNotEmpty) AudioTrack.fromFilePath(file.path),
          ];
          if (tracks.isEmpty) return;
          await ref.read(playbackControllerProvider).addTracks(tracks);
        },
      ),
    ),
    PaletteCommand(
      id: 'playback.togglePlayPause',
      category: 'Playback',
      title: 'Play / Pause',
      keywords: const ['resume', 'pause', 'toggle'],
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
      title: 'Stop Playback',
      execution: CommandAction(
        onRun: () => ref.read(playbackControllerProvider).stop(keepQueue: true),
      ),
    ),
    PaletteCommand(
      id: 'playback.clearQueue',
      category: 'Playback',
      title: 'Clear Queue',
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).clearQueue()),
    ),
    PaletteCommand(
      id: 'playback.shuffle',
      category: 'Playback',
      title: 'Toggle Shuffle',
      currentValue: isShuffle ? 'On' : 'Off',
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).toggleShuffle()),
    ),
    _enumConfigCommand<PlaybackRepeatMode>(
      id: 'playback.repeat',
      category: 'Playback',
      title: 'Set Repeat Mode',
      entry: appConfig.audio.repeatMode,
      values: PlaybackRepeatMode.values,
      onApply: (mode) => ref.read(playbackControllerProvider).setRepeatMode(mode),
    ),
    PaletteCommand(
      id: 'playback.mute',
      category: 'Playback',
      title: 'Toggle Mute',
      currentValue: isMuted ? 'Muted' : 'Unmuted',
      execution: CommandAction(onRun: () => ref.read(playbackControllerProvider).toggleMute()),
    ),
    PaletteCommand(
      id: 'playback.volume',
      category: 'Playback',
      title: 'Set Volume',
      keywords: const ['audio', 'level'],
      execution: CommandNumberInput(
        placeholder: 'Enter volume (0–100%)',
        min: 0,
        max: 100,
        currentValue: volume.clamp(0.0, 100.0),
        unit: '%',
        presets: const [0, 25, 50, 75, 100],
        onSubmit: (value) => ref.read(playbackControllerProvider).setVolume(value),
      ),
    ),
    _enumConfigCommand<AudioGaplessMode>(
      id: 'playback.gapless',
      category: 'Playback',
      title: 'Set Gapless Mode',
      entry: appConfig.audio.gapless,
      values: AudioGaplessMode.values,
      onApply: (mode) => ref.read(playbackControllerProvider).setGapless(mode),
    ),
    _enumConfigCommand<AudioReplayGainMode>(
      id: 'playback.replayGain',
      category: 'Playback',
      title: 'Set ReplayGain Mode',
      entry: appConfig.audio.replayGain,
      values: AudioReplayGainMode.values,
      onApply: (mode) => ref.read(playbackControllerProvider).setReplayGain(mode),
      keywords: const ['loudness', 'normalization'],
    ),

    // ====== Navigation ===========================================================================
    _navigationCommand(id: 'nav.library', title: 'Go to Library', route: Routes.libraryView),
    _navigationCommand(id: 'nav.artists', title: 'Go to Artists', route: Routes.artistsView),
    _navigationCommand(id: 'nav.albums', title: 'Go to Albums', route: Routes.albumsView),
    _navigationCommand(id: 'nav.playlists', title: 'Go to Playlists', route: Routes.playlistsView),
    _navigationCommand(id: 'nav.settings', title: 'Go to Settings', route: Routes.settingsView),
    _navigationCommand(
      id: 'nav.layoutEditor',
      title: 'Open Layout Editor',
      route: Routes.layoutEditorView,
    ),

    // ====== Performance ==========================================================================
    PaletteCommand(
      id: 'performance.metrics',
      category: 'Performance',
      title: 'Toggle Metrics…',
      keywords: const ['fps', 'cpu', 'gpu', 'ram', 'vram', 'overlay'],
      execution: CommandSubmenu(
        placeholder: 'Toggle performance metrics',
        itemsBuilder: () {
          final visibility = ref.read(appConfig.performance.metricsVisibility.provider);
          return [
            for (final metric in PerformanceMetric.values)
              PaletteCommand(
                id: 'performance.metric.${metric.key}',
                category: '',
                title: metric.label,
                currentValue: (visibility[metric.key] ?? metric.defaultVisible) ? 'On' : 'Off',
                isSelected: visibility[metric.key] ?? metric.defaultVisible,
                execution: CommandAction(
                  closeOnRun: false,
                  onRun: () {
                    final current = ref.read(appConfig.performance.metricsVisibility.provider);
                    final isShown = current[metric.key] ?? metric.defaultVisible;
                    appConfig.performance.metricsVisibility.value = {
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
      id: 'performance.reset',
      category: 'Performance',
      title: 'Reset Stats',
      keywords: const ['fps', 'frame time', 'clear'],
      execution: CommandAction(
        onRun: () => ref.read(performanceMetricsProvider.notifier).resetStats(),
      ),
    ),
  ];
}

PaletteCommand _navigationCommand({
  required String id,
  required String title,
  required String route,
}) {
  return PaletteCommand(
    id: id,
    category: 'Navigation',
    title: title,
    keywords: const ['go', 'open', 'view', 'page'],
    execution: CommandAction(
      onRun: () {
        if (route == Routes.layoutEditorView) {
          final currentPath = router.routerDelegate.currentConfiguration.uri.path;
          if (currentPath != Routes.layoutEditorView) {
            router.go(route, extra: currentPath);
          }
        } else {
          router.go(route);
        }
      },
    ),
  );
}

// ====== Helper ===================================================================================
//
// /// Formats a numeric value cleanly without trailing `.0` for whole numbers.
String formatPaletteNumber(double value) {
  final rounded = value.roundToDouble();
  if ((value - rounded).abs() < 0.005) {
    return rounded.toInt().toString();
  }
  return value.toStringAsFixed(1);
}

String _formatEnumName(Enum value) {
  final spaced = value.name.replaceAllMapped(RegExp('([A-Z])'), (m) => ' ${m[1]}');
  return spaced[0].toUpperCase() + spaced.substring(1);
}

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
  final format = labelOf ?? _formatEnumName;
  return PaletteCommand(
    id: id,
    category: category,
    title: title,
    shortcutLabel: shortcutLabel,
    keywords: keywords,
    execution: CommandSubmenu(
      placeholder: 'Select $title',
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
      placeholder: 'Enter $title (${formatPaletteNumber(min)}–${formatPaletteNumber(max)}$unit)',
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
