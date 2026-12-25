import 'package:material_ui/material_ui.dart' show BoxFit, DynamicSchemeVariant, ThemeMode;
import 'package:nordplayer/core/audio/audio_models.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/native_window/native_window_controller.dart';
import 'package:nordplayer/ui/shell/player_bar/progress_bar.dart' show TimeLabelType;
import 'package:typed_config/typed_config.dart';

final class AppConfig(super.builder) extends TypedConfig {
  static const int schemaVersion = 1;

  // ------ Appearance -----------------------------------------------------------------------------
  final ConfigEntry<ThemeMode> themeMode = builder.defineEnum(
    'themeMode',
    ThemeMode.system,
    values: ThemeMode.values,
  );
  final ConfigEntry<String> colorTheme = builder.define('colorTheme', 'nord');
  final DynamicColorThemeConfig dynamicColorTheme = builder.group(
    'dynamicColorTheme',
    DynamicColorThemeConfig.new,
  );
  final WindowBackdropConfig windowBackdrop = builder.group(
    'windowBackground',
    WindowBackdropConfig.new,
  );
  final SurfaceConfig surface = builder.group('surface', SurfaceConfig.new);

  // ------ Subsystems -----------------------------------------------------------------------------
  final PerformanceMetricsConfig performanceMetrics = builder.group(
    'performanceMetrics',
    PerformanceMetricsConfig.new,
  );
  final LayoutEditorConfig layoutEditor = builder.group('layoutEditor', LayoutEditorConfig.new);
  final LibraryConfig library = builder.group('library', LibraryConfig.new);
  final AudioConfig audio = builder.group('audio', AudioConfig.new);
  final NowPlayingConfig nowPlaying = builder.group('nowPlaying', NowPlayingConfig.new);
}

// ====== Appearance ===============================================================================

enum DynamicThemeContrast {
  standard(0.0),
  mediumLow(0.25),
  medium(0.5),
  mediumHigh(0.75),
  high(1.0);

  const DynamicThemeContrast(this.level);

  final double level;
}

final class DynamicColorThemeConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<bool> enabled = builder.define('enabled', false);
  final ConfigEntry<DynamicSchemeVariant> variant = builder.defineEnum(
    'variant',
    DynamicSchemeVariant.content,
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
  final ConfigEntry<WindowBackdropType> type = builder.defineEnum(
    'type',
    WindowBackdropType.solid,
    values: WindowBackdropType.values,
  );
  final ConfigEntry<double> themeOverlayOpacity = builder.define('themeOverlayOpacity', 0.4);
  final PlatformStyleConfig platformStyle = builder.group('platformStyle', PlatformStyleConfig.new);
  final AlbumArtConfig albumArt = builder.group('albumArt', AlbumArtConfig.new);
  final CustomImageConfig customImage = builder.group('customImage', CustomImageConfig.new);
}

final class PlatformStyleConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<WindowsWindowStyle> windows = builder.defineEnum(
    'windows',
    WindowsWindowStyle.acrylic,
    values: WindowsWindowStyle.values,
  );
}

final class AlbumArtConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<BoxFit> fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final ConfigEntry<double> blurRadius = builder.define('blurRadius', 100.0);
}

final class CustomImageConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<BoxFit> fit = builder.defineEnum('fit', BoxFit.cover, values: BoxFit.values);
  final ConfigEntry<double> blurRadius = builder.define('blurRadius', 20.0);
}

final class SurfaceConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<double> blurRadius = builder.define('blurRadius', 20.0);
  final ConfigEntry<double> opacityLow = builder.define('opacityLow', 0.2);
  final ConfigEntry<double> opacityMid = builder.define('opacityMid', 0.4);
  final ConfigEntry<double> opacityHigh = builder.define('opacityHigh', 0.6);
}

// ====== Subsystems ===============================================================================

final class PerformanceMetricsConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<Map<String, bool>> metricsVisibility = builder.defineMap(
    'metricsVisibility',
    const <String, bool>{
      'frameRate': true,
      'frameTime': true,
      'uiTime': false,
      'rasterTime': false,
      'fps': false,
      'averageFrameTime': false,
      'minFrameTime': false,
      'maxFrameTime': false,
      'cpuUsage': true,
      'gpuUsage': true,
      'gpuVram': false,
      'gpuShared': false,
      'ramPrivate': false,
      'ramRss': true,
      'ramCommitted': false,
      'ramTotal': false,
    },
  );
}

final class LayoutEditorConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<double> leftBarWidth = builder.define('leftBarWidth', 260.0);
}

const List<String> defaultArtistDelimiters = [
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

const List<String> defaultArtistDelimiterExclusions = [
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

final class LibraryConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<List<String>> directories = builder.defineList('directories', const []);
  final ConfigEntry<List<String>> ignoredDirectories = builder.defineList(
    'ignoredDirectories',
    const [],
  );
  final ConfigEntry<bool> watchDirectories = builder.define('watchDirectories', true);
  final ConfigEntry<List<String>> artistDelimiters = builder.defineList(
    'artistDelimiters',
    defaultArtistDelimiters,
  );
  final ConfigEntry<List<String>> artistDelimiterExclusions = builder.defineList(
    'artistDelimiterExclusions',
    defaultArtistDelimiterExclusions,
  );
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

final class NowPlayingConfig(super.builder) extends ConfigGroup {
  final ConfigEntry<bool> showLyrics = builder.define('showLyrics', true);
  final ConfigEntry<bool> fetchOnlineLyrics = builder.define('fetchOnlineLyrics', true);
  final ConfigEntry<bool> lyricsBlur = builder.define('lyricsBlur', true);
  final ConfigEntry<LyricsAlignment> lyricsAlignment = builder.defineEnum(
    'lyricsAlignment',
    LyricsAlignment.left,
    values: LyricsAlignment.values,
  );
}
