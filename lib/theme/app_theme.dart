import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/theme/dynamic_theme_generator.dart';
import 'package:nordplayer/theme/graphite.dart';
import 'package:nordplayer/theme/nord_theme.dart';

/// All available static themes.
final availableThemes = <AppTheme>[nordTheme, graphiteTheme];

/// Selected static fallback theme based on user setting.
final Provider<AppTheme> staticThemeProvider = Provider<AppTheme>((ref) {
  final appConfig = ref.watch(appConfigProvider);
  final selectedTheme = ref.watch(appConfig.colorTheme.provider);

  return availableThemes.firstWhere(
    (theme) => theme.name.toLowerCase() == selectedTheme.toLowerCase(),
    orElse: () => nordTheme,
  );
});

/// Injectable seed extractor for dynamic album-art theming (overridable in tests).
final Provider<Future<DynamicSeedResult?> Function(ImageProvider)> dynamicSeedExtractorProvider =
    Provider<Future<DynamicSeedResult?> Function(ImageProvider)>((ref) => extractDynamicSeed);

/// Extracts and caches the Material You seed color for the currently playing album artwork.
final NotifierProvider<DynamicAlbumSeedNotifier, DynamicSeedResult?> dynamicAlbumSeedProvider =
    NotifierProvider<DynamicAlbumSeedNotifier, DynamicSeedResult?>(DynamicAlbumSeedNotifier.new);

class DynamicAlbumSeedNotifier extends Notifier<DynamicSeedResult?> {
  static const int _maxCachedSeeds = 64;
  static const Duration _artworkSwitchDebounce = Duration(milliseconds: 120);

  final Map<ImageProvider, DynamicSeedResult> _seedCache = {};
  Timer? _debounceTimer;
  int _generation = 0;

  @override
  DynamicSeedResult? build() {
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _debounceTimer = null;
      ++_generation;
    });

    final appConfig = ref.watch(appConfigProvider);
    final isEnabled = ref.watch(appConfig.dynamicColorTheme.enabled.provider);
    if (!isEnabled) return null;

    ref.listen<ImageProvider?>(currentAlbumArtProvider, (prev, next) {
      if (prev != next) {
        _scheduleArtworkChange(next);
      }
    });

    final initialArt = ref.read(currentAlbumArtProvider);
    if (initialArt == null) return null;

    final cached = _touchCache(initialArt);
    if (cached != null) return cached;

    unawaited(_extractAndCommit(initialArt));
    return null;
  }

  void _scheduleArtworkChange(ImageProvider? nextArtwork) {
    _debounceTimer?.cancel();
    _debounceTimer = null;

    if (nextArtwork != null) {
      final cached = _touchCache(nextArtwork);
      if (cached != null) {
        ++_generation;
        state = cached;
        return;
      }
    }

    if (state == null) {
      if (nextArtwork == null) {
        ++_generation;
        return;
      }
      unawaited(_extractAndCommit(nextArtwork));
      return;
    }

    ++_generation;
    _debounceTimer = Timer(_artworkSwitchDebounce, () {
      _debounceTimer = null;
      if (!ref.mounted) return;
      if (nextArtwork == null) {
        ++_generation;
        state = null;
      } else {
        unawaited(_extractAndCommit(nextArtwork));
      }
    });
  }

  Future<void> _extractAndCommit(ImageProvider artwork) async {
    final generation = ++_generation;
    final extractor = ref.read(dynamicSeedExtractorProvider);
    final result = await extractor(artwork);
    if (!ref.mounted || generation != _generation) return;

    if (result != null) {
      _seedCache.remove(artwork);
      _seedCache[artwork] = result;
      while (_seedCache.length > _maxCachedSeeds) {
        _seedCache.remove(_seedCache.keys.first);
      }
      state = result;
    } else {
      state = null;
    }
  }

  DynamicSeedResult? _touchCache(ImageProvider key) {
    final hit = _seedCache.remove(key);
    if (hit != null) {
      _seedCache[key] = hit;
    }
    return hit;
  }
}

