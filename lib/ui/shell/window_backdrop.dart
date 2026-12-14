import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/window/native_window.dart';

/// Root window backdrop that coordinates native platform translucency (Mica/Acrylic),
/// blurred album art with edge-matched ambient fill, and the theme tint overlay behind [child].
class const WindowBackdrop({super.key, required final Widget child})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<WindowBackdrop> createState() => _WindowBackdropState();
}

class _WindowBackdropState extends ConsumerState<WindowBackdrop>
    with SingleTickerProviderStateMixin {
  static const Duration _albumArtTransitionDuration = Duration(milliseconds: 500);

  ImageInfo? _albumArtInfo;
  ImageInfo? _outgoingAlbumArtInfo;
  bool _isCrossfadingArt = false;
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;

  late final AnimationController _artFadeController;
  late final CurvedAnimation _artFadeOpacity;

  @override
  void initState() {
    super.initState();
    _artFadeController = AnimationController(
      vsync: this,
      duration: _albumArtTransitionDuration,
      value: 1.0,
    )..addStatusListener(_handleArtFadeStatus);
    _artFadeOpacity = CurvedAnimation(parent: _artFadeController, curve: Curves.easeInOutCubic);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applyPlatformStyle();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backdropType = ref.read(ref.read(appConfigProvider).windowBackdrop.type.provider);
    final albumArt = ref.read(currentAlbumArtProvider);
    _syncAlbumArtStream(
      needsAlbumArt: backdropType == .albumArt,
      artwork: albumArt,
      inBuildPhase: true,
    );
  }

  @override
  void dispose() {
    _artFadeOpacity.dispose();
    _artFadeController
      ..removeStatusListener(_handleArtFadeStatus)
      ..dispose();
    _clearAlbumArtStream(disposeCurrent: true);
    super.dispose();
  }

  void _handleArtFadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_isCrossfadingArt) return;
    _outgoingAlbumArtInfo?.dispose();
    _outgoingAlbumArtInfo = null;
    _isCrossfadingArt = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.watch(appConfigProvider);
    final backdropType = ref.watch(appConfig.windowBackdrop.type.provider);
    final colorScheme = Theme.of(context).colorScheme;

    // Reactively update native window backdrop & image stream when config or track artwork changes.
    ref.listen(appConfig.windowBackdrop.type.provider, (_, nextType) {
      _applyPlatformStyle();
      _syncAlbumArtStream(
        needsAlbumArt: nextType == .albumArt,
        artwork: ref.read(currentAlbumArtProvider),
      );
    });
    ref.listen<ImageProvider?>(currentAlbumArtProvider, (_, nextArt) {
      if (ref.read(appConfig.windowBackdrop.type.provider) == .albumArt) {
        _syncAlbumArtStream(needsAlbumArt: true, artwork: nextArt);
      }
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

    final currentLayer = RepaintBoundary(
      key: ValueKey<Object?>(_albumArtInfo?.image),
      child: _buildAlbumArtLayer(_albumArtInfo, blurRadius, fit, colorScheme),
    );

    if (!_isCrossfadingArt) {
      return currentLayer;
    }

    return Stack(
      fit: .expand,
      children: [
        RepaintBoundary(
          key: ValueKey<Object?>(_outgoingAlbumArtInfo?.image),
          child: _buildAlbumArtLayer(_outgoingAlbumArtInfo, blurRadius, fit, colorScheme),
        ),
        FadeTransition(opacity: _artFadeOpacity, child: currentLayer),
      ],
    );
  }

  Widget _buildAlbumArtLayer(
    ImageInfo? info,
    double blurRadius,
    BoxFit fit,
    ColorScheme colorScheme,
  ) {
    final image = info?.image;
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
          child: RawImage(image: image, scale: info!.scale, fit: fit),
        ),
      ],
    );
  }

  void _syncAlbumArtStream({
    required bool needsAlbumArt,
    required ImageProvider? artwork,
    bool inBuildPhase = false,
  }) {
    if (!needsAlbumArt) {
      final hadImage =
          _albumArtInfo != null || _outgoingAlbumArtInfo != null || _imageStream != null;
      _clearAlbumArtStream(disposeCurrent: true);
      if (hadImage && !inBuildPhase && mounted) {
        setState(() {});
      }
      return;
    }

    if (artwork == null) {
      _detachImageStream();
      if (_albumArtInfo != null) {
        _transitionAlbumArt(null, animate: !inBuildPhase, updateState: !inBuildPhase);
      }
      return;
    }

    _resolveAlbumArt(artwork, inBuildPhase: inBuildPhase);
  }

  void _resolveAlbumArt(ImageProvider artwork, {bool inBuildPhase = false}) {
    final imageConfig = createLocalImageConfiguration(context);
    final newStream = artwork.resolve(imageConfig);

    if (newStream.key == _imageStream?.key) return;

    _detachImageStream();

    var isResolvingSync = true;
    _imageStream = newStream;
    _streamListener = ImageStreamListener(
      (info, synchronousCall) {
        if (!mounted) {
          info.dispose();
          return;
        }
        final canUpdateState = !inBuildPhase || !synchronousCall;
        _transitionAlbumArt(info, animate: canUpdateState, updateState: canUpdateState);
      },
      onError: (_, _) {
        if (!mounted) return;
        if (_albumArtInfo != null) {
          final canUpdateState = !(inBuildPhase && isResolvingSync);
          _transitionAlbumArt(null, animate: canUpdateState, updateState: canUpdateState);
        }
      },
    );

    _imageStream!.addListener(_streamListener!);
    isResolvingSync = false;
  }

  void _transitionAlbumArt(
    ImageInfo? nextInfo, {
    required bool animate,
    required bool updateState,
  }) {
    if (!animate) {
      _artFadeController.value = 1.0;
      _isCrossfadingArt = false;
      _outgoingAlbumArtInfo?.dispose();
      _outgoingAlbumArtInfo = null;
      final previous = _albumArtInfo;
      _albumArtInfo = nextInfo;
      previous?.dispose();
      if (updateState && mounted) setState(() {});
      return;
    }

    if (_albumArtInfo == null && nextInfo == null) return;

    _outgoingAlbumArtInfo?.dispose();
    _outgoingAlbumArtInfo = _albumArtInfo;
    _albumArtInfo = nextInfo;
    _isCrossfadingArt = true;
    _artFadeController.forward(from: 0.0);
    if (updateState && mounted) setState(() {});
  }

  void _detachImageStream() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
  }

  void _clearAlbumArtStream({required bool disposeCurrent}) {
    _detachImageStream();
    _artFadeController.value = 1.0;
    _isCrossfadingArt = false;
    _outgoingAlbumArtInfo?.dispose();
    _outgoingAlbumArtInfo = null;
    if (disposeCurrent) {
      _albumArtInfo?.dispose();
      _albumArtInfo = null;
    }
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
