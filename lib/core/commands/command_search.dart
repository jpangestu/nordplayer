import 'package:nordplayer/core/commands/command_models.dart';

const int _baseMatchScore = 10;
const int _wordBoundaryBonus = 20;
const int _firstCharBonus = 30;
const int _keywordScorePenalty = 50;

/// A scored command match returned by [filterAndRankCommands].
final class const CommandSearchResult({
  required final PaletteCommand command,
  required final int score,
  required final List<int> matchedIndices,
});

/// Filters and ranks [commands] against [query], prioritizing [recentCommandIds].
///
/// When [query] is blank, recently used commands appear first in recency order followed by the
/// remaining commands in declaration order. When non-blank, matches whitespace-separated tokens
/// case-insensitively against [PaletteCommand.fullLabel] (highlighting matched character indices)
/// and falls back to [PaletteCommand.keywords].
List<CommandSearchResult> filterAndRankCommands(
  List<PaletteCommand> commands,
  String query, {
  List<String> recentCommandIds = const [],
}) {
  final trimmed = query.trim();
  final recentIndex = <String, int>{
    for (var i = 0; i < recentCommandIds.length; i++) recentCommandIds[i]: i,
  };

  if (trimmed.isEmpty) {
    final results = [
      for (var i = 0; i < commands.length; i++)
        (
          order: i,
          recentRank: recentIndex[commands[i].id],
          result: CommandSearchResult(command: commands[i], score: 0, matchedIndices: const []),
        ),
    ];

    results.sort((a, b) {
      final ra = a.recentRank;
      final rb = b.recentRank;
      if (ra != null && rb != null) return ra.compareTo(rb);
      if (ra != null) return -1;
      if (rb != null) return 1;
      return a.order.compareTo(b.order);
    });

    return [for (final item in results) item.result];
  }

  final tokens = trimmed.toLowerCase().split(RegExp(r'\s+'));
  final matches = <({int order, CommandSearchResult result})>[];

  for (var i = 0; i < commands.length; i++) {
    final command = commands[i];
    final mruIdx = recentIndex[command.id];
    final mruBonus = mruIdx != null ? (recentCommandIds.length - mruIdx) : 0;

    final labelMatch = _matchTokens(command.fullLabel, tokens);
    if (labelMatch != null) {
      matches.add((
        order: i,
        result: CommandSearchResult(
          command: command,
          score: labelMatch.score + mruBonus,
          matchedIndices: labelMatch.indices,
        ),
      ));
      continue;
    }

    if (command.keywords.isNotEmpty) {
      final keywordText = '${command.fullLabel} ${command.keywords.join(' ')}';
      final keywordMatch = _matchTokens(keywordText, tokens);
      if (keywordMatch != null) {
        matches.add((
          order: i,
          result: CommandSearchResult(
            command: command,
            // Keep label matches clearly above keyword-only matches.
            score: (keywordMatch.score ~/ 2) - _keywordScorePenalty + mruBonus,
            matchedIndices: const [],
          ),
        ));
      }
    }
  }

  matches.sort((a, b) {
    final scoreCmp = b.result.score.compareTo(a.result.score);
    return scoreCmp != 0 ? scoreCmp : a.order.compareTo(b.order);
  });

  return [for (final m in matches) m.result];
}

bool _isWordBoundary(String text, int index) {
  if (index == 0) return true;
  final prev = text.codeUnitAt(index - 1);
  return prev == 0x20 || // ' '
      prev == 0x3A || // ':'
      prev == 0x2F || // '/'
      prev == 0x2D || // '-'
      prev == 0x5F || // '_'
      prev == 0x28; // '('
}

({int score, List<int> indices})? _matchTokens(String target, List<String> tokens) {
  final targetLower = target.toLowerCase();
  final matchedIndices = <int>{};
  var totalScore = 0;

  for (final token in tokens) {
    final matchStart = _findBestTokenMatch(target, targetLower, token);
    if (matchStart == null) return null;

    totalScore += _baseMatchScore * token.length - matchStart;
    if (matchStart == 0) totalScore += _firstCharBonus;
    if (_isWordBoundary(target, matchStart)) totalScore += _wordBoundaryBonus;

    for (var i = 0; i < token.length; i++) {
      matchedIndices.add(matchStart + i);
    }
  }

  final indices = matchedIndices.toList()..sort();
  return (score: totalScore, indices: indices);
}

int? _findBestTokenMatch(String target, String targetLower, String token) {
  int? firstFallback;
  var start = 0;
  while (true) {
    final idx = targetLower.indexOf(token, start);
    if (idx == -1) return firstFallback;
    if (_isWordBoundary(target, idx)) return idx;
    firstFallback ??= idx;
    start = idx + 1;
  }
}
