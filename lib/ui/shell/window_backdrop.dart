import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/window/native_window.dart';

/// Root window backdrop that coordinates native platform translucency (Mica/Acrylic),
/// blurred album art with edge-matched ambient fill, and the theme tint overlay behind [child].
class const WindowBackdrop({super.key, required final Widget child})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<WindowBackdrop> createState() => _WindowBackdropState();
}

class _WindowBackdropState extends ConsumerState<WindowBackdrop> {
  ImageInfo? _albumArtInfo;
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applyPlatformStyle();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backdropType = ref.read(ref.read(appConfigProvider).windowBackdrop.type.provider);
    _syncAlbumArtStream(needsAlbumArt: backdropType == .albumArt);
  }

  @override
  void dispose() {
    _clearAlbumArtStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.watch(appConfigProvider);
    final backdropType = ref.watch(appConfig.windowBackdrop.type.provider);
    final colorScheme = Theme.of(context).colorScheme;

    // Reactively update native window backdrop & image stream when config changes.
    ref.listen(appConfig.windowBackdrop.type.provider, (_, nextType) {
      _applyPlatformStyle();
      _syncAlbumArtStream(needsAlbumArt: nextType == .albumArt);
    });
    ref.listen(appConfig.windowBackdrop.platformStyle.windows.provider, (_, _) {
      if (Platform.isWindows &&
          ref.read(appConfig.windowBackdrop.type.provider) == .platformStyle) {
        _applyPlatformStyle();
      }
    });

    final themeOverlayOpacity = backdropType == .solid
        ? 0.0
        : ref.watch(appConfig.windowBackdrop.themeOverlayOpacity.provider).clamp(0.0, 1.0);

    final Widget backdropLayer = switch (backdropType) {
      .solid => ColoredBox(color: colorScheme.surface),
      .platformStyle => const SizedBox.expand(),
      .albumArt => _buildAlbumArtBackdrop(appConfig, colorScheme),
      // TODO: render configured custom image once custom image selection is implemented.
      .customImage => ColoredBox(color: colorScheme.surface),
    };

    return Stack(
      fit: .expand,
      children: [
        // Isolate all backdrop layers (blur + tint) so UI animations in widget.child never
        // force full-window Gaussian blur re-rasterization.
        RepaintBoundary(
          child: Stack(
            fit: .expand,
            children: [
              backdropLayer,
              if (backdropType != .solid && themeOverlayOpacity > 0.0)
                ColoredBox(color: colorScheme.surface.withValues(alpha: themeOverlayOpacity)),
            ],
          ),
        ),
        widget.child,
      ],
    );
  }

  Widget _buildAlbumArtBackdrop(AppConfig appConfig, ColorScheme colorScheme) {
    final blurRadius = ref.watch(appConfig.windowBackdrop.albumArt.blurRadius.provider);
    final fit = ref.watch(appConfig.windowBackdrop.albumArt.fit.provider);
    final image = _albumArtInfo?.image;

    if (image == null) {
      return ColoredBox(color: colorScheme.surface);
    }

    final needsAmbient = fit != .cover && fit != .fill;

    return Stack(
      fit: .expand,
      children: [
        if (needsAmbient)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(tileMode: .clamp, sigmaX: 20, sigmaY: 20),
            child: CustomPaint(
              painter: _ImageAmbientPainter(image: image, fit: fit),
              size: Size.infinite,
            ),
          ),
        ImageFiltered(
          enabled: blurRadius > 0.0,
          imageFilter: ui.ImageFilter.blur(
            tileMode: .clamp,
            sigmaX: blurRadius,
            sigmaY: blurRadius,
          ),
          child: RawImage(image: image, scale: _albumArtInfo!.scale, fit: fit),
        ),
      ],
    );
  }

  void _syncAlbumArtStream({required bool needsAlbumArt}) {
    if (!needsAlbumArt) {
      _clearAlbumArtStream();
      return;
    }
    _resolveAlbumArt();
  }

  // TODO: wire to the currently playing track's album art stream.
  void _resolveAlbumArt() {
    const assetImage = AssetImage('assets/album_art.jpg');
    final imageConfig = createLocalImageConfiguration(context);
    final newStream = assetImage.resolve(imageConfig);

    if (newStream.key == _imageStream?.key) return;

    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }

    _imageStream = newStream;
    _streamListener = ImageStreamListener((info, synchronousCall) {
      if (!mounted) {
        info.dispose();
        return;
      }
      final previous = _albumArtInfo;
      _albumArtInfo = info;
      previous?.dispose();
      if (!synchronousCall) {
        setState(() {});
      }
    });

    _imageStream!.addListener(_streamListener!);
  }

  void _clearAlbumArtStream() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
    _albumArtInfo?.dispose();
    _albumArtInfo = null;
  }

  void _applyPlatformStyle() {
    final appConfig = ref.read(appConfigProvider);
    final backdropType = ref.read(appConfig.windowBackdrop.type.provider);
    final nativeWindow = ref.read(nativeWindowProvider);
    final platformStyle = Platform.isWindows
        ? ref.read(appConfig.windowBackdrop.platformStyle.windows.provider)
        : null;

    nativeWindow.setWindowPlatformStyle(backdropType == .platformStyle ? platformStyle : null);
  }
}

