import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/native_window/native_window.dart';

/// Renders the root window backdrop behind [child].
///
/// Coordinates native platform translucency (Mica/Acrylic), album art backdrop, and the theme tint overlay.
class const WindowBackdrop({super.key, required final Widget child})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<WindowBackdrop> createState() => _WindowBackdropState();
}

class _WindowBackdropState extends ConsumerState<WindowBackdrop>
    with SingleTickerProviderStateMixin {
  static const Duration _artworkFadeDuration = Duration(milliseconds: 500);
  static const Duration _artworkSwitchDebounce = Duration(milliseconds: 120);
  static const double _highBlurThreshold = 8.0;
  static const int _highBlurMaxExtent = 256;
  static const int _lowBlurMaxExtent = 512;
  static const int _sharpMaxExtent = 1024;

  static int _decodeExtentForBlur(double blurRadius) {
    if (blurRadius <= 0.0) return _sharpMaxExtent;
    if (blurRadius < _highBlurThreshold) return _lowBlurMaxExtent;
    return _highBlurMaxExtent;
  }

  static bool _needsAmbientFill(BoxFit fit) => fit != .cover && fit != .fill;

  _BackdropArtwork? _currentArtwork;
  _BackdropArtwork? _previousArtwork;
  bool _isCrossfadingArtwork = false;
  int _artworkGeneration = 0;
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;
  Timer? _artworkDebounceTimer;

  late final AnimationController _artworkFadeController;
  late final CurvedAnimation _artworkFadeOpacity;

  // ====== Lifecycle ==============================================================================

  @override
  void initState() {
    super.initState();
    _artworkFadeController = AnimationController(
      vsync: this,
      duration: _artworkFadeDuration,
      value: 1.0,
    )..addStatusListener(_handleArtworkFadeStatus);
    _artworkFadeOpacity = CurvedAnimation(
      parent: _artworkFadeController,
      curve: Curves.easeInOutCubic,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applyPlatformStyle();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backdropType = ref.read(ref.read(appConfigProvider).windowBackdrop.type.provider);
    final artwork = ref.read(currentAlbumArtProvider);
    _syncArtworkStream(
      needsArtwork: backdropType == .albumArt,
      artwork: artwork,
      inBuildPhase: true,
    );
  }

  @override
  void dispose() {
    _artworkFadeOpacity.dispose();
    _artworkFadeController
      ..removeStatusListener(_handleArtworkFadeStatus)
      ..dispose();
    _clearArtworkStream();
    super.dispose();
  }

  void _handleArtworkFadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_isCrossfadingArtwork) return;
    _previousArtwork?.dispose();
    _previousArtwork = null;
    _isCrossfadingArtwork = false;
    if (mounted) setState(() {});
  }

  // ====== Build & Config Listeners ===============================================================

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.watch(appConfigProvider);
    final backdropType = ref.watch(appConfig.windowBackdrop.type.provider);
    final colorScheme = Theme.of(context).colorScheme;

    _registerConfigListeners(appConfig);

    final themeOverlayOpacity = backdropType == .solid
        ? 0.0
        : ref.watch(appConfig.windowBackdrop.themeOverlayOpacity.provider).clamp(0.0, 1.0);

    final Widget backdropLayer = switch (backdropType) {
      .solid => ColoredBox(color: colorScheme.surface),
      .platformStyle => const SizedBox.expand(),
      .albumArt => _buildArtworkBackdrop(appConfig, colorScheme),
      // TODO: render configured custom image once custom image selection is implemented.
      .customImage => ColoredBox(color: colorScheme.surface),
    };

    return Stack(
      fit: .expand,
      children: [
        // Isolate backdrop layers from foreground UI repaints in widget.child.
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

  void _registerConfigListeners(AppConfig appConfig) {
    final backdropConfig = appConfig.windowBackdrop;

    ref.listen(backdropConfig.type.provider, (_, nextType) {
      _applyPlatformStyle();
      _syncArtworkStream(
        needsArtwork: nextType == .albumArt,
        artwork: ref.read(currentAlbumArtProvider),
      );
    });

    ref.listen<ImageProvider?>(currentAlbumArtProvider, (_, nextArtwork) {
      if (ref.read(backdropConfig.type.provider) == .albumArt) {
        _scheduleArtworkSync(nextArtwork);
      }
    });

    ref.listen<double>(backdropConfig.albumArt.blurRadius.provider, (prev, next) {
      if (ref.read(backdropConfig.type.provider) != .albumArt) return;
      if (_decodeExtentForBlur(prev ?? next) != _decodeExtentForBlur(next)) {
        _syncArtworkStream(
          needsArtwork: true,
          artwork: ref.read(currentAlbumArtProvider),
          animate: false,
          reuseAmbientEdges: true,
        );
      } else {
        _refreshCurrentArtwork(
          blurRadius: next,
          fit: ref.read(backdropConfig.albumArt.fit.provider),
        );
      }
    });

    ref.listen<BoxFit>(backdropConfig.albumArt.fit.provider, (_, nextFit) {
      if (ref.read(backdropConfig.type.provider) != .albumArt) return;
      if (_needsAmbientFill(nextFit) && _currentArtwork?.ambientEdges == null) {
        _refreshCurrentArtwork(
          blurRadius: ref.read(backdropConfig.albumArt.blurRadius.provider),
          fit: nextFit,
        );
      }
    });

    ref.listen(backdropConfig.platformStyle.windows.provider, (_, _) {
      if (Platform.isWindows && ref.read(backdropConfig.type.provider) == .platformStyle) {
        _applyPlatformStyle();
      }
    });
  }

  // ====== Artwork Rendering ======================================================================

  Widget _buildArtworkBackdrop(AppConfig appConfig, ColorScheme colorScheme) {
    final fit = ref.watch(appConfig.windowBackdrop.albumArt.fit.provider);

    if (!_isCrossfadingArtwork) {
      return _buildArtworkLayer(_currentArtwork, fit, colorScheme);
    }

    return Stack(
      fit: .expand,
      children: [
        _buildArtworkLayer(_previousArtwork, fit, colorScheme),
        // Pass opacity directly into RawImage and _AmbientFillPainter instead of wrapping in
        // FadeTransition so crossfades never allocate full-window OpacityLayer saveLayers.
        _buildArtworkLayer(_currentArtwork, fit, colorScheme, opacity: _artworkFadeOpacity),
      ],
    );
  }

  Widget _buildArtworkLayer(
    _BackdropArtwork? artwork,
    BoxFit fit,
    ColorScheme colorScheme, {
    Animation<double>? opacity,
  }) {
    if (artwork == null) {
      if (opacity == null) return ColoredBox(color: colorScheme.surface);
      return AnimatedBuilder(
        animation: opacity,
        builder: (_, _) => ColoredBox(color: colorScheme.surface.withValues(alpha: opacity.value)),
      );
    }

    final image = artwork.displayImage;
    final rawImage = RawImage(
      image: image,
      scale: artwork.scale,
      fit: fit,
      filterQuality: FilterQuality.medium,
      opacity: opacity,
    );

    final ambientEdges = artwork.ambientEdges;
    if (!_needsAmbientFill(fit) || ambientEdges == null) return rawImage;

    final contentSize = Size(image.width / artwork.scale, image.height / artwork.scale);
    return Stack(
      fit: .expand,
      children: [
        CustomPaint(
          painter: _AmbientFillPainter(
            ambientEdges: ambientEdges,
            contentSize: contentSize,
            fit: fit,
            opacity: opacity,
          ),
          size: Size.infinite,
        ),
        rawImage,
      ],
    );
  }

  // ====== Artwork Stream & Offscreen Blur ========================================================

  void _refreshCurrentArtwork({required double blurRadius, required BoxFit fit}) {
    final current = _currentArtwork;
    if (current == null) return;
    // Reuse the existing ambient edges across blur-radius changes so the ambient fill stays
    // identical and is not re-rendered when dragging the blur slider.
    final reusedAmbientEdges = _needsAmbientFill(fit) ? current.ambientEdges?.clone() : null;
    unawaited(
      _prepareArtwork(
        current.sourceInfo.clone(),
        blurRadius: blurRadius,
        fit: fit,
        animate: false,
        updateState: true,
        existingAmbientEdges: reusedAmbientEdges,
      ),
    );
  }

  void _scheduleArtworkSync(ImageProvider? nextArtwork) {
    _artworkDebounceTimer?.cancel();
    // Apply immediately on initial empty -> artwork transition; debounce rapid track skips so
    // intermediate covers are never decoded or uploaded to the GPU.
    if (_currentArtwork == null && !_isCrossfadingArtwork && nextArtwork != null) {
      _syncArtworkStream(needsArtwork: true, artwork: nextArtwork);
      return;
    }
    _artworkDebounceTimer = Timer(_artworkSwitchDebounce, () {
      _artworkDebounceTimer = null;
      if (!mounted) return;
      if (ref.read(ref.read(appConfigProvider).windowBackdrop.type.provider) != .albumArt) return;
      _syncArtworkStream(needsArtwork: true, artwork: nextArtwork);
    });
  }

  void _syncArtworkStream({
    required bool needsArtwork,
    required ImageProvider? artwork,
    bool inBuildPhase = false,
    bool animate = true,
    bool reuseAmbientEdges = false,
  }) {
    _artworkDebounceTimer?.cancel();
    _artworkDebounceTimer = null;

    if (!needsArtwork) {
      final hadArtwork =
          _currentArtwork != null || _previousArtwork != null || _imageStream != null;
      _clearArtworkStream();
      if (hadArtwork && !inBuildPhase && mounted) {
        setState(() {});
      }
      return;
    }

    if (artwork == null) {
      ++_artworkGeneration;
      _detachImageStream();
      if (_currentArtwork != null) {
        _transitionArtwork(null, animate: animate && !inBuildPhase, updateState: !inBuildPhase);
      }
      return;
    }

    _resolveArtwork(
      artwork,
      inBuildPhase: inBuildPhase,
      animate: animate,
      reuseAmbientEdges: reuseAmbientEdges,
    );
  }

  void _resolveArtwork(
    ImageProvider artwork, {
    bool inBuildPhase = false,
    bool animate = true,
    bool reuseAmbientEdges = false,
  }) {
    final albumArtConfig = ref.read(appConfigProvider).windowBackdrop.albumArt;
    final maxExtent = _decodeExtentForBlur(ref.read(albumArtConfig.blurRadius.provider));
    final resized = ResizeImage(
      artwork,
      width: maxExtent,
      height: maxExtent,
      policy: ResizeImagePolicy.fit,
    );
    final newStream = resized.resolve(createLocalImageConfiguration(context));

    if (newStream.key == _imageStream?.key) return;

    _detachImageStream();

    // Tracks synchronous cache hits during addListener so didChangeDependencies never calls
    // setState() inside the build/dependency phase.
    var isResolvingSync = true;
    _imageStream = newStream;
    _streamListener = ImageStreamListener(
      (info, synchronousCall) {
        if (!mounted) {
          info.dispose();
          return;
        }
        final currentConfig = ref.read(appConfigProvider).windowBackdrop.albumArt;
        final fit = ref.read(currentConfig.fit.provider);
        final canUpdateState = !inBuildPhase || !synchronousCall;
        final reusedAmbientEdges = reuseAmbientEdges && _needsAmbientFill(fit)
            ? _currentArtwork?.ambientEdges?.clone()
            : null;
        unawaited(
          _prepareArtwork(
            info,
            blurRadius: ref.read(currentConfig.blurRadius.provider),
            fit: fit,
            animate: animate && canUpdateState,
            updateState: canUpdateState,
            existingAmbientEdges: reusedAmbientEdges,
          ),
        );
      },
      onError: (_, _) {
        if (!mounted) return;
        if (_currentArtwork != null) {
          ++_artworkGeneration;
          final canUpdateState = !(inBuildPhase && isResolvingSync);
          _transitionArtwork(null, animate: canUpdateState, updateState: canUpdateState);
        }
      },
    );

    _imageStream!.addListener(_streamListener!);
    isResolvingSync = false;
  }

  // Pre-renders the offscreen blurred backdrop (when blurRadius > 0) and/or fixed-blur ambient
  // edge strips (when fit does not fill the window) so the widget tree never runs live blur.
  Future<void> _prepareArtwork(
    ImageInfo info, {
    required double blurRadius,
    required BoxFit fit,
    required bool animate,
    required bool updateState,
    ui.Image? existingAmbientEdges,
  }) async {
    final generation = ++_artworkGeneration;
    final needsBlur = blurRadius > 0.0;
    final needsAmbient = _needsAmbientFill(fit) && existingAmbientEdges == null;

    if (!needsBlur && !needsAmbient) {
      _transitionArtwork(
        _BackdropArtwork(sourceInfo: info, ambientEdges: existingAmbientEdges),
        animate: animate,
        updateState: updateState,
      );
      return;
    }

    ui.Image? blurred;
    ui.Image? ambient = existingAmbientEdges;
    void disposeAll() {
      blurred?.dispose();
      ambient?.dispose();
      info.dispose();
    }

    try {
      if (needsBlur) {
        blurred = await _renderBlurredImage(
          info.image,
          blurRadius,
          maxExtent: _decodeExtentForBlur(blurRadius),
        );
        if (!mounted || generation != _artworkGeneration) {
          disposeAll();
          return;
        }
      }

      if (needsAmbient) {
        ambient = await _AmbientEdgeStrips.render(info.image);
        if (!mounted || generation != _artworkGeneration) {
          disposeAll();
          return;
        }
      }
    } catch (_) {
      disposeAll();
      rethrow;
    }

    _transitionArtwork(
      _BackdropArtwork(sourceInfo: info, blurredImage: blurred, ambientEdges: ambient),
      animate: animate,
      updateState: true,
    );
  }

  static Future<ui.Image?> _renderBlurredImage(
    ui.Image source,
    double blurRadius, {
    required int maxExtent,
  }) async {
    final srcW = source.width;
    final srcH = source.height;
    if (blurRadius <= 0.0 || srcW <= 0 || srcH <= 0) return null;

    final srcMax = math.max(srcW, srcH);
    final downscale = srcMax > maxExtent ? maxExtent / srcMax : 1.0;
    final w = math.max(1, (srcW * downscale).round());
    final h = math.max(1, (srcH * downscale).round());

    // Scale sigma proportionally to the offscreen image size so visual blur strength stays
    // consistent across the 256px and 512px decode tiers.
    final maxSide = math.max(w, h);
    final scaledSigma = (blurRadius * (maxSide / 1000.0)).clamp(0.5, 40.0);

    final recorder = ui.PictureRecorder();
    final dstRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final canvas = ui.Canvas(recorder, dstRect);
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: scaledSigma,
        sigmaY: scaledSigma,
        tileMode: ui.TileMode.clamp,
      );
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
      dstRect,
      paint,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(w, h);
    } finally {
      picture.dispose();
    }
  }

  void _transitionArtwork(
    _BackdropArtwork? nextArtwork, {
    required bool animate,
    required bool updateState,
  }) {
    if (!animate) {
      _artworkFadeController.value = 1.0;
      _isCrossfadingArtwork = false;
      _previousArtwork?.dispose();
      _previousArtwork = null;
      final previous = _currentArtwork;
      _currentArtwork = nextArtwork;
      previous?.dispose();
      if (updateState && mounted) setState(() {});
      return;
    }

    if (_currentArtwork == null && nextArtwork == null) return;

    _previousArtwork?.dispose();
    _previousArtwork = _currentArtwork;
    _currentArtwork = nextArtwork;
    _isCrossfadingArtwork = true;
    _artworkFadeController.forward(from: 0.0);
    if (updateState && mounted) setState(() {});
  }

  void _detachImageStream() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
  }

  void _clearArtworkStream() {
    ++_artworkGeneration;
    _artworkDebounceTimer?.cancel();
    _artworkDebounceTimer = null;
    _detachImageStream();
    _artworkFadeController.value = 1.0;
    _isCrossfadingArtwork = false;
    _previousArtwork?.dispose();
    _previousArtwork = null;
    _currentArtwork?.dispose();
    _currentArtwork = null;
  }

  // ====== Platform Style =========================================================================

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

