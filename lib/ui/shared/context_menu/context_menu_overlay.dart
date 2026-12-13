import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/shared/context_menu/context_menu_entry.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

/// Builder signature that lazily constructs the entries for a context menu.
typedef ContextMenuEntriesBuilder = List<ContextMenuEntry> Function(BuildContext context);

/// Handle returned when opening a context menu, allowing callers to inspect or dismiss it.
class ContextMenuHandle {
  ContextMenuHandle._({
    required OverlayEntry this._overlayEntry,
    required GlobalKey<_ContextMenuOverlayHostState> this._hostKey,
    required this._onClosed,
  }) : _isOpen = true;

  ContextMenuHandle._empty()
    : _overlayEntry = null,
      _hostKey = null,
      _onClosed = null,
      _isOpen = false,
      _entryRemoved = true {
    _closedCompleter.complete();
  }

  final OverlayEntry? _overlayEntry;
  final GlobalKey<_ContextMenuOverlayHostState>? _hostKey;
  final VoidCallback? _onClosed;
  final Completer<void> _closedCompleter = Completer<void>();

  bool _isOpen;
  bool _entryRemoved = false;

  /// Whether this context menu is currently open (returns `false` once dismissal begins).
  bool get isOpen => _isOpen;

  /// Completes when this context menu begins closing.
  Future<void> get closed => _closedCompleter.future;

  /// Dismisses this context menu if it is still open.
  void dismiss({bool restoreFocus = true}) =>
      _dismissInternal(restoreFocus: restoreFocus, immediate: false);

  void _dismissInternal({required bool restoreFocus, required bool immediate}) {
    final isTreeLocked =
        WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks;

    if (!_isOpen) {
      if (immediate) {
        if (isTreeLocked) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _removeEntry());
        } else {
          _removeEntry();
        }
      }
      return;
    }

    _isOpen = false;
    if (_activeHandle == this) {
      _activeHandle = null;
    }
    if (!_closedCompleter.isCompleted) {
      _closedCompleter.complete();
    }
    _onClosed?.call();

    if (isTreeLocked) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _finishDismiss(restoreFocus: restoreFocus, immediate: immediate),
      );
      return;
    }

    _finishDismiss(restoreFocus: restoreFocus, immediate: immediate);
  }

  void _finishDismiss({required bool restoreFocus, required bool immediate}) {
    final host = _hostKey?.currentState;
    if (immediate || host == null || !host.mounted) {
      _removeEntry();
      return;
    }
    host.beginClose(restoreFocus: restoreFocus, onFinished: _removeEntry);
  }

  void _markDisposed() {
    _entryRemoved = true;
    if (!_isOpen) return;
    _isOpen = false;
    if (_activeHandle == this) {
      _activeHandle = null;
    }
    if (!_closedCompleter.isCompleted) {
      _closedCompleter.complete();
    }
  }

  void _removeEntry() {
    if (_entryRemoved) return;
    _entryRemoved = true;
    final entry = _overlayEntry;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }
}

ContextMenuHandle? _activeHandle;

/// Dismisses any currently open context menu, if one exists.
void dismissContextMenu({bool restoreFocus = true}) {
  _activeHandle?.dismiss(restoreFocus: restoreFocus);
}

/// Opens a context menu at a global pointer [position] (e.g. from right-click / `onSecondaryTapUp`).
///
/// Automatically dismisses any previously open context menu so switching targets works in a single
/// click. Pass [entriesBuilder] instead of [entries] when using `closeOnSelect: false` toggle items
/// so the menu rebuilds in place.
ContextMenuHandle showContextMenu({
  required BuildContext context,
  required Offset position,
  List<ContextMenuEntry>? entries,
  ContextMenuEntriesBuilder? entriesBuilder,
  ContextMenuAlignment preferredAlignment = .start,
  Offset offset = Offset.zero,
  VoidCallback? onClosed,
}) => _openMenu(
  context: context,
  globalAnchorRect: position & Size.zero,
  entries: entries,
  entriesBuilder: entriesBuilder,
  preferredAlignment: preferredAlignment,
  offset: offset,
  tapRegionGroupId: null,
  onClosed: onClosed,
);

