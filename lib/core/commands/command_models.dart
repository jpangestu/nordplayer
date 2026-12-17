import 'dart:async';

import 'package:material_ui/material_ui.dart' show VoidCallback;

/// Describes what happens when a [PaletteCommand] is executed.
sealed class const CommandExecution();

/// Runs [onRun] immediately when selected.
final class const CommandAction({
  required final FutureOr<void> Function() onRun,
  final bool closeOnRun = true,
}) extends CommandExecution;

/// Pushes a nested list of [PaletteCommand] items into the command palette.
final class const CommandSubmenu({
  final bool searchable = false,
  final String placeholder = 'Filter…',
  required final List<PaletteCommand> Function() itemsBuilder,
  final VoidCallback Function()? beginPreview,
}) extends CommandExecution;

/// Pushes a numeric value prompt with preset choices and freeform input validation.
final class const CommandNumberInput({
  required final String placeholder,
  required final double min,
  required final double max,
  required final double currentValue,
  final String unit = '',
  required final List<double> presets,
  required final void Function(double value) onSubmit,
  final VoidCallback Function()? beginPreview,
  final void Function(double value)? onPreview,
}) extends CommandExecution;

/// An entry displayed in the command palette or a nested submenu.
final class const PaletteCommand({
  required final String id,
  required final String category,
  required final String title,
  final String? currentValue,
  final bool isSelected = false,
  final String? shortcutLabel,
  final List<String> keywords = const [],
  final VoidCallback? onPreview,
  required final CommandExecution execution,
}) {
  /// Display label formatted as `Category: Title`, or `Title` when [category] is empty.
  String get fullLabel => category.isEmpty ? title : '$category: $title';
}
