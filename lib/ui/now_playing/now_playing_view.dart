import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/now_playing/now_playing_layout.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_widgets.dart';

/// Full-window Now Playing screen driven by [LayoutConfig.nowPlayingLayout].
///
/// Uses [LayoutTreeView.hiddenWidgetTypes] to collapse the lyrics pane at runtime when
/// [NowPlayingConfig.showLyrics] is `false` without mutating the saved layout tree.
class const NowPlayingView({super.key, final String returnLocation = Routes.libraryView})
    extends ConsumerWidget {
  static const Set<String> _hiddenLyricsSet = {'lyrics'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appConfig = ref.watch(appConfigProvider);
    final showLyrics = ref.watch(appConfig.nowPlaying.showLyrics.provider);
    final layoutConfig = ref.watch(layoutConfigProvider);
    final layoutRoot = ref.watch(layoutConfig.nowPlayingLayout.provider);

    void closeView() {
      GoRouter.maybeOf(context)?.go(returnLocation);
    }

    final widgetBuilder = NowPlayingWidgetBuilder(onClose: closeView);

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): closeView},
      child: Focus(
        autofocus: true,
        // Absorb hits on empty transparent areas so clicks do not fall through to ModalRoute's
        // non-dismissible ModalBarrier (which calls SystemSound.play(SystemSoundType.alert)).
        child: Listener(
          behavior: HitTestBehavior.opaque,
          child: LayoutTreeView(
            root: layoutRoot,
            widgetBuilder: widgetBuilder.build,
            dragFeedbackBuilder: (_, _) => const SizedBox.shrink(),
            hiddenWidgetTypes: showLyrics ? const {} : _hiddenLyricsSet,
          ),
        ),
      ),
    );
  }
}

// ====== Widget Builder ===========================================================================

/// Builds layout-managed Now Playing widgets while reusing shared wired playback controls.
///
/// Set [previewOnly] to `true` inside the Layout Editor canvas so controls cannot alter live
/// playback or close the view.
class const NowPlayingWidgetBuilder({final bool previewOnly = false, final VoidCallback? onClose}) {
  Widget build(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) {
    final widgetType = NowPlayingWidgetType.tryFromName(item.type);
    if (widgetType == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textAlign = switch (ctx.group.crossAlignment) {
      LayoutCrossAlign.center => TextAlign.center,
      LayoutCrossAlign.end => TextAlign.right,
      _ => TextAlign.left,
    };

    switch (widgetType) {
      case NowPlayingWidgetType.albumArt:
        final art = WiredAlbumArt(
          previewOnly: previewOnly,
          cornerRadius: 8.0,
          decodeMaxExtent: null,
          showShadow: true,
          minSize: 48.0,
          maxSize: null,
          verticalInset: 0.0,
        );
        final hasBoundedMain = ctx.isHorizontalGroup ? ctx.hasBoundedWidth : ctx.hasBoundedHeight;
        return hasBoundedMain ? Flexible(child: art) : art;
      case NowPlayingWidgetType.trackTitle:
        return _wrapFlexibleHorizontal(
          WiredTrackTitle(
            previewOnly: previewOnly,
            idleTitle: 'Nothing Playing',
            textAlign: textAlign,
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.2),
          ),
          ctx,
        );
      case NowPlayingWidgetType.trackArtist:
        return _wrapFlexibleHorizontal(
          WiredTrackArtist(
            previewOnly: previewOnly,
            textAlign: textAlign,
            style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          ctx,
        );
      case NowPlayingWidgetType.trackAlbum:
        return _wrapFlexibleHorizontal(
          WiredTrackAlbum(
            previewOnly: previewOnly,
            textAlign: textAlign,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
            ),
          ),
          ctx,
        );
      case NowPlayingWidgetType.favorite:
        return WiredFavoriteButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.shuffle:
        return WiredShuffleButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.previous:
        return WiredPreviousButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.playPause:
        return WiredPlayPauseButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.next:
        return WiredNextButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.repeat:
        return WiredRepeatButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.progressBar:
        final bar = WiredProgressBar(previewOnly: previewOnly);
        if (ctx.isHorizontalGroup) {
          if (item.size != null) return bar;
          return ctx.hasBoundedWidth ? Expanded(child: bar) : SizedBox(width: 240.0, child: bar);
        }
        return SizedBox(width: ctx.hasBoundedWidth ? double.infinity : 240.0, child: bar);
      case NowPlayingWidgetType.volumeSlider:
        if (ctx.isHorizontalGroup && item.size != null) {
          return WiredVolumeSlider(previewOnly: previewOnly, expandTrack: true);
        }
        final slider = WiredVolumeSlider(previewOnly: previewOnly);
        final constrained = ctx.hasBoundedWidth
            ? ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160.0), child: slider)
            : SizedBox(width: 160.0, child: slider);
        return _wrapFlexibleHorizontal(constrained, ctx);
      case NowPlayingWidgetType.hoverVolume:
        return WiredHoverVolumeButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.lyricsToggle:
        return _NowPlayingLyricsToggleButton(previewOnly: previewOnly);
      case NowPlayingWidgetType.lyrics:
        const panel = _LyricsPlaceholderPane();
        if (ctx.isHorizontalGroup) {
          return ctx.hasBoundedWidth
              ? const Expanded(child: panel)
              : const SizedBox(width: 320.0, child: panel);
        }
        return ctx.hasBoundedHeight
            ? const Expanded(child: panel)
            : const SizedBox(height: 240.0, child: panel);
      case NowPlayingWidgetType.closeNowPlaying:
        return NowPlayingToggleButton(isExpanded: true, onPressed: previewOnly ? () {} : onClose);
    }
  }

  Widget _wrapFlexibleHorizontal(Widget child, LayoutWidgetRenderContext ctx) {
    return ctx.isHorizontalGroup && ctx.hasBoundedWidth ? Flexible(child: child) : child;
  }
}

// ====== Widgets ==================================================================================

class const _NowPlayingLyricsToggleButton({final bool previewOnly = false}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showLyricsEntry = ref.watch(appConfigProvider).nowPlaying.showLyrics;
    final showLyrics = ref.watch(showLyricsEntry.provider);
    final colorScheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: previewOnly ? () {} : () => showLyricsEntry.value = !showLyricsEntry.value,
      icon: Icon(
        LucideIcons.micVocal,
        color: showLyrics ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      iconSize: 17,
      tooltip: showLyrics ? 'Hide Lyrics' : 'Show Lyrics',
      visualDensity: .compact,
    );
  }
}

class const _LyricsPlaceholderPane() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AdaptiveSurface(
      elevation: .low,
      cornerRadius: 12,
      child: Center(
        child: Text(
          'Lyrics',
          style: theme.textTheme.titleMedium?.copyWith(
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
