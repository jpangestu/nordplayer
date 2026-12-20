import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/database/database.dart';

class const LibraryView({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleStyle = TextStyle(fontSize: 13, color: colorScheme.onSurface);
    final selectedTitleStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colorScheme.primary,
    );
    final subtitleStyle = TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant);
    final selectedBg = colorScheme.primaryContainer.withValues(alpha: 0.4);

    final tracksAsync = ref.watch(tracksProvider);
    final artCacheDir = ref.watch(albumArtCacheDirProvider).value;
    final currentTrackId = ref.watch(currentTrackProvider.select((t) => t?.id));

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: tracksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (tracks) {
          if (tracks.isEmpty) {
            return const Center(child: Text('No tracks'));
          }

          return ListView.builder(
            itemCount: tracks.length,
            itemExtent: 52.0,
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: false,
            itemBuilder: (context, index) {
              final track = tracks[index];
              final isSelected = currentTrackId == '${track.id}';
              final row = Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: isSelected ? selectedTitleStyle : titleStyle,
                    ),
                    Text(
                      '${track.displayArtists} · ${track.albumTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: subtitleStyle,
                    ),
                  ],
                ),
              );
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(_playFromIndex(ref, tracks, index, artCacheDir)),
                  child: isSelected ? ColoredBox(color: selectedBg, child: row) : row,
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _playFromIndex(
    WidgetRef ref,
    List<Track> tracks,
    int index,
    Directory? artCacheDir,
  ) async {
    final audioTracks = [
      for (final track in tracks) audioTrackFromTrack(track, artworkCacheDir: artCacheDir),
    ];
    await ref.read(playbackControllerProvider).openTracks(audioTracks, initialIndex: index);
  }
}
