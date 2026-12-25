import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_widgets.dart';

class const PlayerBar({super.key}) extends ConsumerWidget {
  static const PlayerBarWidgetBuilder _widgetBuilder = PlayerBarWidgetBuilder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.playerBarLayout.provider);

    return AdaptiveSurface(
      elevation: .mid,
      child: LayoutTreeView(
        root: layoutRoot,
        widgetBuilder: _widgetBuilder.build,
        dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
      ),
    );
  }
}

// ====== Widget Builder ===========================================================================

/// Builds layout-managed [PlayerBar] widgets.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so controls cannot alter live
/// playback and sample placeholder metadata is shown when no track is loaded.
class const PlayerBarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = PlayerBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    switch (widgetType) {
      case PlayerBarWidgetType.albumArt:
        final art = WiredAlbumArt(
          previewOnly: previewOnly,
          onTap: previewOnly ? null : () => _openNowPlaying(context),
        );
        final hasBoundedMain = ctx.isHorizontalGroup ? ctx.hasBoundedWidth : ctx.hasBoundedHeight;
        return hasBoundedMain ? Flexible(child: art) : art;
      case PlayerBarWidgetType.trackTitle:
        return _wrapFlexibleHorizontal(WiredTrackTitle(previewOnly: previewOnly), ctx);
      case PlayerBarWidgetType.trackArtist:
        return _wrapFlexibleHorizontal(WiredTrackArtist(previewOnly: previewOnly), ctx);
      case PlayerBarWidgetType.trackAlbum:
        return _wrapFlexibleHorizontal(WiredTrackAlbum(previewOnly: previewOnly), ctx);
      case PlayerBarWidgetType.favorite:
        return WiredFavoriteButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.shuffle:
        return WiredShuffleButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.previous:
        return WiredPreviousButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.playPause:
        return WiredPlayPauseButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.next:
        return WiredNextButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.repeat:
        return WiredRepeatButton(previewOnly: previewOnly);
      case PlayerBarWidgetType.progressBar:
        final bar = WiredProgressBar(previewOnly: previewOnly);
        if (ctx.isHorizontalGroup) {
          if (item.size != null) return bar;
          return ctx.hasBoundedWidth ? Expanded(child: bar) : SizedBox(width: 240.0, child: bar);
        }
        return SizedBox(width: ctx.hasBoundedWidth ? double.infinity : 240.0, child: bar);
      case PlayerBarWidgetType.volumeSlider:
        final expandTrack = ctx.isHorizontalGroup
            ? item.size != null
            : ctx.group.crossAlignment == LayoutCrossAlign.stretch;
        final slider = WiredVolumeSlider(previewOnly: previewOnly, expandTrack: expandTrack);
        return expandTrack ? slider : _wrapFlexibleHorizontal(slider, ctx);
      case PlayerBarWidgetType.nowPlaying:
        return NowPlayingToggleButton(
          isExpanded: false,
          onPressed: previewOnly ? () {} : () => _openNowPlaying(context),
        );
    }
  }

  Widget _wrapFlexibleHorizontal(Widget child, LayoutWidgetRenderContext ctx) {
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: child) : child;
  }
}

void _openNowPlaying(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  final currentPath = router.routerDelegate.currentConfiguration.uri.path;
  if (currentPath == Routes.nowPlayingView) return;
  router.go(Routes.nowPlayingView, extra: currentPath);
}
