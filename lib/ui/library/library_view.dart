import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';

class const LibraryView({super.key}) extends ConsumerWidget {
  static const XTypeGroup _audioFileTypes = XTypeGroup(
    label: 'Audio Files',
    extensions: <String>['mp3', 'flac', 'ogg'],
  );

  Future<List<AudioTrack>> _pickAudioTracks() async {
    final files = await openFiles(acceptedTypeGroups: const <XTypeGroup>[_audioFileTypes]);
    return [
      for (final file in files)
        if (file.path.isNotEmpty) AudioTrack.fromFilePath(file.path),
    ];
  }

  Future<void> _openFiles(WidgetRef ref) async {
    final tracks = await _pickAudioTracks();
    if (tracks.isEmpty) return;
    await ref.read(playbackControllerProvider).openTracks(tracks, initialIndex: 0, play: true);
  }

  Future<void> _addFiles(WidgetRef ref) async {
    final tracks = await _pickAudioTracks();
    if (tracks.isEmpty) return;
    await ref.read(playbackControllerProvider).addTracks(tracks);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final queue = ref.watch(playbackQueueProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final lastError = ref.watch(playbackErrorProvider);

    if (queue.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.libraryBig,
                size: 32,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 10),
              Text(
                'Library',
                style: TextStyle(
                  fontFamily: 'inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Open local audio files to start playback',
                style: TextStyle(
                  fontFamily: 'inter',
                  fontSize: 12.5,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => unawaited(_openFiles(ref)),
                icon: const Icon(LucideIcons.folderOpen, size: 16),
                label: const Text('Open Audio Files…'),
              ),
              if (lastError != null && lastError.isFatal) ...[
                const SizedBox(height: 16),
                _ErrorBanner(message: lastError.message),
              ],
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Queue (${queue.length})',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_addFiles(ref)),
                  icon: const Icon(LucideIcons.plus, size: 15),
                  label: const Text('Add Files'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => unawaited(_openFiles(ref)),
                  icon: const Icon(LucideIcons.folderOpen, size: 15),
                  label: const Text('Open Files'),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Clear queue',
                  onPressed: () => unawaited(ref.read(playbackControllerProvider).clearQueue()),
                  icon: const Icon(LucideIcons.trash2, size: 16),
                ),
              ],
            ),
            if (lastError != null && lastError.isFatal) ...[
              const SizedBox(height: 10),
              _ErrorBanner(message: lastError.message),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: ListView.separated(
                itemCount: queue.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                itemBuilder: (context, index) {
                  final item = queue.items[index];
                  final isActive = index == queue.currentIndex;
                  final effectiveTrack = isActive && currentTrack != null ? currentTrack : item;
                  final subtitle = effectiveTrack.displayArtist.isNotEmpty
                      ? effectiveTrack.displayArtist
                      : item.uri;

                  return _QueueTrackRow(
                    index: index,
                    title: effectiveTrack.displayTitle,
                    subtitle: subtitle,
                    isActive: isActive,
                    isPlaying: isActive && isPlaying,
                    onTap: () =>
                        unawaited(ref.read(playbackControllerProvider).jumpToQueueIndex(index)),
                    onRemove: () =>
                        unawaited(ref.read(playbackControllerProvider).removeFromQueue(index)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class const _QueueTrackRow({
  required final int index,
  required final String title,
  required final String subtitle,
  required final bool isActive,
  required final bool isPlaying,
  required final VoidCallback onTap,
  required final VoidCallback onRemove,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: isActive ? colorScheme.primaryContainer.withValues(alpha: 0.4) : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: isActive
                    ? Icon(
                        isPlaying ? LucideIcons.volume2 : LucideIcons.pause,
                        size: 15,
                        color: colorScheme.primary,
                      )
                    : Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'inter',
                        fontSize: 13,
                        fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                        color: isActive ? colorScheme.primary : colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'inter',
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove from queue',
                onPressed: onRemove,
                icon: Icon(LucideIcons.x, size: 15, color: colorScheme.onSurfaceVariant),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class const _ErrorBanner({required final String message}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.circleAlert, size: 15, color: colorScheme.error),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'inter', fontSize: 12, color: colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
