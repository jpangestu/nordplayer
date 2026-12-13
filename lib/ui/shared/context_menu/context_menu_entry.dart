import 'package:material_ui/material_ui.dart';

/// Preferred horizontal alignment of an anchored context menu relative to its trigger.
enum ContextMenuAlignment {
  /// Aligns the leading edge of the menu with the anchor's leading edge,
  /// flipping to [end] if crowded and clamping within viewport bounds.
  start,

  /// Centers the menu horizontally relative to the anchor, clamping within viewport bounds.
  center,

  /// Aligns the trailing edge of the menu with the anchor's trailing edge,
  /// flipping to [start] if crowded and clamping within viewport bounds.
  end,
}

/// Base type for declarative entries rendered inside a context menu.
sealed class const ContextMenuEntry() {
  /// Whether this entry can be hovered, highlighted via keyboard, and activated.
  bool get isInteractive => false;
}

/// A standard interactive action item inside a context menu.
class const ContextMenuItem({
  /// Primary text label for the menu item.
  required final String label,

  /// Optional leading icon rendered in the item's icon column.
  final IconData? icon,

  /// Optional keyboard shortcut hint displayed on the trailing edge (e.g. `'Ctrl+,'`).
  final String? shortcut,

  /// Callback invoked when the user activates this item.
  /// When `null`, the item is rendered as disabled.
  final VoidCallback? onSelected,

  /// Whether this item can be hovered, focused via keyboard, and activated.
  final bool enabled = true,

  /// Highlights the item with error styling for destructive actions (e.g. Delete, Remove).
  final bool destructive = false,

  /// Optional toggle state for checkable menu items.
  ///
  /// - `null`: regular non-checkable action item.
  /// - `true`: displays a checkmark indicator — in the leading icon column when [icon] is `null`,
  ///   or on the trailing edge when combined with [icon].
  /// - `false`: reserves the leading icon column when [icon] is `null`, without showing a mark.
  final bool? checked,

  /// Whether activating this item automatically dismisses the context menu.
  /// Set to `false` for quick-toggle items that should keep the menu open.
  final bool closeOnSelect = true,
}) extends ContextMenuEntry {
  @override
  bool get isInteractive => enabled && onSelected != null;
}

/// A menu row that opens a nested cascading submenu on hover, click, or arrow-right (arrow-left
/// in RTL layouts).
class const ContextMenuSubmenu({
  /// Primary text label for the submenu trigger row.
  required final String label,

  /// Optional leading icon rendered in the item's icon column.
  final IconData? icon,

  /// Whether the submenu can be opened.
  final bool enabled = true,

  /// Child entries displayed inside the submenu panel.
  required final List<ContextMenuEntry> entries,
}) extends ContextMenuEntry {
  @override
  bool get isInteractive => enabled && entries.isNotEmpty;
}

/// A subtle horizontal hairline separator between groups of menu entries.
class const ContextMenuDivider() extends ContextMenuEntry;

/// A non-interactive section heading used to label a group of menu entries.
class const ContextMenuHeader({required final String label}) extends ContextMenuEntry;

/// An escape hatch for embedding a custom widget row inside a context menu.
///
/// Custom rows are skipped by arrow-key menu navigation; invoke `closeMenu()` inside [builder]
/// when an interaction should dismiss the active menu.
class const ContextMenuCustom({
  required final Widget Function(BuildContext context, VoidCallback closeMenu) builder,
}) extends ContextMenuEntry;