// ====== Private Helpers ==========================================================================

/// Owns a decoded backdrop image and its derived GPU textures.
///
/// Grouping [sourceInfo], [blurredImage], and [ambientEdges] guarantees all image handles are
/// disposed together when the backdrop is replaced or unmounted.
final class _BackdropArtwork({
  required final ImageInfo sourceInfo,
  final ui.Image? blurredImage,
  final ui.Image? ambientEdges,
}) {
  ui.Image get displayImage => blurredImage ?? sourceInfo.image;
  double get scale => blurredImage != null ? 1.0 : sourceInfo.scale;

  void dispose() {
    blurredImage?.dispose();
    ambientEdges?.dispose();
    sourceInfo.dispose();
  }
}

/// Renders 1D-blurred perimeter edge strips of an artwork into a single 144×144 texture (~81 KB).
///
/// Each edge samples 0.5% of the cover perimeter (clamped to 1–4px) and blurs along its length
/// with a fixed sigma so the ambient fill looks identical regardless of the backdrop blur radius.
abstract final class _AmbientEdgeStrips {
  static const int _textureSize = 144;
  static const double _blurSigma = 4.5;
  static const double _edgeSampleFraction = 0.005;

  // Disjoint 8px-thick strips packed inside the 144×144 texture.
  static const Rect _leftStrip = Rect.fromLTWH(0, 16, 8, 128);
  static const Rect _rightStrip = Rect.fromLTWH(8, 16, 8, 128);
  static const Rect _topStrip = Rect.fromLTWH(16, 0, 128, 8);
  static const Rect _bottomStrip = Rect.fromLTWH(16, 8, 128, 8);

