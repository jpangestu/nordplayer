import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:xml/xml.dart';

final RegExp _xmlWhitespaceRegex = RegExp(r'\s+');
final RegExp _ttmlUnitTimeRegex = RegExp(r'^(\d+(?:\.\d+)?)(ms|s)$');

/// Parses Apple Music / LyricsPlus style TTML lyrics into a [LyricsDocument].
///
/// Supports `<p>` line timing, `<span begin="..." end="...">` word or syllable timing (preserving
/// exact inter-span spacing), `<ttm:agent>` duet voice classification, and `ttm:role="x-bg"`
/// background vocal lines nested inside their parent [LyricsLine] (with enclosing parentheses
/// stripped). Skips `x-translation` and `x-roman` spans.
LyricsDocument parseTtmlLyrics(String raw, {String? source}) {
  final withoutBom = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  if (withoutBom.trim().isEmpty) return LyricsDocument.empty;

  final XmlElement root;
  try {
    root = XmlDocument.parse(withoutBom).rootElement;
  } on XmlException {
    return LyricsDocument.empty;
  }

  final head = root.descendantElements.where((e) => e.localName == 'head').firstOrNull;
  final agentTypes = {
    if (head != null)
      for (final agent in head.descendantElements.where((e) => e.localName == 'agent'))
        if (_attr(agent, 'id') case final id? when id.isNotEmpty) id: _attr(agent, 'type') ?? '',
  };
  // Prefer declared `v1` as primary (AMLL marks secondary singers like `v2` with type="other"
  // even when they sing before `v1`).
  String? primaryAgentId = agentTypes.containsKey('v1')
      ? 'v1'
      : agentTypes.entries
            .where((e) => e.value != 'group' && e.key != 'v1000')
            .map((e) => e.key)
            .firstOrNull;
  LyricsVoice resolveVoice(String? agentId) {
    if (agentId == null || agentId.isEmpty) return LyricsVoice.primary;
    if (agentTypes[agentId] == 'group' || agentId == 'v1000') return LyricsVoice.group;
    primaryAgentId ??= agentId;
    return agentId == primaryAgentId ? LyricsVoice.primary : LyricsVoice.opposite;
  }

  final body = root.descendantElements.where((e) => e.localName == 'body').firstOrNull ?? root;
  final paragraphs = body.descendantElements.where((e) => e.localName == 'p');
  if (paragraphs.isEmpty) return LyricsDocument.empty;

  final entries = <({LyricsLine line, int order})>[];
  var order = 0;

  for (final p in paragraphs) {
    final pBegin = _parseTtmlTime(_attr(p, 'begin'));
    final pEnd = _parseTtmlTime(_attr(p, 'end'));
    final pVoice = resolveVoice(_attr(p, 'agent'));
    final bgSpans = <XmlElement>[];
    final parsedMain = _parseContainerWords(p, fallbackEnd: pEnd, collectBgSpans: bgSpans);

    final bgLines = <LyricsLine>[];
    for (final bg in bgSpans) {
      final bgBegin = _parseTtmlTime(_attr(bg, 'begin')) ?? pBegin;
      final bgEnd = _parseTtmlTime(_attr(bg, 'end')) ?? pEnd;
      final bgAgent = _attr(bg, 'agent');
      final bgVoice = bgAgent != null ? resolveVoice(bgAgent) : pVoice;
      final parsedBgRaw = _parseContainerWords(bg, fallbackEnd: bgEnd);
      final parsedBg = parsedBgRaw != null ? _stripOuterParensFromWords(parsedBgRaw) : null;
      if (parsedBg != null) {
        final lineStart = bgBegin ?? parsedBg.words.first.startTime;
        final lineEnd = bgEnd ?? parsedBg.words.last.endTime;
        bgLines.add(
          LyricsLine(
            startTime: lineStart,
            endTime: lineEnd != null && lineEnd > lineStart ? lineEnd : null,
            text: parsedBg.text,
            words: parsedBg.words,
            voice: bgVoice,
            isBackground: true,
          ),
        );
      } else {
        final rawText = _extractPlainText(bg);
        final text = _isWrappedInParens(rawText)
            ? rawText.substring(1, rawText.length - 1).trim()
            : rawText;
        if (text.isNotEmpty && bgBegin != null) {
          bgLines.add(
            LyricsLine(
              startTime: bgBegin,
              endTime: bgEnd != null && bgEnd > bgBegin ? bgEnd : null,
              text: text,
              voice: bgVoice,
              isBackground: true,
            ),
          );
        }
      }
    }

    final nestedBg = bgLines.isEmpty
        ? const <LyricsLine>[]
        : List<LyricsLine>.unmodifiable(bgLines);
    if (parsedMain != null) {
      final lineStart = pBegin ?? parsedMain.words.first.startTime;
      final lineEnd = pEnd ?? parsedMain.words.last.endTime;
      entries.add((
        line: LyricsLine(
          startTime: lineStart,
          endTime: lineEnd != null && lineEnd > lineStart ? lineEnd : null,
          text: parsedMain.text,
          words: parsedMain.words,
          voice: pVoice,
          backgroundLines: nestedBg,
        ),
        order: order++,
      ));
    } else {
      final text = _extractPlainText(p, skipBg: true);
      if (text.isNotEmpty) {
        entries.add((
          line: LyricsLine(
            startTime: pBegin,
            endTime: pBegin != null && pEnd != null && pEnd > pBegin ? pEnd : null,
            text: text,
            voice: pVoice,
            backgroundLines: nestedBg,
          ),
          order: order++,
        ));
      } else {
        for (final bgLine in bgLines) {
          entries.add((line: bgLine, order: order++));
        }
      }
    }
  }

  if (entries.isEmpty) return LyricsDocument.empty;

  final hasAnyTimed = entries.any((e) => e.line.startTime != null);
  if (hasAnyTimed) {
    entries.sort((a, b) {
      final aStart = a.line.startTime;
      final bStart = b.line.startTime;
      if (aStart == null && bStart == null) return a.order.compareTo(b.order);
      if (aStart == null) return 1;
      if (bStart == null) return -1;
      final cmp = aStart.compareTo(bStart);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });
  }

  final lines = [for (final e in entries) e.line];
  var hasWordTiming = false;
  var hasLineTiming = false;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.hasWordTiming || line.backgroundLines.any((b) => b.hasWordTiming)) {
      hasWordTiming = true;
    }
    final start = line.startTime;
    if (start == null) continue;
    hasLineTiming = true;

    if (line.endTime == null) {
      for (var j = i + 1; j < lines.length; j++) {
        final nextStart = lines[j].startTime;
        if (nextStart == null) break;
        if (nextStart > start) {
          var words = line.words;
          if (line.hasWordTiming &&
              words.last.endTime == null &&
              nextStart > words.last.startTime) {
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
  }

  final syncType = hasWordTiming
      ? LyricsSyncType.word
      : hasLineTiming
      ? LyricsSyncType.line
      : LyricsSyncType.none;

  return LyricsDocument(
    lines: List<LyricsLine>.unmodifiable(lines),
    syncType: syncType,
    source: source,
  );
}

// ====== Word & Time Parsing ====================================================================

const String _closingPunctuation = ')],.!?';

({List<LyricsWord> words, String text})? _parseContainerWords(
  XmlElement container, {
  Duration? fallbackEnd,
  List<XmlElement>? collectBgSpans,
}) {
  final rawWords = <({Duration start, Duration? end, String text})>[];
  var pendingSpace = false;
  var leadingPrefix = '';

  for (final child in container.children) {
    if (child is XmlText) {
      final trimmed = child.value.trim();
      if (rawWords.isEmpty) {
        if (trimmed.isNotEmpty) {
          leadingPrefix = leadingPrefix.isEmpty ? child.value.trimLeft() : '$leadingPrefix$trimmed';
        }
      } else {
        if (trimmed.isNotEmpty) {
          final startsWithClosing = _closingPunctuation.contains(trimmed[0]);
          final prev = rawWords.last;
          final spacer = pendingSpace && !prev.text.endsWith(' ') && !startsWithClosing ? ' ' : '';
          rawWords[rawWords.length - 1] = (
            start: prev.start,
            end: prev.end,
            text: '${prev.text}$spacer$trimmed',
          );
          pendingSpace = child.value != child.value.trimRight();
        } else if (child.value.contains(_xmlWhitespaceRegex)) {
          pendingSpace = true;
        }
      }
      continue;
    }
    if (child is! XmlElement) continue;
    if (child.localName != 'span') continue;

    final role = _attr(child, 'role');
    if (role == 'x-translation' || role == 'x-roman') continue;
    if (role == 'x-bg') {
      collectBgSpans?.add(child);
      continue;
    }

    final begin = _parseTtmlTime(_attr(child, 'begin'));
    if (begin == null) continue;
    final end = _parseTtmlTime(_attr(child, 'end'));
    final spanText = _extractPlainText(child, collapseWhitespace: false);
    if (spanText.isEmpty) continue;

    if (pendingSpace &&
        rawWords.isNotEmpty &&
        !rawWords.last.text.endsWith(' ') &&
        !spanText.startsWith(' ')) {
      final prev = rawWords.last;
      rawWords[rawWords.length - 1] = (start: prev.start, end: prev.end, text: '${prev.text} ');
    }
    pendingSpace = false;

    final normalized = spanText.replaceAll(_xmlWhitespaceRegex, ' ');
    if (rawWords.isEmpty && leadingPrefix.isNotEmpty) {
      rawWords.add((start: begin, end: end, text: '$leadingPrefix$normalized'));
      leadingPrefix = '';
    } else {
      rawWords.add((start: begin, end: end, text: normalized));
    }
  }

  if (rawWords.isEmpty) return null;

  while (rawWords.isNotEmpty && rawWords.first.text.trim().isEmpty) {
    rawWords.removeAt(0);
  }
  while (rawWords.isNotEmpty && rawWords.last.text.trim().isEmpty) {
    rawWords.removeLast();
  }
  if (rawWords.isEmpty) return null;

  final first = rawWords.first;
  rawWords[0] = (start: first.start, end: first.end, text: first.text.trimLeft());
  final last = rawWords.last;
  rawWords[rawWords.length - 1] = (start: last.start, end: last.end, text: last.text.trimRight());

  final words = <LyricsWord>[];
  for (var i = 0; i < rawWords.length; i++) {
    final w = rawWords[i];
    final nextStart = i + 1 < rawWords.length ? rawWords[i + 1].start : fallbackEnd;
    final end = w.end ?? nextStart;
    words.add(
      LyricsWord(
        startTime: w.start,
        endTime: end != null && end > w.start ? end : null,
        text: w.text,
      ),
    );
  }

  return (words: List<LyricsWord>.unmodifiable(words), text: words.map((w) => w.text).join());
}

bool _isWrappedInParens(String text) {
  if (text.length < 2) return false;
  final (open, close) = switch (text[0]) {
    '(' => ('(', ')'),
    '（' => ('（', '）'),
    _ => ('', ''),
  };
  if (open.isEmpty || !text.endsWith(close)) return false;
  var depth = 0;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (ch == open) {
      depth++;
    } else if (ch == close) {
      depth--;
      if (depth == 0 && i < text.length - 1) return false;
    }
  }
  return depth == 0;
}

({List<LyricsWord> words, String text})? _stripOuterParensFromWords(
  ({List<LyricsWord> words, String text}) parsed,
) {
  if (!_isWrappedInParens(parsed.text)) return parsed;

  final words = [...parsed.words];
  if (words.isEmpty) return null;

  final first = words.first;
  words[0] = first.copyWith(text: first.text.substring(1));

  final last = words.last;
  words[words.length - 1] = last.copyWith(text: last.text.substring(0, last.text.length - 1));

  while (words.isNotEmpty && words.first.text.trim().isEmpty) {
    words.removeAt(0);
  }
  while (words.isNotEmpty && words.last.text.trim().isEmpty) {
    words.removeLast();
  }
  if (words.isEmpty) return null;

  final trimmedFirst = words.first;
  words[0] = trimmedFirst.copyWith(text: trimmedFirst.text.trimLeft());
  final trimmedLast = words.last;
  words[words.length - 1] = trimmedLast.copyWith(text: trimmedLast.text.trimRight());

  return (words: List<LyricsWord>.unmodifiable(words), text: words.map((w) => w.text).join());
}

String _extractPlainText(
  XmlElement element, {
  bool skipBg = false,
  bool collapseWhitespace = true,
}) {
  final buffer = StringBuffer();
  void visit(XmlNode node) {
    if (node is XmlText) {
      buffer.write(node.value);
      return;
    }
    if (node is! XmlElement) return;
    final local = node.localName;
    if (local == 'br') {
      buffer.write(' ');
      return;
    }
    if (local == 'span') {
      final role = _attr(node, 'role');
      if (role == 'x-translation' || role == 'x-roman') return;
      if (skipBg && role == 'x-bg') return;
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in element.children) {
    visit(child);
  }

  final raw = buffer.toString();
  return collapseWhitespace ? raw.replaceAll(_xmlWhitespaceRegex, ' ').trim() : raw;
}

Duration? _parseTtmlTime(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final unitMatch = _ttmlUnitTimeRegex.firstMatch(trimmed);
  if (unitMatch != null) {
    final value = double.tryParse(unitMatch.group(1)!);
    if (value == null) return null;
    final micros = unitMatch.group(2) == 's' ? (value * 1000000).round() : (value * 1000).round();
    return Duration(microseconds: micros);
  }

  final parts = trimmed.split(':');
  if (parts.isEmpty || parts.length > 3) return null;

  final secParts = parts.last.split('.');
  final seconds = int.tryParse(secParts[0]);
  if (seconds == null) return null;
  var millis = 0;
  if (secParts.length > 1 && secParts[1].isNotEmpty) {
    final frac = secParts[1].length >= 3
        ? secParts[1].substring(0, 3)
        : secParts[1].padRight(3, '0');
    final parsedMillis = int.tryParse(frac);
    if (parsedMillis == null) return null;
    millis = parsedMillis;
  }

  final hours = parts.length == 3 ? int.tryParse(parts[0]) : 0;
  final minutes = parts.length >= 2 ? int.tryParse(parts[parts.length - 2]) : 0;
  if (hours == null || minutes == null) return null;

  return Duration(hours: hours, minutes: minutes, seconds: seconds, milliseconds: millis);
}

String? _attr(XmlElement element, String localName) {
  for (final attr in element.attributes) {
    if (attr.localName == localName) return attr.value;
  }
  return null;
}
