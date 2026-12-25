import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';

/// Semantic elevation levels that define spatial depth and surface opacity.
///
/// Maps directly to the app's surface container color ramp and resolves mode-aware
/// opacities depending on the active [WindowBackdropType].
enum SurfaceElevation {
  /// Subtle background tier for nested groups and secondary cards.
  low,

  /// Default elevation tier for the main shell panel (title bar, sidebar, player bar).
  mid,

  /// Elevated tier for floating overlays such as context menus, popovers, and dialogs.
  high,
}

/// An adaptive container that resolves theme surface colors, backdrop-aware opacities,
/// outer drop shadows, and conditional backdrop blur.
class const AdaptiveSurface({
  super.key,

  /// The visual depth and opacity tier of the surface.
  ///
  /// Controls which surface container color is resolved from [ColorScheme] and which opacity
  /// setting applies when floating over non-solid window backdrops.
  final SurfaceElevation elevation = .mid,

  /// The corner rounding radius of the surface in pixels.
  final double cornerRadius = 0.0,

  /// Space to inset [child] inside the surface bounds.
  final EdgeInsetsGeometry? padding,

  /// An optional explicit width constraint for the surface.
  final double? width,

  /// An optional explicit height constraint for the surface.
  final double? height,

  /// Whether to project a soft drop shadow behind the surface.
  final bool showShadow = false,

  /// Whether to apply a local Gaussian blur (`surface.blurRadius`) behind the surface whenever
  /// the window backdrop is non-solid and blur radius is > 0.
  final bool alwaysBlur = false,

  /// The widget content rendered inside this surface.
  required final Widget child,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == .dark;

    final appConfig = ref.watch(appConfigProvider);
    final backdropType = ref.watch(appConfig.windowBackdrop.type.provider);
    final surfaceBlurRadius = alwaysBlur && backdropType != .solid
        ? ref.watch(appConfig.surface.blurRadius.provider)
        : 0.0;

    final baseColor = switch (elevation) {
      .low => colorScheme.surfaceContainerLow,
      .mid => colorScheme.surfaceContainer,
      .high => colorScheme.surfaceContainerHigh,
    };

    final Color effectiveColor;
    if (backdropType == .solid) {
      effectiveColor = baseColor;
    } else {
      final opacityProvider = switch (elevation) {
        .low => appConfig.surface.opacityLow.provider,
        .mid => appConfig.surface.opacityMid.provider,
        .high => appConfig.surface.opacityHigh.provider,
      };
      final opacity = ref.watch(opacityProvider).clamp(0.0, 1.0);
      effectiveColor = baseColor.withValues(alpha: opacity);
    }

    final isTranslucent = effectiveColor.a < 1.0;
    final effectiveShadows = _resolveShadows(isDark: isDark, isTranslucent: isTranslucent);
    final hasRounding = cornerRadius > 0.0;
    final borderRadius = hasRounding ? BorderRadius.circular(cornerRadius) : null;
    final content = padding != null ? Padding(padding: padding!, child: child) : child;

    if (surfaceBlurRadius > 0.0) {
      final blurredStack = Stack(
        fit: .passthrough,
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: surfaceBlurRadius,
                sigmaY: surfaceBlurRadius,
                tileMode: .clamp,
              ),
              // Replace unblurred pixels so sharp UI does not bleed through on translucent backdrops.
              blendMode: BlendMode.src,
              child: ColoredBox(color: effectiveColor),
            ),
          ),
          content,
        ],
      );

      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: effectiveShadows),
        child: hasRounding
            ? ClipRRect(borderRadius: borderRadius!, child: blurredStack)
            : ClipRect(child: blurredStack),
      );
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: effectiveColor,
        borderRadius: borderRadius,
        boxShadow: effectiveShadows,
      ),
      child: hasRounding ? ClipRRect(borderRadius: borderRadius!, child: content) : content,
    );
  }

  List<BoxShadow>? _resolveShadows({required bool isDark, required bool isTranslucent}) {
    if (!showShadow) return null;

    final alphaKey = isDark ? 0.28 : 0.14;
    final alphaAmbient = isDark ? 0.12 : 0.06;
    // Use outer blur with Offset.zero on translucent glass surfaces so the cutout matches the
    // surface bounds exactly (a vertical offset leaves a transparent gap beneath the bottom edge
    // and bleeds shadow into the top).
    final blurStyle = isTranslucent ? BlurStyle.outer : BlurStyle.normal;
    Offset shadowOffset(double dy) => isTranslucent ? Offset.zero : Offset(0, dy);

    return switch (elevation) {
      .low => [
        BoxShadow(
          color: Colors.black.withValues(alpha: alphaAmbient),
          blurRadius: 8,
          offset: shadowOffset(2),
          blurStyle: blurStyle,
        ),
      ],
      .mid => [
        BoxShadow(
          color: Colors.black.withValues(alpha: alphaKey),
          blurRadius: 12,
          offset: shadowOffset(4),
          blurStyle: blurStyle,
        ),
      ],
      .high => [
        BoxShadow(
          color: Colors.black.withValues(alpha: alphaKey),
          blurRadius: 20,
          offset: shadowOffset(8),
          blurStyle: blurStyle,
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: alphaAmbient),
          blurRadius: 6,
          offset: shadowOffset(2),
          blurStyle: blurStyle,
        ),
      ],
    };
  }
}
