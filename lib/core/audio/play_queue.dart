import 'dart:math' as math;

import 'package:nordplayer/core/audio/audio_models.dart';

/// Internal identity-keyed wrapper so duplicate [AudioTrack] instances in the queue remain distinct
/// across removal, Play Next insertion, and shuffle/unshuffle restoration.
final class _QueueEntry(final AudioTrack track);

/// Pure Dart playback queue owning ordering, shuffle, unshuffle restoration, and repeat semantics
/// independently of any audio backend.
///
/// The backend only ever receives the active track and [peekNext] for gapless prefetching, so
/// large queues scale without pushing thousands of entries into the native engine.
final class PlayQueue({
  bool initialShuffle = false,
  PlaybackRepeatMode initialRepeatMode = PlaybackRepeatMode.off,
  math.Random? random,
}) {
  final math.Random _random = random ?? math.Random();
  final List<_QueueEntry> _originalItems = [];
  final List<_QueueEntry> _activeItems = [];

  int _currentIndex = -1;
  bool _isShuffle = initialShuffle;
  PlaybackRepeatMode _repeatMode = initialRepeatMode;

  // ====== Read-Only State ========================================================================

  bool get isEmpty => _activeItems.isEmpty;
  bool get isNotEmpty => _activeItems.isNotEmpty;
  int get length => _activeItems.length;
  int get currentIndex => _currentIndex;
  bool get isShuffle => _isShuffle;
  PlaybackRepeatMode get repeatMode => _repeatMode;

  _QueueEntry? get _currentEntry => _currentIndex >= 0 && _currentIndex < _activeItems.length
      ? _activeItems[_currentIndex]
      : null;

  AudioTrack? get currentTrack => _currentEntry?.track;

  PlaybackQueueSnapshot get snapshot => _activeItems.isEmpty
      ? PlaybackQueueSnapshot.empty
      : PlaybackQueueSnapshot(
          items: List<AudioTrack>.unmodifiable([for (final entry in _activeItems) entry.track]),
          currentIndex: _currentIndex,
        );

  /// Returns the upcoming track that should be gaplessly preloaded, or `null` when playback should
  /// stop at the end or loop the current track via the backend (`PlaybackRepeatMode.one`).
  AudioTrack? peekNext() {
    if (_activeItems.isEmpty || _currentIndex < 0) return null;
    if (_repeatMode == PlaybackRepeatMode.one) return null;

    final nextIndex = _currentIndex + 1;
    if (nextIndex < _activeItems.length) {
      return _activeItems[nextIndex].track;
    }
    if (_repeatMode == PlaybackRepeatMode.all && _activeItems.isNotEmpty) {
      return _activeItems.first.track;
    }
    return null;
  }

  // ====== Queue Mutations ========================================================================

  /// Replaces the entire queue with [tracks], starting at [initialIndex].
  ///
  /// When shuffle is active, the track at [initialIndex] is pinned to index `0` so the requested
  /// track always plays first while the remaining tracks are shuffled after it.
  AudioTrack? openTracks(List<AudioTrack> tracks, {int initialIndex = 0}) {
    final entries = [for (final track in tracks) _QueueEntry(track)];
    _originalItems
      ..clear()
      ..addAll(entries);
    _activeItems.clear();

    if (entries.isEmpty) {
      _currentIndex = -1;
      return null;
    }

    final clamped = initialIndex.clamp(0, entries.length - 1);
    if (_isShuffle) {
      final first = entries[clamped];
      final rest = <_QueueEntry>[
        for (var i = 0; i < entries.length; i++)
          if (i != clamped) entries[i],
      ];
      _shuffleInPlace(rest);
      _activeItems
        ..add(first)
        ..addAll(rest);
      _currentIndex = 0;
    } else {
      _activeItems.addAll(entries);
      _currentIndex = clamped;
    }

    return currentTrack;
  }

  /// Appends [track] to the end of the queue. Returns `true` if the queue was previously empty.
  bool addTrack(AudioTrack track) => addTracks([track]);

  /// Appends [tracks] to the end of the queue. Returns `true` if the queue was previously empty
  /// and at least one track was added.
  bool addTracks(List<AudioTrack> tracks) {
    if (tracks.isEmpty) return false;
    final wasEmpty = _activeItems.isEmpty;
    final entries = [for (final track in tracks) _QueueEntry(track)];
    _originalItems.addAll(entries);
    _activeItems.addAll(entries);
    if (wasEmpty) {
      _currentIndex = 0;
    }
    return wasEmpty;
  }

  /// Inserts [track] immediately after the currently active track (Play Next).
  /// Returns `true` if the queue was previously empty.
  bool insertNext(AudioTrack track) {
    if (_activeItems.isEmpty) {
      return addTrack(track);
    }
    final entry = _QueueEntry(track);
    final activeInsert = (_currentIndex + 1).clamp(0, _activeItems.length);
    _activeItems.insert(activeInsert, entry);

    final current = _currentEntry;
    final originalIdx = current != null ? _originalItems.indexOf(current) : -1;
    if (originalIdx >= 0) {
      _originalItems.insert(originalIdx + 1, entry);
    } else {
      _originalItems.add(entry);
    }
    return false;
  }

  /// Moves the active cursor to [index] and returns the new active track, or `null` if invalid.
  AudioTrack? jumpTo(int index) {
    if (index < 0 || index >= _activeItems.length) return null;
    _currentIndex = index;
    return currentTrack;
  }

  /// Removes the track at [index] from the queue.
  ({bool activeTrackChanged, AudioTrack? nextCurrent}) removeAt(int index) {
    if (index < 0 || index >= _activeItems.length) {
      return (activeTrackChanged: false, nextCurrent: currentTrack);
    }

    final removed = _activeItems.removeAt(index);
    _originalItems.remove(removed);

    if (_activeItems.isEmpty) {
      _currentIndex = -1;
      return (activeTrackChanged: true, nextCurrent: null);
    }

    if (index < _currentIndex) {
      _currentIndex--;
      return (activeTrackChanged: false, nextCurrent: currentTrack);
    }

    if (index == _currentIndex) {
      _currentIndex = _currentIndex.clamp(0, _activeItems.length - 1);
      return (activeTrackChanged: true, nextCurrent: currentTrack);
    }

    return (activeTrackChanged: false, nextCurrent: currentTrack);
  }

  /// Reorders the track at [from] to [to] while keeping the active track pinned.
  void move(int from, int to) {
    if (from < 0 || from >= _activeItems.length || to < 0 || to >= _activeItems.length) return;
    if (from == to) return;

    final moved = _activeItems.removeAt(from);
    _activeItems.insert(to, moved);

    if (_currentIndex == from) {
      _currentIndex = to;
    } else if (from < _currentIndex && to >= _currentIndex) {
      _currentIndex--;
    } else if (from > _currentIndex && to <= _currentIndex) {
      _currentIndex++;
    }

    if (!_isShuffle) {
      final originalMoved = _originalItems.removeAt(from);
      _originalItems.insert(to, originalMoved);
    }
  }

  /// Clears the queue, optionally preserving only the currently active track.
  void clear({bool keepCurrent = false}) {
    final current = keepCurrent ? _currentEntry : null;
    _originalItems.clear();
    _activeItems.clear();

    if (current != null) {
      _originalItems.add(current);
      _activeItems.add(current);
      _currentIndex = 0;
    } else {
      _currentIndex = -1;
    }
  }

  // ====== Navigation & Modes =====================================================================

  /// Advances the cursor for a manual Next command. Returns the new track, or `null` at the end.
  AudioTrack? stepNext() {
    if (_activeItems.isEmpty || _currentIndex < 0) return null;

    final nextIndex = _currentIndex + 1;
    if (nextIndex < _activeItems.length) {
      _currentIndex = nextIndex;
      return currentTrack;
    }
    if (_repeatMode == PlaybackRepeatMode.all) {
      _currentIndex = 0;
      return currentTrack;
    }
    return null;
  }

  /// Advances the cursor after the backend gaplessly promoted the preloaded [peekNext] track.
  AudioTrack? commitAutoAdvance() {
    if (_activeItems.isEmpty || _currentIndex < 0) return null;
    if (_repeatMode == PlaybackRepeatMode.one) return currentTrack;
    return stepNext();
  }

  /// Moves the cursor backward for a manual Previous command. Returns `null` when already at start
  /// without wrap-around.
  AudioTrack? stepPrevious() {
    if (_activeItems.isEmpty || _currentIndex < 0) return null;

    if (_currentIndex > 0) {
      _currentIndex--;
      return currentTrack;
    }
    if (_repeatMode == PlaybackRepeatMode.all && _activeItems.length > 1) {
      _currentIndex = _activeItems.length - 1;
      return currentTrack;
    }
    return null;
  }

  /// Enables or disables shuffle while keeping the currently playing track active.
  void setShuffle(bool enabled) {
    if (_isShuffle == enabled) return;
    _isShuffle = enabled;

    if (_originalItems.isEmpty) return;
    final current = _currentEntry;

    _activeItems.clear();
    if (enabled) {
      if (current != null) {
        final rest = <_QueueEntry>[
          for (final item in _originalItems)
            if (!identical(item, current)) item,
        ];
        _shuffleInPlace(rest);
        _activeItems
          ..add(current)
          ..addAll(rest);
        _currentIndex = 0;
      } else {
        _activeItems.addAll(_originalItems);
        _shuffleInPlace(_activeItems);
        _currentIndex = -1;
      }
    } else {
      _activeItems.addAll(_originalItems);
      _currentIndex = current != null ? _activeItems.indexOf(current) : -1;
    }
  }

  /// Updates the repeat policy.
  void setRepeatMode(PlaybackRepeatMode mode) {
    _repeatMode = mode;
  }

  void _shuffleInPlace(List<_QueueEntry> list) {
    for (var i = list.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
  }
}