/// Opens a context menu anchored to a widget's [anchorRect] in global coordinates (e.g. a toolbar
/// or title bar button).
///
/// Pass a shared [tapRegionGroupId] matching the trigger's [TapRegion] so tapping the trigger while
/// open toggles cleanly instead of dismissing and immediately reopening.
ContextMenuHandle showAnchoredContextMenu({
  required BuildContext context,
  required Rect anchorRect,
  List<ContextMenuEntry>? entries,
  ContextMenuEntriesBuilder? entriesBuilder,
  ContextMenuAlignment preferredAlignment = .start,
  Offset offset = const Offset(0, 4),
  Object? tapRegionGroupId,
  VoidCallback? onClosed,
}) => _openMenu(
  context: context,
  globalAnchorRect: anchorRect,
  entries: entries,
  entriesBuilder: entriesBuilder,
  preferredAlignment: preferredAlignment,
  offset: offset,
  tapRegionGroupId: tapRegionGroupId,
  onClosed: onClosed,
);

ContextMenuHandle _openMenu({
  required BuildContext context,
  required Rect globalAnchorRect,
  required List<ContextMenuEntry>? entries,
  required ContextMenuEntriesBuilder? entriesBuilder,
  required ContextMenuAlignment preferredAlignment,
  required Offset offset,
  required Object? tapRegionGroupId,
  required VoidCallback? onClosed,
}) {
  assert(
    (entries == null) != (entriesBuilder == null),
    'Provide exactly one of entries or entriesBuilder.',
  );

  final initialEntries = entries ?? entriesBuilder!(context);
  if (initialEntries.isEmpty) {
    return ContextMenuHandle._empty();
  }

  // Immediately clear any existing menu (including one animating out) before opening the next.
  _activeHandle?._dismissInternal(restoreFocus: false, immediate: true);

  final overlay = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  final localRect = overlayBox != null && overlayBox.attached
      ? Rect.fromPoints(
          overlayBox.globalToLocal(globalAnchorRect.topLeft),
          overlayBox.globalToLocal(globalAnchorRect.bottomRight),
        )
      : globalAnchorRect;

  final capturedTheme = Theme.of(context);
  final capturedDirection = Directionality.of(context);
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final scrollPosition = Scrollable.maybeOf(context)?.position;
  final previousFocus = FocusManager.instance.primaryFocus;
  final groupId = tapRegionGroupId ?? Object();
  final hostKey = GlobalKey<_ContextMenuOverlayHostState>(debugLabel: 'context_menu_host');

  late final ContextMenuHandle handle;
  final overlayEntry = OverlayEntry(
    builder: (_) => Theme(
      data: capturedTheme,
      child: Directionality(
        textDirection: capturedDirection,
        child: _ContextMenuOverlayHost(
          key: hostKey,
          handle: handle,
          sourceContext: context,
          anchorRect: localRect,
          initialEntries: initialEntries,
          entriesBuilder: entriesBuilder,
          preferredAlignment: preferredAlignment,
          offset: offset,
          disableAnimation: disableAnimations,
          tapRegionGroupId: groupId,
          previousFocusNode: previousFocus,
          scrollPosition: scrollPosition,
        ),
      ),
    ),
  );

  handle = ContextMenuHandle._(overlayEntry: overlayEntry, hostKey: hostKey, onClosed: onClosed);
  _activeHandle = handle;
  overlay.insert(overlayEntry);

  return handle;
}

// ====== Overlay Host =============================================================================

class const _ContextMenuOverlayHost({
  super.key,
  required final ContextMenuHandle handle,
  required final BuildContext sourceContext,
  required final Rect anchorRect,
  required final List<ContextMenuEntry> initialEntries,
  required final ContextMenuEntriesBuilder? entriesBuilder,
  required final ContextMenuAlignment preferredAlignment,
  required final Offset offset,
  required final bool disableAnimation,
  required final Object tapRegionGroupId,
  required final FocusNode? previousFocusNode,
  required final ScrollPosition? scrollPosition,
}) extends StatefulWidget {
  @override
  State<_ContextMenuOverlayHost> createState() => _ContextMenuOverlayHostState();
}

