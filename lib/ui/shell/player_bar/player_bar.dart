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
      child: LayoutTreeView(root: layoutRoot, widgetBuilder: _widgetBuilder.build),
    );
  }
}

// ====== Widget Builder ===========================================================================

/// Builds the playback control, progress bar, and volume slider widgets shared between
/// [PlayerBarWidgetBuilder] and Now Playing, or returns `null` for zone-specific widget types.
Widget? buildSharedPlaybackWidget(
  LayoutWidgetItem item,
  LayoutWidgetRenderContext ctx, {
  bool previewOnly = false,
}) {
  return switch (item.type) {
    'favorite' => WiredFavoriteButton(previewOnly: previewOnly),
    'shuffle' => WiredShuffleButton(previewOnly: previewOnly),
    'previous' => WiredPreviousButton(previewOnly: previewOnly),
    'playPause' => WiredPlayPauseButton(previewOnly: previewOnly),
    'next' => WiredNextButton(previewOnly: previewOnly),
    'repeat' => WiredRepeatButton(previewOnly: previewOnly),
    'progressBar' => () {
      final bar = WiredProgressBar(previewOnly: previewOnly);
      if (ctx.isHorizontalGroup) {
        if (item.size != null) return bar;
        return ctx.hasBoundedWidth ? Expanded(child: bar) : SizedBox(width: 240.0, child: bar);
      }
      return SizedBox(width: ctx.hasBoundedWidth ? double.infinity : 240.0, child: bar);
    }(),
    'volumeSlider' => () {
      final expandTrack = ctx.isHorizontalGroup
          ? item.size != null
          : ctx.group.crossAlignment == .stretch;
      final slider = WiredVolumeSlider(previewOnly: previewOnly, expandTrack: expandTrack);
      return expandTrack ? slider : ctx.wrapFlexibleHorizontal(slider);
    }(),
    _ => null,
  };
}

/// Builds layout-managed [PlayerBar] widgets.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so controls cannot alter live
/// playback and sample placeholder metadata is shown when no track is loaded.
class const PlayerBarWidgetBuilder({final bool previewOnly = false}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = PlayerBarWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    final shared = buildSharedPlaybackWidget(item, ctx, previewOnly: previewOnly);
    if (shared != null) return shared;

    return switch (widgetType) {
      .albumArt => () {
        final art = WiredAlbumArt(
          previewOnly: previewOnly,
          onTap: previewOnly ? null : () => _openNowPlaying(context),
        );
        return ctx.hasBoundedMain ? Flexible(child: art) : art;
      }(),
      .trackTitle => ctx.wrapFlexibleHorizontal(WiredTrackTitle(previewOnly: previewOnly)),
      .trackArtist => ctx.wrapFlexibleHorizontal(WiredTrackArtist(previewOnly: previewOnly)),
      .trackAlbum => ctx.wrapFlexibleHorizontal(WiredTrackAlbum(previewOnly: previewOnly)),
      .nowPlaying => NowPlayingToggleButton(
        isExpanded: false,
        onPressed: previewOnly ? () {} : () => _openNowPlaying(context),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

void _openNowPlaying(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  final currentPath = router.routerDelegate.currentConfiguration.uri.path;
  if (currentPath == Routes.nowPlayingView) return;
  router.go(Routes.nowPlayingView, extra: currentPath);
}
