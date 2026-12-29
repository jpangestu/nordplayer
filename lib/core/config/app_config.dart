// ignore_for_file: type_init_formals

import 'package:material_ui/material_ui.dart' show BoxFit, DynamicSchemeVariant, ThemeMode;
import 'package:nordplayer/core/audio/audio_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/native_window/native_window_controller.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart' show TimeLabelType;
import 'package:nordplayer/ui/shell/title_bar/performance_metrics/performance_metrics.dart'
    show PerformanceMetric;
import 'package:typed_config/typed_config.dart';

final class AppConfig(ConfigBuilder super.builder) extends TypedConfig {
  static const schemaVersion = 1;

  // ------ Appearance -----------------------------------------------------------------------------
  final themeMode = builder.defineEnum('themeMode', ThemeMode.system, values: ThemeMode.values);
  final colorTheme = builder.define('colorTheme', 'nord');
  final dynamicColorTheme = builder.group('dynamicColorTheme', DynamicColorThemeConfig.new);
  final windowBackdrop = builder.group('windowBackground', WindowBackdropConfig.new);
  final surface = builder.group('surface', SurfaceConfig.new);

  // ------ Subsystems -----------------------------------------------------------------------------
  final performanceMetrics = builder.group('performanceMetrics', PerformanceMetricsConfig.new);
  final layoutEditor = builder.group('layoutEditor', LayoutEditorConfig.new);
  final library = builder.group('library', LibraryConfig.new);
  final audio = builder.group('audio', AudioConfig.new);
  final nowPlaying = builder.group('nowPlaying', NowPlayingConfig.new);
}

// ====== Appearance ===============================================================================

enum DynamicThemeContrast(final double level) {
  standard(0.0),
  mediumLow(0.25),
  medium(0.5),
  mediumHigh(0.75),
  high(1.0),
}

final class DynamicColorThemeConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final variant = builder.defineEnum(
    'variant',
    DynamicSchemeVariant.content,
    values: DynamicSchemeVariant.values,
  );
  final contrast = builder.defineEnum(
    'contrast',
    DynamicThemeContrast.mediumLow,
    values: DynamicThemeContrast.values,
  );
}

enum WindowBackdropType { solid, platformStyle, albumArt, customImage }

final class WindowBackdropConfig(ConfigBuilder super.builder) extends ConfigGroup {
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

final class PlatformStyleConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final windows = builder.defineEnum(
    'windows',
    WindowsWindowStyle.acrylic,
    values: WindowsWindowStyle.values,
  );
}

final class AlbumArtConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final blurRadius = builder.define('blurRadius', 100.0);
}

final class CustomImageConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final blurRadius = builder.define('blurRadius', 20.0);
}

final class SurfaceConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final blurRadius = builder.define('blurRadius', 20.0);
  final opacityLow = builder.define('opacityLow', 0.2);
  final opacityMid = builder.define('opacityMid', 0.4);
  final opacityHigh = builder.define('opacityHigh', 0.6);
}

// ====== Subsystems ===============================================================================

final class PerformanceMetricsConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final metricsVisibility = builder.defineMap(
    'metricsVisibility',
    Map<String, bool>.unmodifiable({
      for (final metric in PerformanceMetric.values) metric.name: metric.defaultVisible,
    }),
  );
}

final class LayoutEditorConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final leftBarWidth = builder.define('leftBarWidth', 260.0);
  final useStaticTheme = builder.define('useStaticTheme', false);
}

const defaultArtistDelimiters = [
  ',',
  ';',
  '/',
  '+',
  '&',
  'feat.',
  'feat',
  'ft.',
  'ft',
  'featuring',
];

const defaultArtistDelimiterExclusions = [
  'Above & Beyond',
  'AC/DC',
  'Bondan Prakoso & Fade2Black',
  'Brooks & Dunn',
  'Bruce Springsteen & The E Street Band',
  'Crosby, Stills, Nash & Young',
  'Earth, Wind & Fire',
  'Fitz & The Tantrums',
  'Florence + The Machine',
  'Hall & Oates',
  'Katrina & The Waves',
  'Kool & The Gang',
  'Marina & The Diamonds',
  'Mumford & Sons',
  'Prince & The Revolution',
  'Simon & Garfunkel',
  'Sly & The Family Stone',
  'Tom Petty & The Heartbreakers',
  'Tyler, The Creator',
];

final class LibraryConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final directories = builder.defineList('directories', const <String>[]);
  final ignoredDirectories = builder.defineList('ignoredDirectories', const <String>[]);
  final watchDirectories = builder.define('watchDirectories', true);
  final artistDelimiters = builder.defineList('artistDelimiters', defaultArtistDelimiters);
  final artistDelimiterExclusions = builder.defineList(
    'artistDelimiterExclusions',
    defaultArtistDelimiterExclusions,
  );
}

final class AudioConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final volume = builder.define('volume', 75.0);
  final isMuted = builder.define('isMuted', false);
  final repeatMode = builder.defineEnum(
    'repeatMode',
    PlaybackRepeatMode.off,
    values: PlaybackRepeatMode.values,
  );
  final isShuffle = builder.define('isShuffle', false);
  final timeLabelType = builder.defineEnum(
    'timeLabelType',
    TimeLabelType.totalTime,
    values: TimeLabelType.values,
  );
  final audioDevice = builder.define('audioDevice', 'auto');
  final gapless = builder.defineEnum(
    'gapless',
    AudioGaplessMode.weak,
    values: AudioGaplessMode.values,
  );
  final replayGain = builder.defineEnum(
    'replayGain',
    AudioReplayGainMode.off,
    values: AudioReplayGainMode.values,
  );
}

final class NowPlayingConfig(ConfigBuilder super.builder) extends ConfigGroup {
  final showLyrics = builder.define('showLyrics', true);
  final fetchOnlineLyrics = builder.define('fetchOnlineLyrics', true);
  final lyricsBlur = builder.define('lyricsBlur', true);
  final lyricsAlignment = builder.defineEnum(
    'lyricsAlignment',
    LyricsAlignment.left,
    values: LyricsAlignment.values,
  );
}