  // Sample rects inset from strip borders so bilinear filtering never bleeds outside a strip.
  static const Rect left = Rect.fromLTWH(2, 16.5, 4, 127);
  static const Rect right = Rect.fromLTWH(10, 16.5, 4, 127);
  static const Rect top = Rect.fromLTWH(16.5, 2, 127, 4);
  static const Rect bottom = Rect.fromLTWH(16.5, 10, 127, 4);

  static const Rect topLeft = Rect.fromLTWH(2, 16.5, 4, 1);
  static const Rect topRight = Rect.fromLTWH(10, 16.5, 4, 1);
  static const Rect bottomLeft = Rect.fromLTWH(2, 142.5, 4, 1);
  static const Rect bottomRight = Rect.fromLTWH(10, 142.5, 4, 1);

  static Future<ui.Image?> render(ui.Image source) async {
    final srcW = source.width.toDouble();
    final srcH = source.height.toDouble();
    if (srcW <= 0 || srcH <= 0) return null;

    final stripX = (srcW * _edgeSampleFraction).clamp(1.0, math.min(4.0, srcW)).toDouble();
    final stripY = (srcH * _edgeSampleFraction).clamp(1.0, math.min(4.0, srcH)).toDouble();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      Rect.fromLTWH(0, 0, _textureSize.toDouble(), _textureSize.toDouble()),
    );
    final samplePaint = Paint()..filterQuality = FilterQuality.medium;
    final verticalBlurPaint = Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 0,
        sigmaY: _blurSigma,
        tileMode: ui.TileMode.clamp,
      );
    final horizontalBlurPaint = Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: _blurSigma,
        sigmaY: 0,
        tileMode: ui.TileMode.clamp,
      );

    void drawBlurredStrip(Rect srcRect, Rect dstStrip, Paint blurPaint) {
      canvas.save();
      canvas.clipRect(dstStrip);
      canvas.saveLayer(dstStrip, blurPaint);
      canvas.drawImageRect(source, srcRect, dstStrip, samplePaint);
      canvas.restore();
      canvas.restore();
    }

    drawBlurredStrip(Rect.fromLTWH(0, 0, stripX, srcH), _leftStrip, verticalBlurPaint);
    drawBlurredStrip(Rect.fromLTWH(srcW - stripX, 0, stripX, srcH), _rightStrip, verticalBlurPaint);
    drawBlurredStrip(Rect.fromLTWH(0, 0, srcW, stripY), _topStrip, horizontalBlurPaint);
    drawBlurredStrip(
      Rect.fromLTWH(0, srcH - stripY, srcW, stripY),
      _bottomStrip,
      horizontalBlurPaint,
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(_textureSize, _textureSize);
    } finally {
      picture.dispose();
    }
  }
}

