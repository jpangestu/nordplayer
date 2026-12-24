import 'package:nordplayer/core/lyrics/lyrics_models.dart';

final RegExp _lineTimestampRegex = RegExp(r'\[(\d+):([0-5]?\d)(?:[.:](\d+))?\]');
final RegExp _wordTimestampRegex = RegExp(r'<(\d+):([0-5]?\d)(?:[.:](\d+))?>');
final RegExp _offsetTagRegex = RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]$', caseSensitive: false);
final RegExp _metadataTagRegex = RegExp(r'^\[[a-zA-Z]+:.*\]$');

typedef _TimedEntry = ({
  Duration rawStartTime,
  Duration? rawEndTime,
  String text,
  List<LyricsWord> rawWords,
  int order,
});

/// Parses plain text, standard LRC, or Enhanced word-synced LRC into a [LyricsDocument].
///
/// Strips a leading UTF-8 BOM and handles repeated leading timestamps (`[00:12.00][01:05.50]`),
/// `[offset:±ms]` timing shifts (positive shifts timestamps earlier), metadata tag lines
/// (`[ti:]`, `[ar:]`, etc.), inline `<mm:ss.xx>` word timestamps, and empty timed break markers.
LyricsDocument parseLyrics(String raw, {String? source}) {
  final withoutBom = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final normalized = withoutBom.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (normalized.trim().isEmpty) return LyricsDocument.empty;

  final rawLines = normalized.split('\n');
  final entries = <_TimedEntry>[];
  var offset = Duration.zero;
  var order = 0;

  for (final rawLine in rawLines) {
    final trimmedLine = rawLine.trim();
    if (trimmedLine.isEmpty) continue;

    final offsetMatch = _offsetTagRegex.firstMatch(trimmedLine);
    if (offsetMatch != null) {
      final ms = int.tryParse(offsetMatch.group(1)!);
      if (ms != null) offset = Duration(milliseconds: ms);
      continue;
    }

    final timestamps = <Duration>[];
    var pos = 0;
    while (pos < trimmedLine.length) {
      final match = _lineTimestampRegex.matchAsPrefix(trimmedLine, pos);
      if (match == null) break;
      timestamps.add(_parseTimestamp(match.group(1)!, match.group(2)!, match.group(3)));
      pos = match.end;
    }
    if (timestamps.isEmpty) continue;

    final content = trimmedLine.substring(pos);
    if (!_wordTimestampRegex.hasMatch(content)) {
      final text = content.trim();
      for (final ts in timestamps) {
        entries.add((
          rawStartTime: ts,
          rawEndTime: null,
          text: text,
          rawWords: const [],
          order: order++,
        ));
      }
      continue;
    }

    final firstTime = timestamps.first;
    final parsed = _parseEnhancedContent(content, firstTime);
    for (final ts in timestamps) {
      final delta = ts - firstTime;
      final shiftedWords = [
        for (final w in parsed.words)
          LyricsWord(
            startTime: w.startTime + delta,
            endTime: w.endTime != null ? w.endTime! + delta : null,
            text: w.text,
          ),
      ];
      entries.add((
        rawStartTime: ts,
        rawEndTime: parsed.endTime != null ? parsed.endTime! + delta : null,
        text: parsed.text,
        rawWords: shiftedWords,
        order: order++,
      ));
    }
  }

  if (entries.isEmpty) {
    return _parsePlainLyrics(rawLines, source: source);
  }

  // Clamping `t - offset` at zero is monotonic, so sorting raw times matches offset-adjusted order.
  entries.sort((a, b) {
    final cmp = a.rawStartTime.compareTo(b.rawStartTime);
    return cmp != 0 ? cmp : a.order.compareTo(b.order);
  });

  final emitted = <LyricsLine>[];
  var hasWordTiming = false;

  for (final entry in entries) {
    final startTime = _applyOffset(entry.rawStartTime, offset);
    final isBreak = entry.text.isEmpty;

    if (emitted.isNotEmpty) {
      final prev = emitted.last;
      final canClose =
          prev.endTime == null &&
          (isBreak ? startTime >= prev.startTime! : startTime > prev.startTime!);
      if (canClose) {
        var words = prev.words;
        if (prev.hasWordTiming && words.last.endTime == null && startTime > words.last.startTime) {
          words = List<LyricsWord>.unmodifiable([
            ...words.sublist(0, words.length - 1),
            words.last.copyWith(endTime: startTime),
          ]);
        }
        emitted[emitted.length - 1] = prev.copyWith(endTime: startTime, words: words);
      }
    }
    if (isBreak) continue;

    final endTime = entry.rawEndTime != null ? _applyOffset(entry.rawEndTime!, offset) : null;
    final words = <LyricsWord>[];
    for (final w in entry.rawWords) {
      final wStart = _applyOffset(w.startTime, offset);
      final wEnd = w.endTime != null ? _applyOffset(w.endTime!, offset) : null;
      words.add(
        LyricsWord(
          startTime: wStart,
          endTime: wEnd != null && wEnd > wStart ? wEnd : null,
          text: w.text,
        ),
      );
    }
    if (words.isNotEmpty) hasWordTiming = true;

    emitted.add(
      LyricsLine(
        startTime: startTime,
        endTime: endTime != null && endTime > startTime ? endTime : null,
        text: entry.text,
        words: words.isEmpty ? const [] : List<LyricsWord>.unmodifiable(words),
      ),
    );
  }

  if (emitted.isEmpty) return LyricsDocument.empty;

  return LyricsDocument(
    lines: List<LyricsLine>.unmodifiable(emitted),
    syncType: hasWordTiming ? LyricsSyncType.word : LyricsSyncType.line,
    source: source,
  );
}

