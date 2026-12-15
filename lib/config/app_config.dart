import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show BoxFit, DynamicSchemeVariant, ThemeMode;
import 'package:nordplayer/core/audio/audio_models.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/core/window/native_window.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart' show TimeLabelType;
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:typed_config/typed_config.dart';

const currentSchemaVersion = 1;

// ====== App Config ===========================================================================

final class AppConfig(super.builder) extends TypedConfig {
  final themeMode = builder.defineEnum('themeMode', ThemeMode.system, values: ThemeMode.values);
  final ConfigEntry<String> colorTheme = builder.define('colorTheme', 'nord');
  final DynamicThemeConfig dynamicTheme = builder.group('dynamicTheme', DynamicThemeConfig.new);
  final windowBackdrop = builder.group('windowBackground', WindowBackdropConfig.new);
  final surface = builder.group('surface', SurfaceConfig.new);
  final performance = builder.group('performance', PerformanceMetricsConfig.new);
  final layoutEditor = builder.group('layoutEditor', LayoutEditorConfig.new);
  final AudioConfig audio = builder.group('audio', AudioConfig.new);
}

enum DynamicThemeContrast {
  standard(0.0),
  mediumLow(0.25),
  medium(0.5),
  mediumHigh(0.75),
  high(1.0);

  const DynamicThemeContrast(this.level);

  final double level;
}

final class DynamicThemeConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<bool> enabled = builder.define('enabled', false);
  final ConfigEntry<DynamicSchemeVariant> variant = builder.defineEnum(
    'variant',
    DynamicSchemeVariant.neutral,
    values: DynamicSchemeVariant.values,
  );
  final ConfigEntry<DynamicThemeContrast> contrast = builder.defineEnum(
    'contrast',
    DynamicThemeContrast.mediumLow,
    values: DynamicThemeContrast.values,
  );
}

enum WindowBackdropType { solid, platformStyle, albumArt, customImage }

final class WindowBackdropConfig(super.builder) extends ConfigGroup {
  final type = builder.defineEnum(
    'type',
    WindowBackdropType.solid,
    values: WindowBackdropType.values,
  );
  final themeOverlayOpacity = builder.define('themeOverlayOpacity', 0.4);
  final platformStyle = builder.group('platformStyle', PlatformStyleConfig.new);
  final albumArt = builder.group('albumArt', AlbumArtConfig.new);
  final customImage = builder.group('customImage', CustomImageConfig.new);
}

final class PlatformStyleConfig(super.builder) extends ConfigGroup {
  final windows = builder.defineEnum(
    'windows',
    WindowsWindowStyle.acrylic,
    values: WindowsWindowStyle.values,
  );
}

final class AlbumArtConfig(super.builder) extends ConfigGroup {
  final fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final blurRadius = builder.define('blurRadius', 20.0);
}

final class CustomImageConfig(super.builder) extends ConfigGroup {
  final fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final blurRadius = builder.define('blurRadius', 20.0);
}

final class SurfaceConfig(super.builder) extends ConfigGroup {
  final blurRadius = builder.define('blurRadius', 20.0);
  final opacityLow = builder.define('opacityLow', 0.2);
  final opacityMid = builder.define('opacityMid', 0.4);
  final opacityHigh = builder.define('opacityHigh', 0.6);
}

final class PerformanceMetricsConfig(super.builder) extends ConfigGroup {
  final metricsVisibility = builder.defineMap('metricsVisibility', const <String, bool>{
    'frameRate': false,
    'frameTime': false,
    'uiTime': false,
    'rasterTime': false,
    'fps': false,
    'averageFrameTime': false,
    'minFrameTime': false,
    'maxFrameTime': false,
    'cpuUsage': false,
    'gpuUsage': false,
    'gpuVram': false,
    'gpuShared': false,
    'ramPrivate': false,
    'ramRss': false,
    'ramCommitted': false,
    'ramTotal': false,
  });
}

final class LayoutEditorConfig(super.builder) extends ConfigGroup {
  final leftBarWidth = builder.define('leftBarWidth', 260.0);
}

final class AudioConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<double> volume = builder.define('volume', 75.0);
  final ConfigEntry<bool> isMuted = builder.define('isMuted', false);
  final ConfigEntry<PlaybackRepeatMode> repeatMode = builder.defineEnum(
    'repeatMode',
    PlaybackRepeatMode.off,
    values: PlaybackRepeatMode.values,
  );
  final ConfigEntry<bool> isShuffle = builder.define('isShuffle', false);
  final ConfigEntry<TimeLabelType> timeLabelType = builder.defineEnum(
    'timeLabelType',
    TimeLabelType.totalTime,
    values: TimeLabelType.values,
  );
  final ConfigEntry<String> audioDevice = builder.define('audioDevice', 'auto');
  final ConfigEntry<AudioGaplessMode> gapless = builder.defineEnum(
    'gapless',
    AudioGaplessMode.weak,
    values: AudioGaplessMode.values,
  );
  final ConfigEntry<AudioReplayGainMode> replayGain = builder.defineEnum(
    'replayGain',
    AudioReplayGainMode.off,
    values: AudioReplayGainMode.values,
  );
}

// ====== Layout Config ===========================================================================

final class LayoutConfig(super.builder) extends TypedConfig {
  final shellLayout = builder.define<LayoutNode>(
    'shellLayout',
    defaultShellLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultShellLayout,
    toJson: (value) => value.toJson(),
  );

  final titleBarLayout = builder.define<LayoutNode>(
    'titleBarLayout',
    defaultTitleBarLayout,
    fromJson: (json) {
      final parsed = LayoutNode.tryFromJson(json);
      if (parsed == null ||
          !LayoutOps.containsAllWidgetTypes(parsed, requiredTitleBarWidgetTypes)) {
        return defaultTitleBarLayout;
      }
      return parsed;
    },
    toJson: (value) => value.toJson(),
  );

  final sidebarLayout = builder.define<LayoutNode>(
    'sidebarLayout',
    defaultSidebarLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultSidebarLayout,
    toJson: (value) => value.toJson(),
  );

  final playerBarLayout = builder.define<LayoutNode>(
    'playerBarLayout',
    defaultPlayerBarLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultPlayerBarLayout,
    toJson: (value) => value.toJson(),
  );
}

// ====== Riverpod Stuff ==========================================================================

final _entryProviderCache = Expando<Object>();

/// Extension to add a reactive [provider] getter to [ConfigEntry].
extension ConfigEntryRiverpodX<T> on ConfigEntry<T> {
  Provider<T> get provider {
    final cached = _entryProviderCache[this];
    if (cached != null) return cached as Provider<T>;

    final created = Provider<T>((ref) {
      final sub = changes.listen((_) => ref.invalidateSelf());
      ref.onDispose(sub.cancel);
      return value;
    });
    _entryProviderCache[this] = created;
    return created;
  }
}

final appConfigProvider = Provider<AppConfig>((ref) {
  throw UnimplementedError('appConfigProvider must be initialized in main.dart');
});

final layoutConfigProvider = Provider<LayoutConfig>((ref) {
  throw UnimplementedError('layoutConfigProvider must be initialized in main.dart');
});