/// Active theme resolved from dynamic album-art theme or the selected static fallback theme.
final Provider<AppTheme> appThemeProvider = Provider<AppTheme>((ref) {
  final seed = ref.watch(dynamicAlbumSeedProvider);
  if (seed == null) return ref.watch(staticThemeProvider);

  final dynamicConfig = ref.watch(appConfigProvider).dynamicColorTheme;
  return buildMaterialYouTheme(
    seedColor: Color(seed.seedArgb),
    variant: ref.watch(dynamicConfig.variant.provider),
    contrastLevel: ref.watch(dynamicConfig.contrast.provider).level,
    isAchromatic: seed.isAchromatic,
  );
});

class AppTheme({
  required final int id,
  required final String name,
  final ColorPalette? dark,
  final ColorPalette? light,
}) {
  this : assert(dark != null || light != null, 'Must provide at least one palette (light or dark)');

  bool get supportsDark => dark != null;
  bool get supportsLight => light != null;
  bool get isSingleMode => dark == null || light == null;

  /// Effective light theme.
  /// If no light palette exists, falls back safely to dark
  /// so the app never shows Flutter's default purple theme.
  late final ThemeData lightTheme = (light ?? dark)!.toThemeData();

  /// Effective dark theme.
  /// If no dark palette exists, falls back safely to light.
  late final ThemeData darkTheme = (dark ?? light)!.toThemeData();

  /// Resolves user's preferred ThemeMode against what this theme actually supports.
  ThemeMode resolveThemeMode(ThemeMode preferred) {
    if (dark != null && light == null) return ThemeMode.dark;
    if (light != null && dark == null) return ThemeMode.light;
    return preferred;
  }
}

class ColorPalette({
  required final Brightness brightness,
  // Accents
  required final Color primary, // Play button, active track, seekbar progress
  required final Color secondary, // Secondary highlights, chips
  required final Color tertiary, // Contrasting accent (e.g. layout widgets/components)
  // Surfaces (Material 3 Surface Elevation Ramp)
  required final Color surface, // App background / scaffold / base canvas
  final Color? surfaceContainerLow, // Section groups
  required final Color surfaceContainer, // Sidebar, bottom player bar, panels
  required final Color surfaceContainerHigh, // Menus, popovers, dialogs
  // Typography & Borders
  required final Color text, // Main text
  required final Color textMuted, // Secondary artist names, timestamps, subtitles
  required final Color border, // Dividers, panel outlines
  required final Color outline, // Search bar outlines, switch outlines
  // Semantics
  required final Color success,
  required final Color warning,
  required final Color error,
  required final Color info,
  final ColorScheme? materialColorScheme,
}) {
  /// Builds a [ColorPalette] backed directly by a generated Material 3 [ColorScheme].
  factory fromMaterialScheme(
    ColorScheme scheme, {
    required Color success,
    required Color warning,
    required Color info,
  }) {
    return ColorPalette(
      brightness: scheme.brightness,
      primary: scheme.primary,
      secondary: scheme.secondary,
      tertiary: scheme.tertiary,
      surface: scheme.surface,
      surfaceContainerLow: scheme.surfaceContainerLow,
      surfaceContainer: scheme.surfaceContainer,
      surfaceContainerHigh: scheme.surfaceContainerHigh,
      text: scheme.onSurface,
      textMuted: scheme.onSurfaceVariant,
      border: scheme.outlineVariant,
      outline: scheme.outline,
      success: success,
      warning: warning,
      error: scheme.error,
      info: info,
      materialColorScheme: scheme,
    );
  }
}

