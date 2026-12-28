import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/core/native_window/native_window.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyrics_pane.dart';
import 'package:nordplayer/ui/now_playing/now_playing_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_widgets.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_widgets.dart';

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
      bindings: {const SingleActivator(.escape): closeView},
      child: Focus(
        autofocus: true,
        // Absorb hits on empty transparent areas so clicks do not fall through to ModalRoute's
        // non-dismissible ModalBarrier (which calls SystemSound.play(SystemSoundType.alert)).
        child: Listener(
          behavior: .opaque,
          child: Stack(
            children: [
              const Positioned.fill(child: DragToMoveArea(child: SizedBox.expand())),
              Positioned.fill(
                child: LayoutTreeView(
                  root: layoutRoot,
                  widgetBuilder: widgetBuilder.build,
                  hiddenWidgetTypes: showLyrics ? const {} : _hiddenLyricsSet,
                ),
              ),
              const Positioned(top: 0, left: 0, right: 0, child: TopWindowResizeArea()),
            ],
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

    final shared = buildSharedPlaybackWidget(item, ctx, previewOnly: previewOnly);
    if (shared != null) return shared;

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final TextAlign textAlign = switch (ctx.group.crossAlignment) {
      .center => .center,
      .end => .right,
      _ => .left,
    };

    return switch (widgetType) {
      .albumArt => () {
        final art = WiredAlbumArt(previewOnly: previewOnly, cornerRadius: 8.0, showShadow: true);
        return ctx.hasBoundedMain ? Flexible(child: art) : art;
      }(),
      .trackTitle => ctx.wrapFlexibleHorizontal(
        WiredTrackTitle(
          previewOnly: previewOnly,
          idleTitle: 'Nothing Playing',
          textAlign: textAlign,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: .w700, height: 1.2),
        ),
      ),
      .trackArtist => ctx.wrapFlexibleHorizontal(
        WiredTrackArtist(
          previewOnly: previewOnly,
          textAlign: textAlign,
          style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
      .trackAlbum => ctx.wrapFlexibleHorizontal(
        WiredTrackAlbum(
          previewOnly: previewOnly,
          textAlign: textAlign,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
          ),
        ),
      ),
      .hoverVolume => WiredHoverVolumeButton(previewOnly: previewOnly),
      .lyricsToggle => _NowPlayingLyricsToggleButton(previewOnly: previewOnly),
      .lyrics => () {
        final panel = LyricsPane(previewOnly: previewOnly);
        if (ctx.isHorizontalGroup) {
          return ctx.hasBoundedWidth
              ? Expanded(child: panel)
              : SizedBox(width: 320.0, child: panel);
        }
        return ctx.hasBoundedHeight
            ? Expanded(child: panel)
            : SizedBox(height: 240.0, child: panel);
      }(),
      .closeNowPlaying => NowPlayingToggleButton(
        isExpanded: true,
        onPressed: previewOnly ? () {} : onClose,
      ),
      .windowControls => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: defaultTitleBarHeight),
        child: TitleBarWindowControls(interactive: !previewOnly),
      ),
      .performanceIndicator => ctx.wrapFlexibleHorizontal(
        IgnorePointer(ignoring: !ctx.isEditing, child: const TitleBarPerformanceIndicator()),
      ),
      _ => const SizedBox.shrink(),
    };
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
