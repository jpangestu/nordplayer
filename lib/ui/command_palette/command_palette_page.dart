import 'package:material_ui/material_ui.dart' show VoidCallback;
import 'package:nordplayer/core/commands/commands.dart';

const String rootPalettePlaceholder = 'Type a command or search…';

/// Nested page pushed into [CommandPalette] when drilling into a command.
sealed class CommandPalettePage {
  CommandPalettePage({required this.breadcrumb, this.revert});

  final String breadcrumb;
  VoidCallback? revert;

  String get placeholder;
  bool get hasSearchInput;
  VoidCallback Function()? get beginPreview;
}

/// Nested picker pushed by a [CommandSubmenu].
final class SubmenuPalettePage extends CommandPalettePage {
  SubmenuPalettePage({required this.submenu, required super.breadcrumb, super.revert});

  final CommandSubmenu submenu;
  String? committedId;

  @override
  String get placeholder => submenu.placeholder;

  @override
  bool get hasSearchInput => submenu.searchable;

  @override
  VoidCallback Function()? get beginPreview => submenu.beginPreview;
}

/// Numeric entry prompt with presets pushed by a [CommandNumberInput].
final class NumberInputPalettePage extends CommandPalettePage {
  NumberInputPalettePage({
    required this.input,
    required super.breadcrumb,
    required this.committedValue,
    super.revert,
  });

  final CommandNumberInput input;
  double committedValue;

  @override
  String get placeholder => input.placeholder;

  @override
  bool get hasSearchInput => true;

  @override
  VoidCallback Function()? get beginPreview => input.beginPreview;
}

/// Resolves the visible results and optional validation message for [page] given [query].
({List<CommandSearchResult> results, String? validationMessage}) resolvePalettePageItems({
  required CommandPalettePage? page,
  required List<PaletteCommand> rootCommands,
  required List<String> recentIds,
  required String query,
}) {
  return switch (page) {
    null => (
      results: filterAndRankCommands(rootCommands, query, recentCommandIds: recentIds),
      validationMessage: null,
    ),
    SubmenuPalettePage(:final submenu) => (
      results: filterAndRankCommands(submenu.itemsBuilder(), submenu.searchable ? query : ''),
      validationMessage: null,
    ),
    final NumberInputPalettePage numberPage => _resolveNumberInputItems(numberPage, query),
  };
}

({List<CommandSearchResult> results, String? validationMessage}) _resolveNumberInputItems(
  NumberInputPalettePage page,
  String query,
) {
  final input = page.input;
  final trimmed = query.trim();
  final presetCommands = [
    for (final preset in input.presets)
      PaletteCommand(
        id: 'preset.$preset',
        category: '',
        title: '${formatPaletteNumber(preset)}${input.unit}',
        isSelected: (preset - page.committedValue).abs() < 0.01,
        onPreview: input.onPreview != null ? () => input.onPreview!(preset) : null,
        execution: CommandAction(
          onRun: () {
            input.onSubmit(preset);
            page.committedValue = preset;
          },
        ),
      ),
  ];

  if (trimmed.isEmpty) {
    return (
      results: [
        for (final cmd in presetCommands)
          CommandSearchResult(command: cmd, score: 0, matchedIndices: const []),
      ],
      validationMessage: null,
    );
  }

  final parsed = double.tryParse(trimmed);
  if (parsed == null || parsed < input.min || parsed > input.max) {
    return (
      results: filterAndRankCommands(presetCommands, trimmed),
      validationMessage:
          'Enter a number between ${formatPaletteNumber(input.min)} and '
          '${formatPaletteNumber(input.max)}${input.unit}',
    );
  }

  final customCommand = PaletteCommand(
    id: 'custom.$parsed',
    category: '',
    title: 'Set to ${formatPaletteNumber(parsed)}${input.unit}',
    onPreview: input.onPreview != null ? () => input.onPreview!(parsed) : null,
    execution: CommandAction(
      onRun: () {
        input.onSubmit(parsed);
        page.committedValue = parsed;
      },
    ),
  );
  final filteredPresets = filterAndRankCommands(presetCommands, trimmed);
  return (
    results: [
      CommandSearchResult(command: customCommand, score: 1000, matchedIndices: const []),
      ...filteredPresets,
    ],
    validationMessage: null,
  );
}
