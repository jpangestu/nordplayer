import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/shared/context_menu/context_menu_entry.dart';
import 'package:nordplayer/ui/shared/context_menu/context_menu_overlay.dart';

/// Trigger widget that anchors a context menu to a button or custom widget (e.g. a title bar
/// overflow `⋯` button or toolbar dropdown).
///
/// Shares a [TapRegion] group with the open menu so clicking the trigger while open cleanly
/// toggles it closed, and exposes `isOpen` to [anchorBuilder] for active-state styling.
/// Provide exactly one of [anchorBuilder] or [child].
class const ContextMenuAnchor({
  super.key,

  /// Lazily builds the entries displayed when the menu opens (and re-evaluated in place for
  /// `closeOnSelect: false` toggle items).
  required final ContextMenuEntriesBuilder entriesBuilder,

  /// Builder for interactive triggers that handle their own taps and/or style themselves based
  /// on `isOpen`. Mutually exclusive with [child].
  final Widget Function(BuildContext context, bool isOpen, VoidCallback toggle)? anchorBuilder,

  /// Static trigger child; tapping it toggles the menu. Mutually exclusive with [anchorBuilder].
  final Widget? child,

  /// Preferred horizontal alignment of the menu relative to this anchor.
  final ContextMenuAlignment preferredAlignment = .start,

  /// Offset between the anchor edge and the menu panel.
  final Offset offset = const Offset(0, 4),

  /// Whether triggering this anchor is currently enabled.
  final bool enabled = true,

  /// Called immediately after the menu opens.
  final VoidCallback? onOpened,

  /// Called when the menu begins closing.
  final VoidCallback? onClosed,
}) extends StatefulWidget {
  this
    : assert(
        (anchorBuilder == null) != (child == null),
        'ContextMenuAnchor requires exactly one of anchorBuilder or child.',
      );

  @override
  State<ContextMenuAnchor> createState() => _ContextMenuAnchorState();
}

class _ContextMenuAnchorState extends State<ContextMenuAnchor> {
  final GlobalKey _anchorKey = GlobalKey(debugLabel: 'context_menu_anchor');
  final Object _tapRegionGroupId = Object();

  ContextMenuHandle? _handle;

  bool get _isOpen => _handle?.isOpen ?? false;

  @override
  void didUpdateWidget(ContextMenuAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isOpen) {
      _handle?.dismiss(restoreFocus: false);
    }
  }

  @override
  void dispose() {
    final handle = _handle;
    _handle = null;
    handle?.dismiss(restoreFocus: false);
    super.dispose();
  }

  void _toggle() {
    if (!widget.enabled) return;
    if (_isOpen) {
      _handle?.dismiss(restoreFocus: true);
      return;
    }
    _open();
  }

  void _open() {
    final anchorBox = _anchorKey.currentContext?.findRenderObject();
    if (anchorBox is! RenderBox || !anchorBox.attached || !anchorBox.hasSize) return;

    final anchorRect = anchorBox.localToGlobal(Offset.zero) & anchorBox.size;

    late final ContextMenuHandle handle;
    handle = showAnchoredContextMenu(
      context: context,
      anchorRect: anchorRect,
      entriesBuilder: widget.entriesBuilder,
      preferredAlignment: widget.preferredAlignment,
      offset: widget.offset,
      tapRegionGroupId: _tapRegionGroupId,
      onClosed: () {
        if (mounted && _handle == handle) {
          setState(() => _handle = null);
        }
        widget.onClosed?.call();
      },
    );

    if (handle.isOpen) {
      setState(() => _handle = handle);
      widget.onOpened?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final trigger = widget.anchorBuilder != null
        ? widget.anchorBuilder!(context, _isOpen, _toggle)
        : MouseRegion(
            cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              behavior: .opaque,
              onTap: widget.enabled ? _toggle : null,
              child: widget.child!,
            ),
          );

    return TapRegion(key: _anchorKey, groupId: _tapRegionGroupId, child: trigger);
  }
}

/// Lightweight right-click context menu wrapper for any widget (e.g. tracks, albums, playlists,
/// or canvas nodes).
///
/// Allocates no overlay or animation resources until a right-click actually occurs, making it safe
/// to use inside large scrolling lists.
class const ContextMenuRegion({
  super.key,

  /// Lazily builds the menu entries when the user right-clicks [child].
  required final ContextMenuEntriesBuilder entriesBuilder,

  /// The widget subtree that responds to right-clicks.
  required final Widget child,

  /// Whether right-click handling is enabled.
  final bool enabled = true,

  /// Hit test behavior for the underlying [GestureDetector].
  final HitTestBehavior behavior = .translucent,

  /// Preferred horizontal alignment relative to the cursor position.
  final ContextMenuAlignment preferredAlignment = .start,

  /// Optional offset from the pointer position.
  final Offset offset = Offset.zero,

  /// Called immediately after the menu opens.
  final VoidCallback? onOpened,

  /// Called when the menu begins closing.
  final VoidCallback? onClosed,
}) extends StatelessWidget {
  void _openAt(BuildContext context, Offset globalPosition) {
    final handle = showContextMenu(
      context: context,
      position: globalPosition,
      entriesBuilder: entriesBuilder,
      preferredAlignment: preferredAlignment,
      offset: offset,
      onClosed: onClosed,
    );
    if (handle.isOpen) {
      onOpened?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    return GestureDetector(
      behavior: behavior,
      onSecondaryTapUp: (details) => _openAt(context, details.globalPosition),
      child: child,
    );
  }
}
