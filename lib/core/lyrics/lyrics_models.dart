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

/// Vocal lane assignment for a [LyricsLine].
enum LyricsVoice {
  /// Lead singer (aligned to the user's chosen leading side).
  primary,

  /// Secondary duet singer (aligned to the opposite side when not centered).
  opposite,

  /// Group or unison vocals (rendered full-width on the primary side).
  group,
}

/// An instrumental pause preceding `lines[beforeLineIndex]`.
typedef LyricsInstrumentalGap = ({int beforeLineIndex, Duration startTime, Duration endTime});

/// Immutable parsed lyrics document supporting plain, line-synced, word-synced, and instrumental
/// tracks.
@immutable
final class const LyricsDocument({
  required final List<LyricsLine> lines,
  required final LyricsSyncType syncType,
  final bool isInstrumental = false,
  final String? source,
}) {
  static const LyricsDocument empty = LyricsDocument(lines: [], syncType: LyricsSyncType.none);

  bool get isEmpty => lines.isEmpty && !isInstrumental;
  bool get isNotEmpty => !isEmpty;
  bool get isSynced => syncType != LyricsSyncType.none;
  bool get hasDuet => lines.any(
    (line) =>
        line.voice == LyricsVoice.opposite ||
        line.backgroundLines.any((b) => b.voice == LyricsVoice.opposite),
  );

  /// Resolves the currently active line indices, the last started line index, and any qualifying
  /// instrumental gap at [position].
  ///
  /// Multiple lines can be active simultaneously (e.g., overlapping duet vocals or background
  /// vocals). Returns `(active: {}, lastStarted: -1, gap: ...)` when before the first line.
  /// Lines not in `active` with index `<= lastStarted` are passed; lines `> lastStarted` are
  /// upcoming.
  ///
  /// Assumes synced [lines] are sorted ascending by [LyricsLine.startTime].
  ({Set<int> active, int lastStarted, LyricsInstrumentalGap? gap}) resolveLinesAt(
    Duration position, {
    Duration minGap = const Duration(seconds: 4),
  }) {
    if (!isSynced || lines.isEmpty) {
      return (active: const <int>{}, lastStarted: -1, gap: null);
    }

    var low = 0;
    var high = lines.length - 1;
    var lastStarted = -1;
    while (low <= high) {
      final mid = (low + high) >>> 1;
      final start = lines[mid].startTime;
      if (start == null || start > position) {
        high = mid - 1;
      } else {
        lastStarted = mid;
        low = mid + 1;
      }
    }

    if (lastStarted < 0) {
      final firstStart = lines.first.startTime;
      final gap =
          firstStart != null &&
              firstStart >= minGap &&
              position >= Duration.zero &&
              position < firstStart
          ? (beforeLineIndex: 0, startTime: Duration.zero, endTime: firstStart)
          : null;
      return (active: const <int>{}, lastStarted: -1, gap: gap);
    }

    final active = <int>{};
    var maxEnd = Duration.zero;
    for (var i = 0; i <= lastStarted; i++) {
      final line = lines[i];
      final start = line.startTime;
      if (start == null) continue;
      final end = line.groupEndTime;
      if (end != null) {
        if (end > maxEnd) maxEnd = end;
        if (position < end) active.add(i);
      } else {
        if (start > maxEnd) maxEnd = start;
        if (i == lastStarted) active.add(i);
      }
    }

    LyricsInstrumentalGap? gap;
    if (active.isEmpty && lastStarted + 1 < lines.length) {
      final nextStart = lines[lastStarted + 1].startTime;
      if (nextStart != null &&
          position >= maxEnd &&
          position < nextStart &&
          (nextStart - maxEnd) >= minGap) {
        gap = (beforeLineIndex: lastStarted + 1, startTime: maxEnd, endTime: nextStart);
      }
    }
    return (active: active, lastStarted: lastStarted, gap: gap);
  }

  /// Returns all qualifying instrumental gaps (`>= minGap`), keyed by `beforeLineIndex`.
  ///
  /// Assumes synced [lines] are sorted ascending by [LyricsLine.startTime].
  Map<int, LyricsInstrumentalGap> instrumentalGaps({Duration minGap = const Duration(seconds: 4)}) {
    if (!isSynced || lines.isEmpty) return const {};

    final gaps = <int, LyricsInstrumentalGap>{};
    final firstStart = lines.first.startTime;
    if (firstStart != null && firstStart >= minGap) {
      gaps[0] = (beforeLineIndex: 0, startTime: Duration.zero, endTime: firstStart);
    }

    var maxEnd = Duration.zero;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final start = line.startTime;
      if (start == null) continue;
      if (i > 0 && start > maxEnd && (start - maxEnd) >= minGap) {
        gaps[i] = (beforeLineIndex: i, startTime: maxEnd, endTime: start);
      }
      final end = line.groupEndTime ?? start;
      if (end > maxEnd) maxEnd = end;
    }
    return gaps;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsDocument &&
          runtimeType == other.runtimeType &&
          syncType == other.syncType &&
          isInstrumental == other.isInstrumental &&
          source == other.source &&
          listEquals(lines, other.lines);

  @override
  int get hashCode => Object.hash(syncType, isInstrumental, source, Object.hashAll(lines));

  @override
  String toString() =>
      'LyricsDocument(syncType: $syncType, isInstrumental: $isInstrumental, '
      'source: $source, lines: ${lines.length})';
}

/// A single line of lyrics, optionally carrying line-level timing, word-level timing, and
/// nested background vocal lines (`x-bg` in TTML).
@immutable
final class const LyricsLine({
  final Duration? startTime,
  final Duration? endTime,
  required final String text,
  final List<LyricsWord> words = const [],
  final LyricsVoice voice = LyricsVoice.primary,
  final bool isBackground = false,
  final List<LyricsLine> backgroundLines = const [],
}) {
  bool get isEmpty => text.trim().isEmpty && backgroundLines.isEmpty;
  bool get hasWordTiming => words.isNotEmpty;

  /// Latest non-null end timestamp across this line and any nested [backgroundLines].
  Duration? get groupEndTime {
    var latest = endTime;
    for (final bg in backgroundLines) {
      final bgEnd = bg.endTime;
      if (bgEnd != null && (latest == null || bgEnd > latest)) {
        latest = bgEnd;
      }
    }
    return latest;
  }

  LyricsLine copyWith({
    Duration? startTime,
    Duration? endTime,
    String? text,
    List<LyricsWord>? words,
    LyricsVoice? voice,
    bool? isBackground,
    List<LyricsLine>? backgroundLines,
  }) {
    return LyricsLine(
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      text: text ?? this.text,
      words: words ?? this.words,
      voice: voice ?? this.voice,
      isBackground: isBackground ?? this.isBackground,
      backgroundLines: backgroundLines ?? this.backgroundLines,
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
          listEquals(words, other.words) &&
          voice == other.voice &&
          isBackground == other.isBackground &&
          listEquals(backgroundLines, other.backgroundLines);

  @override
  int get hashCode => Object.hash(
    startTime,
    endTime,
    text,
    Object.hashAll(words),
    voice,
    isBackground,
    Object.hashAll(backgroundLines),
  );

  @override
  String toString() =>
      'LyricsLine(startTime: $startTime, endTime: $endTime, text: "$text", '
      'words: ${words.length}, voice: $voice, isBackground: $isBackground, '
      'backgroundLines: ${backgroundLines.length})';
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
