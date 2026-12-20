import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:nordplayer/database/database.dart';

class const ArtistsView({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleStyle = TextStyle(fontSize: 13, color: colorScheme.onSurface);
    final subtitleStyle = TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant);

    final artistsAsync = ref.watch(artistsProvider);
    final artCacheDir = ref.watch(albumArtCacheDirProvider).value;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: artistsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (artists) {
          if (artists.isEmpty) {
            return const Center(child: Text('No artists'));
          }

          return ListView.builder(
            itemCount: artists.length,
            itemExtent: 52.0,
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: false,
            itemBuilder: (context, index) {
              final artist = artists[index];
              final albumLabel = artist.albumCount == 1 ? 'album' : 'albums';
              final trackLabel = artist.trackCount == 1 ? 'track' : 'tracks';
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(_playArtist(ref, artist.id, artCacheDir)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        Text(
                          '${artist.albumCount} $albumLabel · ${artist.trackCount} $trackLabel',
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

  Future<void> _playArtist(WidgetRef ref, int artistId, Directory? artCacheDir) async {
    final tracks = await ref.read(appDatabaseProvider).loadTracksByArtist(artistId);
    if (tracks.isEmpty) return;
    final audioTracks = [
      for (final track in tracks) audioTrackFromTrack(track, artworkCacheDir: artCacheDir),
    ];
    await ref.read(playbackControllerProvider).openTracks(audioTracks, initialIndex: 0);
  }
}
