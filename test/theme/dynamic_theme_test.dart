import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/theme/app_theme.dart';
import 'package:nordplayer/theme/dynamic_theme_generator.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

Uint8List _solidRgba(int r, int g, int b, {int a = 255, int pixelCount = 256}) {
  final bytes = Uint8List(pixelCount * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = r;
    bytes[i + 1] = g;
    bytes[i + 2] = b;
    bytes[i + 3] = a;
  }
  return bytes;
}

class _TestAlbumArtNotifier extends Notifier<ImageProvider?> {
  @override
  ImageProvider? build() => null;

  void setArtwork(ImageProvider? value) => state = value;
}

final _testAlbumArtProvider = NotifierProvider<_TestAlbumArtNotifier, ImageProvider?>(
  _TestAlbumArtNotifier.new,
);

Future<void> _pumpMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('extractSeedFromRgbaBytes', () {
    test('extracts chromatic seeds matching dominant hue', () async {
      final redResult = await extractSeedFromRgbaBytes(_solidRgba(230, 30, 30));
      expect(redResult, isNotNull);
      expect(redResult!.isAchromatic, isFalse);
      final redHct = Hct.fromInt(redResult.seedArgb);
      expect(redHct.chroma, greaterThan(20.0));
      expect(redHct.hue, lessThan(60.0));

      final greenResult = await extractSeedFromRgbaBytes(_solidRgba(30, 210, 60));
      expect(greenResult, isNotNull);
      expect(greenResult!.isAchromatic, isFalse);
      final greenHct = Hct.fromInt(greenResult.seedArgb);
      expect(greenHct.hue, inInclusiveRange(100.0, 180.0));

      final blueResult = await extractSeedFromRgbaBytes(_solidRgba(30, 90, 235));
      expect(blueResult, isNotNull);
      expect(blueResult!.isAchromatic, isFalse);
      final blueHct = Hct.fromInt(blueResult.seedArgb);
      expect(blueHct.hue, inInclusiveRange(230.0, 310.0));
    });

    test('marks pure grayscale artwork as achromatic instead of falling back to blue', () async {
      for (final bytes in [
        _solidRgba(0, 0, 0),
        _solidRgba(255, 255, 255),
        _solidRgba(128, 128, 128),
      ]) {
        final result = await extractSeedFromRgbaBytes(bytes);
        expect(result, isNotNull);
        expect(result!.isAchromatic, isTrue);
      }
    });

    test('returns null for empty or fully transparent pixel buffers', () async {
      expect(await extractSeedFromRgbaBytes(Uint8List(0)), isNull);
      expect(await extractSeedFromRgbaBytes(_solidRgba(255, 0, 0, a: 0)), isNull);
    });
  });

  group('buildMaterialYouTheme', () {
    test('builds complete dark and light palettes with semantic extension', () {
      final theme = buildMaterialYouTheme(
        seedColor: const Color(0xFFE04055),
        variant: DynamicSchemeVariant.tonalSpot,
      );

      expect(theme.name, 'Dynamic');
      expect(theme.dark, isNotNull);
      expect(theme.light, isNotNull);
      expect(theme.dark!.brightness, Brightness.dark);
      expect(theme.light!.brightness, Brightness.light);

      expect(theme.darkTheme.brightness, Brightness.dark);
      expect(theme.lightTheme.brightness, Brightness.light);
      expect(theme.darkTheme.extension<AppSemanticColors>(), isNotNull);
      expect(theme.lightTheme.extension<AppSemanticColors>(), isNotNull);
    });

    test('forces monochrome palette when isAchromatic is true', () {
      const seed = Color(0xFF3388FF);
      final forcedMonochrome = buildMaterialYouTheme(
        seedColor: seed,
        variant: DynamicSchemeVariant.vibrant,
        isAchromatic: true,
      );
      final explicitMonochrome = buildMaterialYouTheme(
        seedColor: seed,
        variant: DynamicSchemeVariant.monochrome,
      );
      final vibrant = buildMaterialYouTheme(seedColor: seed, variant: DynamicSchemeVariant.vibrant);

      expect(forcedMonochrome.dark!.primary, equals(explicitMonochrome.dark!.primary));
      expect(forcedMonochrome.light!.primary, equals(explicitMonochrome.light!.primary));
      expect(forcedMonochrome.dark!.primary, isNot(equals(vibrant.dark!.primary)));
    });
  });

  group('Dynamic theme Riverpod providers', () {
    late Directory tempDir;
    late AppConfig appConfig;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('nordplayer_dynamic_theme_test_');
      appConfig = await TypedConfig.initialize(
        configFile: File(p.join(tempDir.path, 'config.json')),
        create: AppConfig.new,
        watchConfigFile: false,
        saveDefaultValues: false,
        schemaVersion: currentSchemaVersion,
      );
    });

    tearDown(() async {
      appConfig.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ProviderContainer createContainer({
      required Future<DynamicSeedResult?> Function(ImageProvider) extractor,
    }) {
      return ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(appConfig),
          currentAlbumArtProvider.overrideWith((ref) => ref.watch(_testAlbumArtProvider)),
          dynamicSeedExtractorProvider.overrideWithValue(extractor),
        ],
      );
    }

    test('returns static theme and skips extraction when disabled', () async {
      var calls = 0;
      final container = createContainer(
        extractor: (_) async {
          calls++;
          return (seedArgb: 0xFFE53935, isAchromatic: false);
        },
      );
      addTearDown(container.dispose);

      final art1 = MemoryImage(Uint8List.fromList([1]));
      container.read(_testAlbumArtProvider.notifier).setArtwork(art1);
      await _pumpMicrotasks();

      expect(container.read(appThemeProvider).name, 'Nord');
      expect(calls, 0);
    });

    test('extracts seed, caches it across variant/contrast changes, and hits LRU', () async {
      var calls = 0;
      final seeds = <int, int>{1: 0xFFE53935, 2: 0xFF1E88E5};
      appConfig.dynamicColorTheme.enabled.value = true;

      final container = createContainer(
        extractor: (provider) async {
          calls++;
          final id = (provider as MemoryImage).bytes.first;
          return (seedArgb: seeds[id]!, isAchromatic: false);
        },
      );
      addTearDown(container.dispose);

      // Keep provider watched just like NordplayerApp does.
      final sub = container.listen(appThemeProvider, (_, _) {});
      addTearDown(sub.close);

      // With null artwork, stays on the static theme without invoking extraction.
      await _pumpMicrotasks();
      expect(container.read(appThemeProvider).name, 'Nord');
      expect(calls, 0);

      final art1 = MemoryImage(Uint8List.fromList([1]));
      final art2 = MemoryImage(Uint8List.fromList([2]));

      container.read(_testAlbumArtProvider.notifier).setArtwork(art1);
      await _pumpMicrotasks();

      final initialDynamic = container.read(appThemeProvider);
      expect(initialDynamic.name, 'Dynamic');
      expect(calls, 1);

      // Changing variant and contrast updates theme synchronously without re-extracting.
      appConfig.dynamicColorTheme.variant.value = DynamicSchemeVariant.vibrant;
      appConfig.dynamicColorTheme.contrast.value = DynamicThemeContrast.high;
      await _pumpMicrotasks();

      final updatedDynamic = container.read(appThemeProvider);
      expect(updatedDynamic.name, 'Dynamic');
      expect(updatedDynamic.dark!.primary, isNot(equals(initialDynamic.dark!.primary)));
      expect(calls, 1);

      // Switch to art2 (debounced).
      container.read(_testAlbumArtProvider.notifier).setArtwork(art2);
      await Future<void>.delayed(const Duration(milliseconds: 170));
      expect(calls, 2);

      // Switch back to art1 -> served immediately from LRU cache.
      container.read(_testAlbumArtProvider.notifier).setArtwork(art1);
      await _pumpMicrotasks();
      expect(calls, 2);
    });

    test('debounces rapid track skips and reverts smoothly when artwork becomes null', () async {
      final extractedIds = <int>[];
      appConfig.dynamicColorTheme.enabled.value = true;

      final container = createContainer(
        extractor: (provider) async {
          final id = (provider as MemoryImage).bytes.first;
          extractedIds.add(id);
          return (seedArgb: 0xFF000000 | (id << 16) | 0x8040, isAchromatic: false);
        },
      );
      addTearDown(container.dispose);

      final sub = container.listen(appThemeProvider, (_, _) {});
      addTearDown(sub.close);

      final art1 = MemoryImage(Uint8List.fromList([1]));
      final art2 = MemoryImage(Uint8List.fromList([2]));
      final art3 = MemoryImage(Uint8List.fromList([3]));

      // Initial idle -> art1 starts immediately.
      container.read(_testAlbumArtProvider.notifier).setArtwork(art1);
      await _pumpMicrotasks();
      expect(extractedIds, [1]);
      expect(container.read(appThemeProvider).name, 'Dynamic');

      // Rapid skip art2 -> art3 within debounce window should only extract art3.
      container.read(_testAlbumArtProvider.notifier).setArtwork(art2);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      container.read(_testAlbumArtProvider.notifier).setArtwork(art3);
      await Future<void>.delayed(const Duration(milliseconds: 170));
      expect(extractedIds, [1, 3]);

      // Clearing artwork reverts to selected static theme after debounce.
      appConfig.colorTheme.value = 'graphite';
      container.read(_testAlbumArtProvider.notifier).setArtwork(null);
      await Future<void>.delayed(const Duration(milliseconds: 170));
      expect(container.read(appThemeProvider).name, 'Graphite');
    });
  });
}