class _ContextMenuOverlayHostState extends State<_ContextMenuOverlayHost>
    with SingleTickerProviderStateMixin {
  static const Duration _openDuration = Duration(milliseconds: 110);
  static const Duration _closeDuration = Duration(milliseconds: 80);
  static const Duration _submenuOpenDelay = Duration(milliseconds: 110);
  static const Duration _submenuCloseDelay = Duration(milliseconds: 150);

  final FocusScopeNode _focusScopeNode = FocusScopeNode(debugLabel: 'ContextMenuFocusScope');

  late final AnimationController _animationController;
  late final CurvedAnimation _curve;
  late final Animation<double> _scale;
  late final List<_ContextMenuLevel> _levels;

  bool _isClosing = false;
  bool _ignoreHoverUntilPointerMove = false;
  Offset? _lastPointerPosition;
  Size? _lastViewportSize;
  Timer? _submenuOpenTimer;
  Timer? _submenuCloseTimer;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: _openDuration,
      reverseDuration: _closeDuration,
    );
    _curve = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 0.96, end: 1.0).animate(_curve);

    _levels = [
      _ContextMenuLevel(
        entries: widget.initialEntries,
        anchorRect: widget.anchorRect,
        parentPanelRect: null,
        isSubmenu: false,
      ),
    ];

    widget.scrollPosition?.addListener(_onAncestorScrolled);

    if (widget.disableAnimation) {
      _animationController.value = 1.0;
    } else {
      _animationController.forward();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isClosing && _focusScopeNode.context != null && !_focusScopeNode.hasFocus) {
        _focusScopeNode.requestFocus();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final viewportSize = MediaQuery.sizeOf(context);
    if (_lastViewportSize != null && _lastViewportSize != viewportSize && !_isClosing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isClosing) {
          widget.handle.dismiss(restoreFocus: false);
        }
      });
    }
    _lastViewportSize = viewportSize;
  }

  @override
  void dispose() {
    _cancelSubmenuTimers();
    widget.scrollPosition?.removeListener(_onAncestorScrolled);
    widget.handle._markDisposed();
    _focusScopeNode.dispose();
    _curve.dispose();
    _animationController.dispose();
    super.dispose();
  }

  void _onAncestorScrolled() {
    if (!_isClosing) {
      widget.handle.dismiss(restoreFocus: false);
    }
  }

  void _cancelSubmenuTimers() {
    _submenuOpenTimer?.cancel();
    _submenuOpenTimer = null;
    _submenuCloseTimer?.cancel();
    _submenuCloseTimer = null;
  }

  void beginClose({required bool restoreFocus, required VoidCallback onFinished}) {
    if (_isClosing) return;
    _cancelSubmenuTimers();
    setState(() => _isClosing = true);

    if (_focusScopeNode.hasFocus) {
      final previous = widget.previousFocusNode;
      if (restoreFocus &&
          previous != null &&
          previous.canRequestFocus &&
          previous.context != null) {
        previous.requestFocus();
      } else {
        _focusScopeNode.unfocus();
      }
    }

    if (widget.disableAnimation) {
      _animationController.value = 0.0;
      onFinished();
    } else {
      _animationController.reverse().then((_) {
        if (mounted) onFinished();
      });
    }
  }

  // ====== Submenu Management =====================================================================

  Rect? _rectInOverlay(GlobalKey key) {
    final targetObject = key.currentContext?.findRenderObject();
    if (targetObject is! RenderBox || !targetObject.attached || !targetObject.hasSize) {
      return null;
    }
    final overlayObject = Overlay.maybeOf(context, rootOverlay: true)?.context.findRenderObject();
    final overlayBox = overlayObject is RenderBox && overlayObject.attached ? overlayObject : null;
    return targetObject.localToGlobal(Offset.zero, ancestor: overlayBox) & targetObject.size;
  }

  void _openSubmenu(int levelIndex, int itemIndex, {bool highlightFirst = false}) {
    if (levelIndex < 0 || levelIndex >= _levels.length) return;
    final level = _levels[levelIndex];
    if (itemIndex < 0 || itemIndex >= level.entries.length) return;

    final entry = level.entries[itemIndex];
    if (entry is! ContextMenuSubmenu || !entry.isInteractive) return;

    _cancelSubmenuTimers();

    if (level.openSubmenuIndex == itemIndex && _levels.length > levelIndex + 1) {
      if (highlightFirst) {
        final childLevel = _levels[levelIndex + 1];
        setState(() {
          childLevel.highlightedIndex = _findNextInteractive(childLevel.entries, -1, 1);
        });
      }
      return;
    }

    final itemRect = _rectInOverlay(level.itemKeys[itemIndex]);
    final panelRect = _rectInOverlay(level.panelKey);
    if (itemRect == null || panelRect == null) return;

    setState(() {
      _levels.removeRange(levelIndex + 1, _levels.length);
      level.highlightedIndex = itemIndex;
      level.openSubmenuIndex = itemIndex;
      _levels.add(
        _ContextMenuLevel(
          entries: entry.entries,
          anchorRect: itemRect,
          parentPanelRect: panelRect,
          isSubmenu: true,
          highlightedIndex: highlightFirst ? _findNextInteractive(entry.entries, -1, 1) : null,
        ),
      );
    });
  }

  void _closeLevelsAfter(int levelIndex) {
    if (levelIndex + 1 >= _levels.length) return;
    setState(() {
      _levels.removeRange(levelIndex + 1, _levels.length);
      _levels[levelIndex].openSubmenuIndex = null;
    });
  }

  void _scheduleSubmenuOpen(int levelIndex, int itemIndex) {
    _submenuOpenTimer?.cancel();
    _submenuCloseTimer?.cancel();
    _submenuOpenTimer = Timer(_submenuOpenDelay, () {
      if (mounted && !_isClosing) _openSubmenu(levelIndex, itemIndex);
    });
  }

  void _scheduleCloseChildrenOf(int levelIndex) {
    if (levelIndex + 1 >= _levels.length) return;
    _submenuCloseTimer?.cancel();
    _submenuCloseTimer = Timer(_submenuCloseDelay, () {
      if (mounted && !_isClosing) _closeLevelsAfter(levelIndex);
    });
  }

  // ====== Pointer & Activation Handling ==========================================================

  void _onHoverEntry(int levelIndex, int itemIndex, Offset pointerPosition) {
    if (_isClosing) return;

    // After keyboard navigation, ignore synthetic enter/hover events at the same cursor position
    // until the user actually moves the pointer.
    if (_ignoreHoverUntilPointerMove) {
      if (_lastPointerPosition == pointerPosition) return;
      _ignoreHoverUntilPointerMove = false;
    }
    _lastPointerPosition = pointerPosition;

    if (levelIndex < 0 || levelIndex >= _levels.length) return;

    final level = _levels[levelIndex];
    final entry = level.entries[itemIndex];
    _submenuCloseTimer?.cancel();

    if (!entry.isInteractive) {
      if (level.highlightedIndex != null) {
        setState(() => level.highlightedIndex = null);
      }
      _submenuOpenTimer?.cancel();
      if (level.openSubmenuIndex != null) _scheduleCloseChildrenOf(levelIndex);
      return;
    }

    if (level.highlightedIndex != itemIndex) {
      setState(() => level.highlightedIndex = itemIndex);
    }

    if (entry is ContextMenuSubmenu) {
      if (level.openSubmenuIndex != itemIndex) {
        _scheduleSubmenuOpen(levelIndex, itemIndex);
      }
    } else {
      _submenuOpenTimer?.cancel();
      if (level.openSubmenuIndex != null) _scheduleCloseChildrenOf(levelIndex);
    }
  }

  void _onPanelEntered(int levelIndex) {
    if (!_isClosing && levelIndex > 0) {
      _submenuCloseTimer?.cancel();
    }
  }

  void _activateEntry(int levelIndex, int itemIndex) {
    if (_isClosing || levelIndex < 0 || levelIndex >= _levels.length) return;
    final level = _levels[levelIndex];
    if (itemIndex < 0 || itemIndex >= level.entries.length) return;

    switch (level.entries[itemIndex]) {
      case ContextMenuItem(:final isInteractive, :final closeOnSelect, :final onSelected):
        if (!isInteractive) return;
        if (closeOnSelect) {
          // Dismiss before invoking so any dialog or focus target opened by onSelected keeps focus.
          widget.handle.dismiss(restoreFocus: true);
          onSelected!();
        } else {
          onSelected!();
          _refreshEntriesInPlace();
        }
      case ContextMenuSubmenu(:final isInteractive):
        if (isInteractive) _openSubmenu(levelIndex, itemIndex, highlightFirst: true);
      case ContextMenuDivider() || ContextMenuHeader() || ContextMenuCustom():
        return;
    }
  }

  void _refreshEntriesInPlace() {
    if (!mounted || _isClosing || widget.entriesBuilder == null || !widget.sourceContext.mounted) {
      return;
    }
    final nextRootEntries = widget.entriesBuilder!(widget.sourceContext);
    setState(() => _syncLevelEntries(0, nextRootEntries));
  }

  void _syncLevelEntries(int levelIndex, List<ContextMenuEntry> nextEntries) {
    final level = _levels[levelIndex];
    level.entries = nextEntries;
    if (level.itemKeys.length != nextEntries.length) {
      level.itemKeys = List<GlobalKey>.generate(nextEntries.length, (_) => GlobalKey());
    }
    if (level.highlightedIndex case final idx? when idx >= nextEntries.length) {
      level.highlightedIndex = null;
    }
    final openIdx = level.openSubmenuIndex;
    if (openIdx != null && levelIndex + 1 < _levels.length) {
      if (openIdx < nextEntries.length) {
        if (nextEntries[openIdx] case final ContextMenuSubmenu sub when sub.isInteractive) {
          _syncLevelEntries(levelIndex + 1, sub.entries);
          return;
        }
      }
      _levels.removeRange(levelIndex + 1, _levels.length);
      level.openSubmenuIndex = null;
    }
  }

  // ====== Keyboard Navigation ====================================================================

  int? _findNextInteractive(List<ContextMenuEntry> entries, int startIndex, int direction) {
    final count = entries.length;
    if (count == 0) return null;

    var index = startIndex;
    for (var step = 0; step < count; step++) {
      index = (index + direction) % count;
      if (index < 0) index += count;
      if (entries[index].isInteractive) return index;
    }
    return null;
  }

  void _setHighlight(_ContextMenuLevel level, int? nextIndex) {
    if (nextIndex == null) return;
    _cancelSubmenuTimers();
    _ignoreHoverUntilPointerMove = true;
    setState(() => level.highlightedIndex = nextIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final itemContext = level.itemKeys[nextIndex].currentContext;
      if (itemContext != null && itemContext.mounted) {
        Scrollable.ensureVisible(
          itemContext,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (_isClosing) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final isRtl = Directionality.of(context) == .rtl;
    final openSubmenuKey = isRtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
    final closeSubmenuKey = isRtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft;
    final activeIndex = _levels.length - 1;
    final level = _levels[activeIndex];

    if (key == LogicalKeyboardKey.escape) {
      if (_levels.length > 1) {
        _cancelSubmenuTimers();
        _closeLevelsAfter(_levels.length - 2);
      } else {
        widget.handle.dismiss(restoreFocus: true);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      final direction = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      final start = level.highlightedIndex ?? (direction > 0 ? -1 : level.entries.length);
      _setHighlight(level, _findNextInteractive(level.entries, start, direction));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end) {
      final toEnd = key == LogicalKeyboardKey.end;
      _setHighlight(
        level,
        toEnd
            ? _findNextInteractive(level.entries, level.entries.length, -1)
            : _findNextInteractive(level.entries, -1, 1),
      );
      return KeyEventResult.handled;
    }

    if (key == openSubmenuKey) {
      final idx = level.highlightedIndex;
      if (idx != null && level.entries[idx] is ContextMenuSubmenu) {
        _ignoreHoverUntilPointerMove = true;
        _openSubmenu(activeIndex, idx, highlightFirst: true);
      }
      return KeyEventResult.handled;
    }

    if (key == closeSubmenuKey) {
      if (_levels.length > 1) {
        _cancelSubmenuTimers();
        _ignoreHoverUntilPointerMove = true;
        _closeLevelsAfter(_levels.length - 2);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        if (level.highlightedIndex case final idx?) _activateEntry(activeIndex, idx);
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  // ====== Build ==================================================================================

  Alignment _estimateRootScaleAlignment(Size viewportSize, TextDirection textDirection) {
    final anchorRect = widget.anchorRect;
    final spaceBelow = viewportSize.height - anchorRect.bottom - widget.offset.dy;
    final spaceAbove = anchorRect.top - widget.offset.dy;
    final preferAbove = spaceBelow < 200 && spaceAbove > spaceBelow;

    final isRtl = textDirection == .rtl;
    final spaceLeading = isRtl ? viewportSize.width - anchorRect.left : anchorRect.right;
    final spaceTrailing = isRtl ? anchorRect.right : viewportSize.width - anchorRect.left;

    final double horizontalStart = switch (widget.preferredAlignment) {
      .center => 0.0,
      .start => (spaceTrailing < 200 && spaceLeading > spaceTrailing) ? 1.0 : -1.0,
      .end => (spaceLeading < 200 && spaceTrailing > spaceLeading) ? -1.0 : 1.0,
    };

    return AlignmentDirectional(horizontalStart, preferAbove ? 1.0 : -1.0).resolve(textDirection);
  }

  @override
  Widget build(BuildContext context) {
    final viewportSize = MediaQuery.sizeOf(context);
    final textDirection = Directionality.of(context);
    final scaleAlignment = _estimateRootScaleAlignment(viewportSize, textDirection);

    return FocusScope(
      node: _focusScopeNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: IgnorePointer(
        ignoring: _isClosing,
        child: Stack(
          fit: .expand,
          children: [
            for (var levelIndex = 0; levelIndex < _levels.length; levelIndex++)
              CustomSingleChildLayout(
                delegate: _ContextMenuLayoutDelegate(
                  anchorRect: _levels[levelIndex].anchorRect,
                  parentPanelRect: _levels[levelIndex].parentPanelRect,
                  isSubmenu: _levels[levelIndex].isSubmenu,
                  preferredAlignment: widget.preferredAlignment,
                  offset: widget.offset,
                  textDirection: textDirection,
                ),
                child: TapRegion(
                  enabled: !_isClosing,
                  groupId: widget.tapRegionGroupId,
                  onTapOutside: levelIndex == 0
                      ? (_) => widget.handle.dismiss(restoreFocus: false)
                      : null,
                  child: _wrapLevelTransition(
                    levelIndex: levelIndex,
                    scaleAlignment: scaleAlignment,
                    child: _ContextMenuPanel(
                      level: _levels[levelIndex],
                      onPanelEntered: () => _onPanelEntered(levelIndex),
                      onHoverItem: (itemIndex, position) =>
                          _onHoverEntry(levelIndex, itemIndex, position),
                      onActivateItem: (itemIndex) => _activateEntry(levelIndex, itemIndex),
                      onCloseMenu: () => widget.handle.dismiss(restoreFocus: true),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _wrapLevelTransition({
    required int levelIndex,
    required Alignment scaleAlignment,
    required Widget child,
  }) {
    if (widget.disableAnimation) return child;
    if (levelIndex == 0) {
      return FadeTransition(
        opacity: _curve,
        child: ScaleTransition(scale: _scale, alignment: scaleAlignment, child: child),
      );
    }
    return FadeTransition(opacity: _curve, child: child);
  }
}

// ====== Design Tokens ============================================================================

const double _kMinWidth = 180.0;
const double _kMaxWidth = 300.0;
const double _kCornerRadius = 8.0;
const double _kViewportMargin = 8.0;
const double _kPanelPadding = 4.0;
const double _kSubmenuGap = 4.0;

// ====== Menu Stack Level Model ===================================================================

/// Internal state for one rendered menu level (root or cascading submenu).
class _ContextMenuLevel {
  _ContextMenuLevel({
    required this.entries,
    required this.anchorRect,
    required this.parentPanelRect,
    required this.isSubmenu,
    this.highlightedIndex,
  }) : panelKey = GlobalKey(debugLabel: isSubmenu ? 'context_submenu_panel' : 'context_menu_panel'),
       itemKeys = List<GlobalKey>.generate(entries.length, (_) => GlobalKey());

  List<ContextMenuEntry> entries;
  final Rect anchorRect;
  final Rect? parentPanelRect;
  final bool isSubmenu;
  final GlobalKey panelKey;
  List<GlobalKey> itemKeys;
  int? highlightedIndex;
  int? openSubmenuIndex;

  bool get hasLeadingColumn => entries.any(
    (entry) => switch (entry) {
      ContextMenuItem(:final icon, :final checked) => icon != null || checked != null,
      ContextMenuSubmenu(:final icon) => icon != null,
      ContextMenuDivider() || ContextMenuHeader() || ContextMenuCustom() => false,
    },
  );
}

// ====== Menu Panel & Rows ========================================================================

/// Renders a single floating menu panel inside an [AdaptiveSurface].
class const _ContextMenuPanel({
  required final _ContextMenuLevel level,
  required final VoidCallback onPanelEntered,
  required final void Function(int itemIndex, Offset pointerPosition) onHoverItem,
  required final ValueChanged<int> onActivateItem,
  required final VoidCallback onCloseMenu,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasLeading = level.hasLeadingColumn;

    return MouseRegion(
      onEnter: (_) => onPanelEntered(),
      child: AdaptiveSurface(
        key: level.panelKey,
        elevation: .high,
        showShadow: true,
        blurOnSharpBackdrop: true,
        cornerRadius: _kCornerRadius,
        child: DecoratedBox(
          position: .foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_kCornerRadius),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.65)),
          ),
          child: Material(
            type: .transparency,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: _kMinWidth, maxWidth: _kMaxWidth),
              child: SingleChildScrollView(
                padding: const .all(_kPanelPadding),
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      for (var i = 0; i < level.entries.length; i++)
                        _buildEntry(
                          context: context,
                          index: i,
                          entry: level.entries[i],
                          hasLeadingColumn: hasLeading,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEntry({
    required BuildContext context,
    required int index,
    required ContextMenuEntry entry,
    required bool hasLeadingColumn,
  }) {
    final isHighlighted = level.highlightedIndex == index || level.openSubmenuIndex == index;
    final itemKey = level.itemKeys[index];

    return switch (entry) {
      ContextMenuDivider() => _ContextMenuDividerRow(key: itemKey),
      ContextMenuHeader(:final label) => _ContextMenuHeaderRow(key: itemKey, label: label),
      ContextMenuCustom(:final builder) => KeyedSubtree(
        key: itemKey,
        child: builder(context, onCloseMenu),
      ),
      ContextMenuItem() => _ContextMenuActionRow(
        key: itemKey,
        label: entry.label,
        leadingIcon: entry.icon ?? (entry.checked == true ? LucideIcons.check : null),
        hasLeadingColumn: hasLeadingColumn,
        interactive: entry.isInteractive,
        highlighted: isHighlighted,
        destructive: entry.destructive,
        showTrailingCheck: entry.icon != null && entry.checked == true,
        shortcut: entry.shortcut,
        onHover: (position) => onHoverItem(index, position),
        onTap: () => onActivateItem(index),
      ),
      ContextMenuSubmenu() => _ContextMenuActionRow(
        key: itemKey,
        label: entry.label,
        leadingIcon: entry.icon,
        hasLeadingColumn: hasLeadingColumn,
        interactive: entry.isInteractive,
        highlighted: isHighlighted,
        showSubmenuChevron: true,
        onHover: (position) => onHoverItem(index, position),
        onTap: () => onActivateItem(index),
      ),
    };
  }
}

class const _ContextMenuActionRow({
  super.key,
  required final String label,
  required final IconData? leadingIcon,
  required final bool hasLeadingColumn,
  required final bool interactive,
  required final bool highlighted,
  final bool destructive = false,
  final bool showTrailingCheck = false,
  final String? shortcut,
  final bool showSubmenuChevron = false,
  required final ValueChanged<Offset> onHover,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final disabledColor = colorScheme.onSurface.withValues(alpha: 0.36);

    final bgColor = !interactive || !highlighted
        ? Colors.transparent
        : destructive
        ? colorScheme.errorContainer.withValues(alpha: 0.55)
        : colorScheme.onSurface.withValues(alpha: 0.08);

    final fgColor = !interactive
        ? disabledColor
        : destructive
        ? colorScheme.error
        : colorScheme.onSurface;

    final iconColor = !interactive
        ? disabledColor
        : destructive
        ? colorScheme.error
        : highlighted
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant;

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (event) => onHover(event.position),
      onHover: (event) => onHover(event.position),
      child: GestureDetector(
        behavior: .opaque,
        onTap: interactive ? onTap : null,
        child: Container(
          height: 30,
          padding: const .symmetric(horizontal: 8),
          decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(5)),
          child: Row(
            children: [
              if (hasLeadingColumn) ...[
                SizedBox(
                  width: 16,
                  child: leadingIcon != null ? Icon(leadingIcon, size: 14, color: iconColor) : null,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 12.5,
                    fontWeight: .w400,
                    color: fgColor,
                  ),
                ),
              ),
              if (showTrailingCheck) ...[
                const SizedBox(width: 14),
                Icon(
                  LucideIcons.check,
                  size: 13,
                  color: interactive ? colorScheme.primary : disabledColor,
                ),
              ],
              if (shortcut case final shortcut?) ...[
                const SizedBox(width: 20),
                Text(
                  shortcut,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 11,
                    fontWeight: .w400,
                    color: interactive
                        ? colorScheme.onSurfaceVariant.withValues(alpha: 0.72)
                        : colorScheme.onSurface.withValues(alpha: 0.3),
                  ),
                ),
              ],
              if (showSubmenuChevron) ...[
                const SizedBox(width: 16),
                Icon(
                  LucideIcons.chevronRight,
                  size: 13,
                  color: interactive
                      ? colorScheme.onSurfaceVariant.withValues(alpha: 0.8)
                      : colorScheme.onSurface.withValues(alpha: 0.3),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class const _ContextMenuDividerRow({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: const .symmetric(vertical: 4, horizontal: 6),
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55),
    );
  }
}

class const _ContextMenuHeaderRow({super.key, required final String label})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const .fromLTRB(8, 6, 8, 4),
      child: Text(
        label.toUpperCase(),
        maxLines: 1,
        overflow: .ellipsis,
        style: TextStyle(
          fontFamily: 'inter',
          fontSize: 10,
          fontWeight: .w600,
          letterSpacing: 0.65,
          color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}

// ====== Positioning Delegate =====================================================================

/// Positions a root context menu or cascading submenu within viewport bounds, automatically
/// flipping when crowded and capping height so long menus scroll cleanly.
class _ContextMenuLayoutDelegate extends SingleChildLayoutDelegate {
  _ContextMenuLayoutDelegate({
    required this.anchorRect,
    required this.parentPanelRect,
    required this.isSubmenu,
    required this.preferredAlignment,
    required this.offset,
    required this.textDirection,
  });

  final Rect anchorRect;
  final Rect? parentPanelRect;
  final bool isSubmenu;
  final ContextMenuAlignment preferredAlignment;
  final Offset offset;
  final TextDirection textDirection;

  ({double x, double y}) _margins(Size size) => (
    x: math.min(_kViewportMargin, size.width / 2),
    y: math.min(_kViewportMargin, size.height / 2),
  );

  double _pickHorizontal({
    required double primary,
    required double flipped,
    required double minX,
    required double maxX,
    required bool preferFlippedWhenNeitherFits,
  }) {
    if (primary >= minX && primary <= maxX) return primary;
    if (flipped >= minX && flipped <= maxX) return flipped;
    return preferFlippedWhenNeitherFits ? flipped : primary;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final margin = _margins(size);
    final maxWidth = math.max(0.0, size.width - margin.x * 2);
    final usableHeight = math.max(0.0, size.height - margin.y * 2);

    if (!isSubmenu && anchorRect.height > 0) {
      final spaceBelow = math.max(0.0, (size.height - margin.y) - (anchorRect.bottom + offset.dy));
      final spaceAbove = math.max(0.0, (anchorRect.top - offset.dy) - margin.y);
      final bestSide = math.max(spaceBelow, spaceAbove);
      final maxHeight = math.min(usableHeight, math.max(bestSide, math.min(120.0, usableHeight)));
      return BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight);
    }

    return BoxConstraints(maxWidth: maxWidth, maxHeight: usableHeight);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final margin = _margins(size);
    final minX = margin.x;
    final maxX = math.max(minX, size.width - margin.x - childSize.width);
    final minY = margin.y;
    final maxY = math.max(minY, size.height - margin.y - childSize.height);
    final isRtl = textDirection == .rtl;

    if (isSubmenu) {
      final hostRect = parentPanelRect ?? anchorRect;
      final rightX = hostRect.right + _kSubmenuGap;
      final leftX = hostRect.left - childSize.width - _kSubmenuGap;
      final (primary, flipped) = isRtl ? (leftX, rightX) : (rightX, leftX);
      final spaceRight = size.width - margin.x - hostRect.right;
      final spaceLeft = hostRect.left - margin.x;
      final chosenX = _pickHorizontal(
        primary: primary,
        flipped: flipped,
        minX: minX,
        maxX: maxX,
        preferFlippedWhenNeitherFits: isRtl ? spaceRight > spaceLeft : spaceLeft > spaceRight,
      );
      return Offset(chosenX.clamp(minX, maxX), (anchorRect.top - _kPanelPadding).clamp(minY, maxY));
    }

    // Vertical placement: prefer below anchor/cursor; flip above when crowded and above has room.
    final belowY = anchorRect.bottom + offset.dy;
    final aboveY = anchorRect.top - offset.dy - childSize.height;
    final spaceBelow = (size.height - margin.y) - belowY;
    final spaceAbove = (anchorRect.top - offset.dy) - margin.y;
    final y = (childSize.height > spaceBelow && spaceAbove > spaceBelow ? aboveY : belowY).clamp(
      minY,
      maxY,
    );

    // Horizontal placement: respect TextDirection, flip start<->end if crowded, always clamp.
    final dx = isRtl ? -offset.dx : offset.dx;
    double alignEdge({required bool toStart}) {
      final alignLeft = isRtl ? !toStart : toStart;
      final leftX = anchorRect.left + (alignLeft ? dx : -dx);
      final rightX = anchorRect.right - childSize.width + (alignLeft ? -dx : dx);
      final (primary, flipped) = alignLeft ? (leftX, rightX) : (rightX, leftX);
      final spaceRight = size.width - margin.x - anchorRect.left;
      final spaceLeft = anchorRect.right - margin.x;
      return _pickHorizontal(
        primary: primary,
        flipped: flipped,
        minX: minX,
        maxX: maxX,
        preferFlippedWhenNeitherFits: alignLeft ? spaceLeft > spaceRight : spaceRight > spaceLeft,
      );
    }

    final rawX = switch (preferredAlignment) {
      .center => anchorRect.center.dx - (childSize.width / 2) + dx,
      .start => alignEdge(toStart: true),
      .end => alignEdge(toStart: false),
    };

    return Offset(rawX.clamp(minX, maxX), y);
  }

  @override
  bool shouldRelayout(_ContextMenuLayoutDelegate oldDelegate) {
    return oldDelegate.anchorRect != anchorRect ||
        oldDelegate.parentPanelRect != parentPanelRect ||
        oldDelegate.isSubmenu != isSubmenu ||
        oldDelegate.preferredAlignment != preferredAlignment ||
        oldDelegate.offset != offset ||
        oldDelegate.textDirection != textDirection;
  }
}