/// Paints an edge-matched ambient fill around non-fill artwork from pre-blurred
/// [_AmbientEdgeStrips].
class _AmbientFillPainter({
  required final ui.Image ambientEdges,
  required final Size contentSize,
  required final BoxFit fit,
  final Animation<double>? opacity,
}) extends CustomPainter {
  this : super(repaint: opacity);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || contentSize.isEmpty) return;

    final alpha = opacity?.value ?? 1.0;
    if (alpha <= 0.0) return;

    final imageFitted = applyBoxFit(fit, contentSize, size);
    final hasHorizontal = size.width > imageFitted.destination.width;
    final hasVertical = size.height > imageFitted.destination.height;
    if (!hasHorizontal && !hasVertical) return;

    final dstRect = Alignment.center.inscribe(imageFitted.destination, Offset.zero & size);
    final left = math.max(0.0, dstRect.left);
    final top = math.max(0.0, dstRect.top);
    final right = math.min(size.width, dstRect.right);
    final bottom = math.min(size.height, dstRect.bottom);
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(255, 255, 255, alpha);

    void drawStrip(Rect src, Rect dst) => canvas.drawImageRect(ambientEdges, src, dst, paint);

    // Fill only the area outside RawImage (with a 1px bleed to avoid hairline seams) so alpha
    // crossfades do not double-blend behind the artwork.
    if (hasHorizontal) {
      drawStrip(_AmbientEdgeStrips.left, Rect.fromLTRB(0, top, left + 1, bottom));
      drawStrip(_AmbientEdgeStrips.right, Rect.fromLTRB(right - 1, top, size.width, bottom));
    }
    if (hasVertical) {
      drawStrip(_AmbientEdgeStrips.top, Rect.fromLTRB(left, 0, right, top + 1));
      drawStrip(_AmbientEdgeStrips.bottom, Rect.fromLTRB(left, bottom - 1, right, size.height));
    }
    if (hasHorizontal && hasVertical) {
      drawStrip(_AmbientEdgeStrips.topLeft, Rect.fromLTRB(0, 0, left + 1, top + 1));
      drawStrip(_AmbientEdgeStrips.topRight, Rect.fromLTRB(right - 1, 0, size.width, top + 1));
      drawStrip(_AmbientEdgeStrips.bottomLeft, Rect.fromLTRB(0, bottom - 1, left + 1, size.height));
      drawStrip(
        _AmbientEdgeStrips.bottomRight,
        Rect.fromLTRB(right - 1, bottom - 1, size.width, size.height),
      );
    }
  }

  @override
  bool shouldRepaint(_AmbientFillPainter oldDelegate) {
    return oldDelegate.ambientEdges != ambientEdges ||
        oldDelegate.contentSize != contentSize ||
        oldDelegate.fit != fit ||
        oldDelegate.opacity != opacity;
  }
}
