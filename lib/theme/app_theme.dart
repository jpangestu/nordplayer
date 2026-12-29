import 'package:material_ui/material_ui.dart';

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

  /// Resolves the active [ThemeData] for [preferredMode] and localizes its typography to match
  /// [MaterialApp], allowing [AnimatedTheme] to interpolate cleanly with `Theme.of(context)`.
  ThemeData resolveLocalizedThemeData(BuildContext context, ThemeMode preferredMode) {
    final effectiveMode = resolveThemeMode(preferredMode);
    final isDark =
        effectiveMode == .dark ||
        (effectiveMode == .system && MediaQuery.platformBrightnessOf(context) == .dark);
    final raw = isDark ? darkTheme : lightTheme;
    final scriptCategory =
        Localizations.of<MaterialLocalizations>(context, MaterialLocalizations)?.scriptCategory ??
        .englishLike;
    return ThemeData.localize(raw, raw.typography.geometryThemeFor(scriptCategory));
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