@immutable
class const AppSemanticColors({
  required final Color success,
  required final Color warning,
  required final Color info,
  required final Color error,
}) extends ThemeExtension<AppSemanticColors> {
  @override
  AppSemanticColors copyWith({Color? success, Color? warning, Color? info, Color? error}) {
    return AppSemanticColors(
      success: success ?? this.success,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      error: error ?? this.error,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

extension ColorPaletteExtension on ColorPalette {
  /// Map color palette to material 3 ThemeData using the macOS HIG typography scale.
  ThemeData toThemeData({String fontFamily = 'inter', List<String>? fontFallbacks}) {
    final isDark = brightness == Brightness.dark;

    // Build the Material 3 ColorScheme
    final colorScheme =
        materialColorScheme ??
        ColorScheme(
          brightness: brightness,

          // Accents
          primary: primary,
          onPrimary: isDark ? surface : Colors.white,
          primaryContainer: Color.lerp(surfaceContainerHigh, primary, 0.22)!,
          onPrimaryContainer: text,
          secondary: secondary,
          onSecondary: isDark ? surface : Colors.white,
          tertiary: tertiary,
          onTertiary: isDark ? surface : Colors.white,

          // Surface Elevation Ramp
          surface: surface,
          surfaceContainerLow: surfaceContainerLow ?? Color.lerp(surface, surfaceContainer, 0.5)!,
          surfaceContainer: surfaceContainer,
          surfaceContainerHigh: surfaceContainerHigh,

          // Typography
          onSurface: text,
          onSurfaceVariant: textMuted,

          // Inverse
          inverseSurface: text,
          onInverseSurface: surface,

          // Outlines
          outline: outline,
          outlineVariant: border,

          // Errors
          error: error,
          onError: isDark ? surface : Colors.white,
        );

    final textTheme = _buildMacOsTextTheme(
      colorScheme,
      fontFamily: fontFamily,
      fontFallbacks: fontFallbacks,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallbacks,
      textTheme: textTheme,
      tooltipTheme: TooltipThemeData(
        textStyle: textTheme.labelMedium?.copyWith(color: colorScheme.onInverseSurface),
      ),
      scaffoldBackgroundColor: surface,

      sliderTheme: const SliderThemeData(
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6.0, pressedElevation: 4.0),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 14.0),
      ),

      // Disable full-window GPU snapshotting during Material route transitions on desktop, which
      // leaks Windows Shared GPU memory on every push/pop.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: ZoomPageTransitionsBuilder(allowSnapshotting: false),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(allowSnapshotting: false),
        },
      ),

      extensions: [AppSemanticColors(success: success, warning: warning, info: info, error: error)],
    );
  }
}

/// Maps Apple's macOS HIG typography scale into Material 3 [TextTheme] slots.
/// https://developer.apple.com/design/human-interface-guidelines/typography#macOS-built-in-text-styles
///
/// Sets [fontFamily] and [fontFallbacks] on every style so non-widget consumers such as
/// [TextPainter] also resolve the default app font.
TextTheme _buildMacOsTextTheme(
  ColorScheme colorScheme, {
  required String fontFamily,
  List<String>? fontFallbacks,
}) {
  TextStyle style(double fontSize, double lineHeight, FontWeight fontWeight, Color color) =>
      TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: fontSize,
        height: lineHeight / fontSize,
        fontWeight: fontWeight,
        color: color,
      );

  final onSurface = colorScheme.onSurface;
  final onSurfaceVariant = colorScheme.onSurfaceVariant;

  return TextTheme(
    displayLarge: style(34, 41, FontWeight.w700, onSurface), // Hero Display
    displayMedium: style(26, 32, FontWeight.w700, onSurface), // Large Title Emphasized
    displaySmall: style(26, 32, FontWeight.w400, onSurface), // Large Title
    headlineLarge: style(22, 26, FontWeight.w400, onSurface), // Title 1
    headlineMedium: style(17, 22, FontWeight.w400, onSurface), // Title 2
    headlineSmall: style(15, 20, FontWeight.w400, onSurface), // Title 3
    titleLarge: style(22, 26, FontWeight.w600, onSurface), // Title 1 Emphasized
    titleMedium: style(15, 20, FontWeight.w600, onSurface), // Title 3 Emphasized
    titleSmall: style(13, 16, FontWeight.w600, onSurface), // Headline / Body Emphasized
    bodyLarge: style(13, 16, FontWeight.w400, onSurface), // Body
    bodyMedium: style(13, 16, FontWeight.w400, onSurface), // Body
    bodySmall: style(11, 14, FontWeight.w400, onSurfaceVariant), // Subheadline
    labelLarge: style(12, 16, FontWeight.w500, onSurface), // Callout Medium
    labelMedium: style(11, 14, FontWeight.w500, onSurfaceVariant), // Subheadline Medium
    labelSmall: style(10, 13, FontWeight.w500, onSurfaceVariant), // Caption 1 Medium
  );
}
