import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/theme/app_theme.dart';

/// Result of extracting a Material You seed color from album artwork.
typedef DynamicSeedResult = ({int seedArgb, bool isAchromatic});

const int _sampleMaxExtent = 64;

const int _darkSuccessArgb = 0xFF81C784;
const int _darkWarningArgb = 0xFFE6C047;
const int _darkInfoArgb = 0xFF64B5F6;

const int _lightSuccessArgb = 0xFF2E7D32;
const int _lightWarningArgb = 0xFFB26A00;
const int _lightInfoArgb = 0xFF1565C0;

/// Quantizes raw RGBA8888 pixel bytes and selects the best Material You seed color.
///
/// Pure and isolate-safe. Returns `null` when [rgbaBytes] contains no usable opaque pixels, or
/// an achromatic result (`isAchromatic: true`) for grayscale/monochrome artwork.
Future<DynamicSeedResult?> extractSeedFromRgbaBytes(Uint8List rgbaBytes) async {
  if (rgbaBytes.length < 4) return null;

  final argbPixels = <int>[];
  for (var i = 0; i + 3 < rgbaBytes.length; i += 4) {
    final r = rgbaBytes[i];
    final g = rgbaBytes[i + 1];
    final b = rgbaBytes[i + 2];
    final a = rgbaBytes[i + 3];
    if (a < 128) continue;
    argbPixels.add(0xFF000000 | (r << 16) | (g << 8) | b);
  }

  if (argbPixels.isEmpty) return null;

  final quantized = await QuantizerCelebi().quantize(argbPixels, 128);
  final scored = Score.score(
    quantized.colorToCount,
    desired: 1,
    fallbackColorARGB: 0,
    filter: true,
  );
  if (scored.isEmpty || scored.first == 0) {
    return (seedArgb: 0xFF808080, isAchromatic: true);
  }
  return (seedArgb: scored.first, isAchromatic: false);
}

/// Decodes [provider] into downscaled RGBA8888 bytes (`64×64` max).
///
/// Uses a direct codec path for [MemoryImage] to avoid polluting Flutter's tightly capped
/// `imageCache`, and disposes all temporary GPU image handles immediately.
Future<Uint8List?> _decodeArtworkToRgba(ImageProvider provider) async {
  if (provider is MemoryImage) {
    if (provider.bytes.isEmpty) return null;
    try {
      final codec = await ui.instantiateImageCodec(
        provider.bytes,
        targetWidth: _sampleMaxExtent,
        targetHeight: _sampleMaxExtent,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final byteData = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
          return byteData?.buffer.asUint8List();
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  final resized = ResizeImage(
    provider,
    width: _sampleMaxExtent,
    height: _sampleMaxExtent,
    policy: ResizeImagePolicy.fit,
  );
  final stream = resized.resolve(ImageConfiguration.empty);
  final completer = Completer<ImageInfo?>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) {
        completer.complete(info);
      } else {
        info.dispose();
      }
    },
    onError: (_, _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    },
  );
  stream.addListener(listener);

  final info = await completer.future;
  if (info == null) return null;
  try {
    final byteData = await info.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return byteData?.buffer.asUint8List();
  } catch (_) {
    return null;
  } finally {
    info.dispose();
  }
}

/// Extracts a Material You seed color from [provider] with quantization offloaded to an isolate.
Future<DynamicSeedResult?> extractDynamicSeed(ImageProvider provider) async {
  final rgba = await _decodeArtworkToRgba(provider);
  if (rgba == null || rgba.isEmpty) return null;
  return Isolate.run(() => extractSeedFromRgbaBytes(rgba));
}

/// Builds a full dark + light Material You [AppTheme] from [seedColor].
AppTheme buildMaterialYouTheme({
  required Color seedColor,
  required DynamicSchemeVariant variant,
  double contrastLevel = 0.0,
  bool isAchromatic = false,
}) {
  final effectiveVariant = isAchromatic ? DynamicSchemeVariant.monochrome : variant;
  final isMonochrome = effectiveVariant == DynamicSchemeVariant.monochrome;
  final seedArgb = seedColor.toARGB32();

  Color resolveSemantic(int baseArgb) =>
      Color(isMonochrome ? baseArgb : Blend.harmonize(baseArgb, seedArgb));

  final darkScheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: Brightness.dark,
    dynamicSchemeVariant: effectiveVariant,
    contrastLevel: contrastLevel,
  );
  final lightScheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: Brightness.light,
    dynamicSchemeVariant: effectiveVariant,
    contrastLevel: contrastLevel,
  );

  return AppTheme(
    id: -1,
    name: 'Dynamic',
    dark: ColorPalette.fromMaterialScheme(
      darkScheme,
      success: resolveSemantic(_darkSuccessArgb),
      warning: resolveSemantic(_darkWarningArgb),
      info: resolveSemantic(_darkInfoArgb),
    ),
    light: ColorPalette.fromMaterialScheme(
      lightScheme,
      success: resolveSemantic(_lightSuccessArgb),
      warning: resolveSemantic(_lightWarningArgb),
      info: resolveSemantic(_lightInfoArgb),
    ),
  );
}
