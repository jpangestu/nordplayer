/// Desktop context menu system built on [AdaptiveSurface] and Flutter's root [Overlay].
///
/// Three ways to open a menu:
/// - [ContextMenuAnchor]: anchored to a button or trigger widget (e.g. a title bar `⋯` menu).
/// - [ContextMenuRegion]: right-click wrapper for list rows, cards, or canvas nodes.
/// - [showContextMenu] / [showAnchoredContextMenu]: imperative entry points returning a
///   [ContextMenuHandle] (and [dismissContextMenu] to dismiss the active menu globally).
library;

export 'context_menu_entry.dart';
export 'context_menu_overlay.dart'
    show
        ContextMenuEntriesBuilder,
        ContextMenuHandle,
        dismissContextMenu,
        showAnchoredContextMenu,
        showContextMenu;
export 'context_menu_trigger.dart';
