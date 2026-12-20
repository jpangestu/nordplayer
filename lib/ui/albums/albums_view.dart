import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/database/database.dart';

class const AlbumsView({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleStyle = TextStyle(fontSize: 13, color: colorScheme.onSurface);
    final subtitleStyle = TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant);

    final albumsAsync = ref.watch(albumsProvider);
    final artCacheDir = ref.watch(albumArtCacheDirProvider).value;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: albumsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (albums) {
          if (albums.isEmpty) {
            return const Center(child: Text('No albums'));
          }

          return ListView.builder(
            itemCount: albums.length,
            itemExtent: 52.0,
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: false,
            itemBuilder: (context, index) {
              final album = albums[index];
              final trackLabel = album.trackCount == 1 ? 'track' : 'tracks';
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(_playAlbum(ref, album.id, artCacheDir)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        Text(
                          '${album.albumArtist} · ${album.trackCount} $trackLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitleStyle,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _playAlbum(WidgetRef ref, int albumId, Directory? artCacheDir) async {
    final tracks = await ref.read(appDatabaseProvider).loadTracksByAlbum(albumId);
    if (tracks.isEmpty) return;
    final audioTracks = [
      for (final track in tracks) audioTrackFromTrack(track, artworkCacheDir: artCacheDir),
    ];
    await ref.read(playbackControllerProvider).openTracks(audioTracks, initialIndex: 0);
  }
}