/// Renders an edge-matched ambient background behind non-fill artwork (e.g. [BoxFit.contain],
/// [BoxFit.fitWidth]) by stretching thin perimeter strips of [image] into any letterboxed or
/// pillarboxed margins so Gaussian blur produces no dark edge halos.
class _ImageAmbientPainter({required final ui.Image image, required final BoxFit fit})
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || image.width == 0 || image.height == 0) return;

    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final imageFitted = applyBoxFit(fit, imageSize, size);
    final horizontalGap = (size.width - imageFitted.destination.width) / 2;
    final verticalGap = (size.height - imageFitted.destination.height) / 2;

    if (horizontalGap <= 0 && verticalGap <= 0) return;

    final stripX = math.min(4.0, imageSize.width);
    final stripY = math.min(4.0, imageSize.height);
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = .low;

    if (horizontalGap > 0 && verticalGap <= 0) {
      // Pillarbox: stretch left and right strips to meet seamlessly behind the artwork.
      final halfW = size.width / 2;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, stripX, imageSize.height),
        Rect.fromLTWH(0, 0, halfW + 1, size.height),
        paint,
      );
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(imageSize.width - stripX, 0, stripX, imageSize.height),
        Rect.fromLTWH(halfW - 1, 0, halfW + 1, size.height),
        paint,
      );
      return;
    }

    if (verticalGap > 0 && horizontalGap <= 0) {
      // Letterbox: stretch top and bottom strips to meet seamlessly behind the artwork.
      final halfH = size.height / 2;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, imageSize.width, stripY),
        Rect.fromLTWH(0, 0, size.width, halfH + 1),
        paint,
      );
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, imageSize.height - stripY, imageSize.width, stripY),
        Rect.fromLTWH(0, halfH - 1, size.width, halfH + 1),
        paint,
      );
      return;
    }

    // Both axes have gaps (e.g. BoxFit.none / BoxFit.scaleDown): 9-slice perimeter fill so
    // side, top/bottom, and corner regions all match their adjacent artwork edges cleanly.
    final dstRect = Alignment.center.inscribe(imageFitted.destination, Offset.zero & size);
    final rightEdgeW = size.width - dstRect.right;
    final bottomEdgeH = size.height - dstRect.bottom;

    // 4 corners
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, stripX, stripY),
      Rect.fromLTWH(0, 0, dstRect.left + 1, dstRect.top + 1),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(imageSize.width - stripX, 0, stripX, stripY),
      Rect.fromLTWH(dstRect.right - 1, 0, rightEdgeW + 1, dstRect.top + 1),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, imageSize.height - stripY, stripX, stripY),
      Rect.fromLTWH(0, dstRect.bottom - 1, dstRect.left + 1, bottomEdgeH + 1),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(imageSize.width - stripX, imageSize.height - stripY, stripX, stripY),
      Rect.fromLTWH(dstRect.right - 1, dstRect.bottom - 1, rightEdgeW + 1, bottomEdgeH + 1),
      paint,
    );

    // 4 edges + center fill
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, imageSize.width, stripY),
      Rect.fromLTWH(dstRect.left, 0, dstRect.width, dstRect.top + 1),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, imageSize.height - stripY, imageSize.width, stripY),
      Rect.fromLTWH(dstRect.left, dstRect.bottom - 1, dstRect.width, bottomEdgeH + 1),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, stripX, imageSize.height),
      Rect.fromLTWH(0, dstRect.top, dstRect.left + 1, dstRect.height),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(imageSize.width - stripX, 0, stripX, imageSize.height),
      Rect.fromLTWH(dstRect.right - 1, dstRect.top, rightEdgeW + 1, dstRect.height),
      paint,
    );
    canvas.drawImageRect(image, Offset.zero & imageSize, dstRect, paint);
  }

  @override
  bool shouldRepaint(_ImageAmbientPainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.fit != fit;
  }
}
