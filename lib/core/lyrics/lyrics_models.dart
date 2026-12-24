import 'package:flutter/foundation.dart' show immutable, listEquals;

/// Synchronization granularity of a [LyricsDocument].
enum LyricsSyncType {
  /// Plain unsynced lyrics text without timestamps.
  none,

  /// Line-by-line synchronized lyrics (standard LRC).
  line,

  /// Word or syllable-by-syllable synchronized lyrics (Enhanced LRC, TTML, etc.).
  word,
}

/// Horizontal text alignment for lyrics displayed in Now Playing.
enum LyricsAlignment { left, center, right }

/// Immutable parsed lyrics document supporting plain, line-synced, and word-synced formats.
@immutable
final class const LyricsDocument({
  required final List<LyricsLine> lines,
  required final LyricsSyncType syncType,
  final String? source,
}) {
  static const LyricsDocument empty = LyricsDocument(lines: [], syncType: LyricsSyncType.none);

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;
  bool get isSynced => syncType != LyricsSyncType.none;

  /// Resolves the active and last passed line indices at [position].
  ///
  /// Returns `(active: -1, passedThrough: -1)` when unsynced, empty, or before the first line.
  /// Inside an explicit gap after a line's [LyricsLine.endTime], `active` is `-1` while
  /// `passedThrough` points at that line so earlier lines stay dimmed as passed.
  ///
  /// Assumes synced [lines] are sorted ascending by [LyricsLine.startTime].
  ({int active, int passedThrough}) resolveLineAt(Duration position) {
    if (!isSynced || lines.isEmpty) return (active: -1, passedThrough: -1);

    var low = 0;
    var high = lines.length - 1;
    var candidate = -1;
    while (low <= high) {
      final mid = (low + high) >>> 1;
      final start = lines[mid].startTime;
      if (start == null || start > position) {
        high = mid - 1;
      } else {
        candidate = mid;
        low = mid + 1;
      }
    }

    if (candidate < 0) return (active: -1, passedThrough: -1);
    final end = lines[candidate].endTime;
    if (end != null && position >= end) return (active: -1, passedThrough: candidate);
    return (active: candidate, passedThrough: candidate - 1);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsDocument &&
          runtimeType == other.runtimeType &&
          syncType == other.syncType &&
          source == other.source &&
          listEquals(lines, other.lines);

  @override
  int get hashCode => Object.hash(syncType, source, Object.hashAll(lines));

  @override
  String toString() =>
      'LyricsDocument(syncType: $syncType, source: $source, lines: ${lines.length})';
}

/// A single line of lyrics, optionally carrying line-level and word-level timing.
@immutable
final class const LyricsLine({
  final Duration? startTime,
  final Duration? endTime,
  required final String text,
  final List<LyricsWord> words = const [],
}) {
  bool get isEmpty => text.trim().isEmpty;
  bool get hasWordTiming => words.isNotEmpty;

  LyricsLine copyWith({
    Duration? startTime,
    Duration? endTime,
    String? text,
    List<LyricsWord>? words,
  }) {
    return LyricsLine(
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      text: text ?? this.text,
      words: words ?? this.words,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsLine &&
          runtimeType == other.runtimeType &&
          startTime == other.startTime &&
          endTime == other.endTime &&
          text == other.text &&
          listEquals(words, other.words);

  @override
  int get hashCode => Object.hash(startTime, endTime, text, Object.hashAll(words));

  @override
  String toString() =>
      'LyricsLine(startTime: $startTime, endTime: $endTime, text: "$text", words: ${words.length})';
}

/// A single timed word or syllable within a [LyricsLine].
///
/// [text] preserves inter-word spacing and syllable boundaries so concatenating
/// `line.words.map((w) => w.text).join()` reproduces [LyricsLine.text].
@immutable
final class const LyricsWord({
  required final Duration startTime,
  final Duration? endTime,
  required final String text,
}) {
  LyricsWord copyWith({Duration? startTime, Duration? endTime, String? text}) {
    return LyricsWord(
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      text: text ?? this.text,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsWord &&
          runtimeType == other.runtimeType &&
          startTime == other.startTime &&
          endTime == other.endTime &&
          text == other.text;

  @override
  int get hashCode => Object.hash(startTime, endTime, text);

  @override
  String toString() => 'LyricsWord(startTime: $startTime, endTime: $endTime, text: "$text")';
}
