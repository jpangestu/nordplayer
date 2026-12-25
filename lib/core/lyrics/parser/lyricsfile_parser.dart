import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:yaml/yaml.dart';

/// Parses LRCLIB Lyricsfile YAML (`.lyricsfile.yaml`, Draft 1.0) into a [LyricsDocument].
///
/// Supports `metadata.instrumental`, line-synced `lines`, word-synced `words` entries, and `plain`
/// fallback text. Ignores `metadata.offset_ms` because its sign/application is not finalized in
/// the draft specification.
LyricsDocument parseLyricsfile(String raw, {String? source}) {
  final withoutBom = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  if (withoutBom.trim().isEmpty) return LyricsDocument.empty;

  final Object? parsed;
  try {
    parsed = loadYaml(withoutBom);
  } on YamlException {
    return LyricsDocument.empty;
  }
  if (parsed is! YamlMap) return LyricsDocument.empty;
  final supportedVersion = switch (parsed['version']) {
    final String v => v.trim() == '1' || v.trim().startsWith('1.'),
    final num v => v >= 1 && v < 2,
    _ => false,
  };
  if (!supportedVersion) return LyricsDocument.empty;

  final metadata = parsed['metadata'];
  if (metadata is YamlMap && metadata['instrumental'] == true) {
    return LyricsDocument(
      lines: const [],
      syncType: LyricsSyncType.none,
      isInstrumental: true,
      source: source,
    );
  }

  final rawLines = parsed['lines'];
  if (rawLines is YamlList) {
    final synced = _parseSyncedLines(rawLines, source: source);
    if (synced != null) return synced;
  }

  final plain = parsed['plain'];
  if (plain is String) {
    return _parsePlainText(plain, source: source);
  }

  return LyricsDocument.empty;
}

LyricsDocument? _parseSyncedLines(YamlList rawLines, {String? source}) {
  final entries = <({LyricsLine line, int order})>[];
  var order = 0;

  for (final item in rawLines) {
    if (item is! YamlMap) continue;
    final start = _readDurationMs(item['start_ms']);
    if (start == null) continue;
    final rawEnd = _readDurationMs(item['end_ms']);
    final end = rawEnd != null && rawEnd > start ? rawEnd : null;

    final rawWords = item['words'];
    if (rawWords is YamlList) {
      final words = _parseWords(rawWords, fallbackEnd: end);
      if (words.isNotEmpty) {
        entries.add((
          line: LyricsLine(
            startTime: start,
            endTime: end,
            text: words.map((w) => w.text).join(),
            words: words,
          ),
          order: order++,
        ));
        continue;
      }
    }

    final text = item['text'];
    if (text is! String && text is! num && text is! bool) continue;
    final trimmed = '$text'.trim();
    if (trimmed.isEmpty) continue;

    entries.add((line: LyricsLine(startTime: start, endTime: end, text: trimmed), order: order++));
  }

  if (entries.isEmpty) return null;

  entries.sort((a, b) {
    final cmp = a.line.startTime!.compareTo(b.line.startTime!);
    return cmp != 0 ? cmp : a.order.compareTo(b.order);
  });

  final lines = [for (final e in entries) e.line];
  var hasWordTiming = false;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.hasWordTiming) hasWordTiming = true;
    if (line.endTime != null) continue;

    final start = line.startTime!;
    for (var j = i + 1; j < lines.length; j++) {
      final nextStart = lines[j].startTime!;
      if (nextStart > start) {
        var words = line.words;
        if (line.hasWordTiming && words.last.endTime == null && nextStart > words.last.startTime) {
          words = List<LyricsWord>.unmodifiable([
            ...words.sublist(0, words.length - 1),
            words.last.copyWith(endTime: nextStart),
          ]);
        }
        lines[i] = line.copyWith(endTime: nextStart, words: words);
        break;
      }
    }
  }

  return LyricsDocument(
    lines: List<LyricsLine>.unmodifiable(lines),
    syncType: hasWordTiming ? LyricsSyncType.word : LyricsSyncType.line,
    source: source,
  );
}

List<LyricsWord> _parseWords(YamlList rawWords, {Duration? fallbackEnd}) {
  final raw = <({Duration start, Duration? end, String text})>[];

  for (final item in rawWords) {
    if (item is! YamlMap) continue;
    final start = _readDurationMs(item['start_ms']);
    final text = item['text'];
    if (start == null || (text is! String && text is! num && text is! bool)) continue;
    final value = '$text';
    if (value.isEmpty) continue;
    raw.add((start: start, end: _readDurationMs(item['end_ms']), text: value));
  }

  while (raw.isNotEmpty && raw.first.text.trim().isEmpty) {
    raw.removeAt(0);
  }
  while (raw.isNotEmpty && raw.last.text.trim().isEmpty) {
    raw.removeLast();
  }
  if (raw.isEmpty) return const [];

  final first = raw.first;
  raw[0] = (start: first.start, end: first.end, text: first.text.trimLeft());
  final last = raw.last;
  raw[raw.length - 1] = (start: last.start, end: last.end, text: last.text.trimRight());

  final words = <LyricsWord>[];
  for (var i = 0; i < raw.length; i++) {
    final w = raw[i];
    final nextStart = i + 1 < raw.length ? raw[i + 1].start : fallbackEnd;
    final end = w.end ?? nextStart;
    words.add(
      LyricsWord(
        startTime: w.start,
        endTime: end != null && end > w.start ? end : null,
        text: w.text,
      ),
    );
  }
  return List<LyricsWord>.unmodifiable(words);
}

LyricsDocument _parsePlainText(String plain, {String? source}) {
  final normalized = plain.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = <LyricsLine>[];
  var pendingBlank = false;

  for (final rawLine in normalized.split('\n')) {
    final trimmed = rawLine.trim();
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

Duration? _readDurationMs(Object? value) =>
    value is int && value >= 0 ? Duration(milliseconds: value) : null;