({List<LyricsWord> words, String text, Duration? endTime}) _parseEnhancedContent(
  String content,
  Duration lineStart,
) {
  final matches = _wordTimestampRegex.allMatches(content).toList();
  final segments = <({Duration start, String text})>[];

  final leading = content.substring(0, matches.first.start);
  if (leading.isNotEmpty) {
    segments.add((start: lineStart, text: leading));
  }

  Duration? explicitEnd;
  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final start = _parseTimestamp(match.group(1)!, match.group(2)!, match.group(3));
    final textEnd = i + 1 < matches.length ? matches[i + 1].start : content.length;
    final segmentText = content.substring(match.end, textEnd);
    final isTrailingMarker = i == matches.length - 1 && segmentText.trim().isEmpty;

    if (isTrailingMarker) {
      explicitEnd = start;
      continue;
    }
    if (segmentText.isNotEmpty) {
      segments.add((start: start, text: segmentText));
    }
  }

  // Drop outer whitespace-only segments and trim edges so line.text has no outer spaces.
  while (segments.isNotEmpty && segments.first.text.trim().isEmpty) {
    segments.removeAt(0);
  }
  while (segments.isNotEmpty && segments.last.text.trim().isEmpty) {
    segments.removeLast();
  }
  if (segments.isEmpty) {
    return (words: const [], text: '', endTime: explicitEnd);
  }

  segments[0] = (start: segments.first.start, text: segments.first.text.trimLeft());
  final last = segments.last;
  segments[segments.length - 1] = (start: last.start, text: last.text.trimRight());

  final words = <LyricsWord>[];
  for (var i = 0; i < segments.length; i++) {
    final seg = segments[i];
    final nextStart = i + 1 < segments.length ? segments[i + 1].start : explicitEnd;
    words.add(
      LyricsWord(
        startTime: seg.start,
        endTime: nextStart != null && nextStart > seg.start ? nextStart : null,
        text: seg.text,
      ),
    );
  }

  return (words: words, text: words.map((w) => w.text).join(), endTime: explicitEnd);
}

LyricsDocument _parsePlainLyrics(List<String> rawLines, {String? source}) {
  final lines = <LyricsLine>[];
  var pendingBlank = false;

  for (final rawLine in rawLines) {
    final trimmed = rawLine.trim();
    if (_metadataTagRegex.hasMatch(trimmed)) continue;
    if (trimmed.isEmpty) {
      if (lines.isNotEmpty) pendingBlank = true;
      continue;
    }
    if (pendingBlank) {
      lines.add(const LyricsLine(text: ''));
      pendingBlank = false;
    }
    lines.add(LyricsLine(text: trimmed));
  }

  if (lines.isEmpty) return LyricsDocument.empty;

  return LyricsDocument(
    lines: List<LyricsLine>.unmodifiable(lines),
    syncType: LyricsSyncType.none,
    source: source,
  );
}

Duration _parseTimestamp(String minutesStr, String secondsStr, String? fractionStr) {
  final minutes = int.parse(minutesStr);
  final seconds = int.parse(secondsStr);
  var millis = 0;
  if (fractionStr != null && fractionStr.isNotEmpty) {
    final normalized = fractionStr.length >= 3
        ? fractionStr.substring(0, 3)
        : fractionStr.padRight(3, '0');
    millis = int.parse(normalized);
  }
  return Duration(minutes: minutes, seconds: seconds, milliseconds: millis);
}

Duration _applyOffset(Duration time, Duration offset) {
  final adjusted = time - offset;
  return adjusted.isNegative ? Duration.zero : adjusted;
}
