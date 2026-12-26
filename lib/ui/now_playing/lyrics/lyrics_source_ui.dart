import 'dart:async';

import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/lyrics/lyrics.dart';
import 'package:path/path.dart' as p;

/// Compact popover menu for picking lyrics sources, saving cached LRCLIB lyrics to the track
/// folder, searching online, and toggling online auto-fetch.
class const LyricsSourceMenu({
  super.key,
  required final AudioTrack track,
  required final VoidCallback onClose,
  required final VoidCallback onOpenSearch,
}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LyricsSourceMenu> createState() => _LyricsSourceMenuState();
}

class _LyricsSourceMenuState extends ConsumerState<LyricsSourceMenu> {
  List<LyricsDocument>? _candidates;
  ({String targetPath, bool alreadyExists})? _saveTarget;
  bool _saving = false;
  bool _confirmingOverwrite = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMetadata());
  }

  Future<void> _loadMetadata() async {
    final repo = ref.read(lyricsRepositoryProvider);
    final (candidates, saveTarget) = await (
      repo.loadAllCandidates(widget.track),
      repo.inspectSaveTarget(widget.track),
    ).wait;
    if (!mounted) return;
    setState(() {
      _candidates = candidates;
      _saveTarget = saveTarget;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final notifier = ref.read(currentLyricsProvider.notifier);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final saved = await notifier.saveToTrackFolder(widget.track);
    if (!mounted) return;
    if (saved) {
      widget.onClose();
      return;
    }
    setState(() {
      _saving = false;
      _confirmingOverwrite = false;
      _saveError = 'Could not save lyrics file';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final nowPlayingConfig = ref.watch(appConfigProvider).nowPlaying;
    final fetchOnline = ref.watch(nowPlayingConfig.fetchOnlineLyrics.provider);
    final activeSource = ref.watch(currentLyricsProvider.select((lyrics) => lyrics.value?.source));
    final saveTarget = _saveTarget;

    return SizedBox(
      width: 272,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
            child: Text(
              'Sources',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (_candidates == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                ),
              ),
            )
          else if (_candidates!.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                'No lyrics found',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ),
            )
          else
            ..._candidates!.map((doc) {
              final isSelected = doc.source != null && doc.source == activeSource;
              final canSaveRow = saveTarget != null && doc.source == 'LRCLIB';

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () {
                            ref
                                .read(currentLyricsProvider.notifier)
                                .selectSource(widget.track, doc);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  LucideIcons.check,
                                  size: 14,
                                  color: isSelected ? colorScheme.primary : Colors.transparent,
                                ),
                                Expanded(
                                  child: Text(
                                    doc.source ?? 'Unknown',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                                      color: isSelected
                                          ? colorScheme.primary
                                          : colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                _SyncBadge(
                                  syncType: doc.syncType,
                                  isInstrumental: doc.isInstrumental,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (canSaveRow)
                        IconButton(
                          onPressed: _saving
                              ? null
                              : () {
                                  if (saveTarget.alreadyExists) {
                                    setState(() => _confirmingOverwrite = !_confirmingOverwrite);
                                  } else {
                                    unawaited(_save());
                                  }
                                },
                          icon: _saving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 1.5),
                                )
                              : const Icon(LucideIcons.save),
                          iconSize: 14,
                          color: _confirmingOverwrite
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          tooltip: 'Save to track folder',
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                  if (canSaveRow && _confirmingOverwrite)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(30, 2, 4, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Overwrite ${p.basename(saveTarget.targetPath)}?',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            spacing: 6,
                            children: [
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => setState(() => _confirmingOverwrite = false),
                                style: TextButton.styleFrom(
                                  visualDensity: .compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                ),
                                child: const Text('Cancel'),
                              ),
                              FilledButton.tonal(
                                onPressed: _saving ? null : _save,
                                style: FilledButton.styleFrom(
                                  visualDensity: .compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                ),
                                child: _saving
                                    ? const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(strokeWidth: 1.5),
                                      )
                                    : const Text('Overwrite'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (canSaveRow && _saveError != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(30, 0, 8, 4),
                      child: Text(
                        _saveError!,
                        style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.error),
                      ),
                    ),
                ],
              );
            }),
          const SizedBox(height: 4),
          Material(
            color: colorScheme.onSurface.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(6),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                widget.onClose();
                widget.onOpenSearch();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    Icon(LucideIcons.search, size: 13, color: colorScheme.onSurfaceVariant),
                    Text(
                      'Search online',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => nowPlayingConfig.fetchOnlineLyrics.value = !fetchOnline,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Text(
                    'Auto-fetch online',
                    style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurface),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message:
                        'Automatically fetch lyrics from LRCLIB\n'
                        'when local lyrics are missing or not word-synced.',
                    child: Icon(
                      LucideIcons.circleHelp,
                      size: 13,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  const Spacer(),
                  _BadgePill(label: fetchOnline ? 'On' : 'Off', emphasized: fetchOnline),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline single-box LRCLIB search view rendered inside `LyricsPane`.
class const LyricsSearchView({
  super.key,
  required final AudioTrack track,
  required final VoidCallback onClose,
}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LyricsSearchView> createState() => _LyricsSearchViewState();
}

class _LyricsSearchViewState extends ConsumerState<LyricsSearchView> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  int _requestToken = 0;
  bool _loading = false;
  String? _error;
  List<LrclibSearchResult> _results = const [];
  int? _applyingId;
  String? _applyError;

  @override
  void initState() {
    super.initState();
    final initialQuery = [
      widget.track.title?.trim(),
      widget.track.artist?.trim(),
    ].where((s) => s != null && s.isNotEmpty).join(' ');
    _controller = TextEditingController(text: initialQuery);
    _focusNode = FocusNode(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    if (initialQuery.isNotEmpty) {
      unawaited(_runSearch());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _controller.text.trim();
    final token = ++_requestToken;
    if (query.isEmpty) {
      setState(() {
        _loading = false;
        _error = null;
        _results = const [];
      });
      return;
    }

    final repo = ref.read(lyricsRepositoryProvider);
    setState(() {
      _loading = true;
      _error = null;
      _applyError = null;
    });
    final response = await repo.searchOnline(query);
    if (!mounted || token != _requestToken) return;
    setState(() {
      _loading = false;
      _error = response.error;
      _results = response.results;
    });
  }

  Future<void> _applyResult(LrclibSearchResult result) async {
    if (_applyingId != null) return;
    final notifier = ref.read(currentLyricsProvider.notifier);
    setState(() {
      _applyingId = result.id;
      _applyError = null;
    });
    final doc = await notifier.applySearchResult(widget.track, result);
    if (!mounted) return;
    if (doc != null) {
      widget.onClose();
      return;
    }
    setState(() {
      _applyingId = null;
      _applyError = 'Could not parse selected lyrics';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trackDurationSec = widget.track.duration?.inSeconds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Row(
            spacing: 4,
            children: [
              IconButton(
                onPressed: widget.onClose,
                color: colorScheme.onSurfaceVariant,
                icon: const Icon(LucideIcons.arrowLeft),
                iconSize: 16,
                tooltip: 'Back to lyrics',
                visualDensity: .compact,
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.onSurface.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.35)),
                  ),
                  padding: const EdgeInsets.only(left: 10, right: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => unawaited(_runSearch()),
                          style: theme.textTheme.bodyMedium,
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            hintText: 'Search LRCLIB…',
                            hintStyle: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _controller,
                        builder: (_, value, _) => value.text.isEmpty
                            ? const SizedBox.shrink()
                            : IconButton(
                                onPressed: () {
                                  _controller.clear();
                                  _focusNode.requestFocus();
                                },
                                color: colorScheme.onSurfaceVariant,
                                icon: const Icon(LucideIcons.x),
                                iconSize: 14,
                                tooltip: 'Clear search',
                                visualDensity: .compact,
                              ),
                      ),
                      IconButton(
                        onPressed: _loading ? null : () => unawaited(_runSearch()),
                        color: colorScheme.onSurfaceVariant,
                        icon: _loading
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 1.5),
                              )
                            : const Icon(LucideIcons.search),
                        iconSize: 15,
                        tooltip: 'Search',
                        visualDensity: .compact,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_applyError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              _applyError!,
              style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.error),
            ),
          ),
        if (_loading && _results.isEmpty)
          const Expanded(
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_error != null)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(onPressed: _runSearch, child: const Text('Retry')),
                ],
              ),
            ),
          )
        else if (_results.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                _controller.text.trim().isEmpty
                    ? 'Enter a song title or artist'
                    : 'No matching lyrics found',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              itemCount: _results.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                thickness: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.2),
              ),
              itemBuilder: (_, index) {
                final result = _results[index];
                final subtitle = [
                  if (result.artistName.isNotEmpty) result.artistName,
                  if (result.albumName != null) result.albumName!,
                ].join(' · ');
                final durationMatches =
                    trackDurationSec != null &&
                    trackDurationSec > 0 &&
                    result.durationSec != null &&
                    (result.durationSec! - trackDurationSec).abs() <= 3;

                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _applyingId != null ? null : () => unawaited(_applyResult(result)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                result.trackName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            if (result.durationSec case final sec? when sec > 0)
                              Text(
                                '${sec.round() ~/ 60}:'
                                '${(sec.round() % 60).toString().padLeft(2, '0')}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'jetbrains_mono',
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  color: durationMatches
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                            if (_applyingId == result.id)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 1.5),
                              )
                            else
                              _SyncBadge(
                                syncType: result.syncType,
                                isInstrumental: result.instrumental,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

// ====== Helpers ==================================================================================

class const _BadgePill({required final String label, final bool emphasized = false})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: emphasized
            ? colorScheme.primary.withValues(alpha: 0.16)
            : colorScheme.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w500,
          color: emphasized ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class const _SyncBadge({required final LyricsSyncType syncType, final bool isInstrumental = false})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final (label, emphasized) = switch ((isInstrumental, syncType)) {
      (true, _) => ('Instrumental', false),
      (false, LyricsSyncType.word) => ('Word-synced', true),
      (false, LyricsSyncType.line) => ('Line-synced', false),
      (false, LyricsSyncType.none) => ('Plain', false),
    };
    return _BadgePill(label: label, emphasized: emphasized);
  }
}
