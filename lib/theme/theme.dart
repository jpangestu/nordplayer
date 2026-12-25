import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/theme/app_theme.dart';
import 'package:nordplayer/theme/dynamic_theme_generator.dart';
import 'package:nordplayer/theme/graphite.dart';
import 'package:nordplayer/theme/nord_theme.dart';

export 'app_theme.dart';
export 'dynamic_theme_generator.dart';
export 'graphite.dart';
export 'nord_theme.dart';

/// All available static themes.
final availableThemes = <AppTheme>[nordTheme, graphiteTheme];

/// Selected static fallback theme based on user setting.
final staticThemeProvider = Provider((ref) {
  final appConfig = ref.watch(appConfigProvider);
  final selectedTheme = ref.watch(appConfig.colorTheme.provider);

  return availableThemes.firstWhere(
    (theme) => theme.name.toLowerCase() == selectedTheme.toLowerCase(),
    orElse: () => nordTheme,
  );
});

/// Injectable seed extractor for dynamic album-art theming (overridable in tests).
final dynamicSeedExtractorProvider = Provider<Future<DynamicSeedResult?> Function(ImageProvider)>(
  (ref) => extractDynamicSeed,
);

/// Extracts and caches the Material You seed color for the currently playing album artwork.
final dynamicAlbumSeedProvider = NotifierProvider<DynamicAlbumSeedNotifier, DynamicSeedResult?>(
  DynamicAlbumSeedNotifier.new,
);

/// Active theme resolved from dynamic album-art theme or the selected static fallback theme.
final appThemeProvider = Provider((ref) {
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

// ====== Notifiers ================================================================================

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
