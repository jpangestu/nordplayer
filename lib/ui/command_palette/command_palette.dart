import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/commands/commands.dart';
import 'package:nordplayer/ui/command_palette/command_palette_page.dart';
import 'package:nordplayer/ui/command_palette/command_palette_widgets.dart';
import 'package:nordplayer/ui/shell/adaptive_surface.dart';

/// Interactive command palette for searching, drilling into, and executing [PaletteCommand]s.
class const CommandPalette({super.key, required final VoidCallback onClose})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends ConsumerState<CommandPalette> {
  static const double _maxWidth = 580.0;
  static const double _maxListHeight = 320.0;
  static const double _rowHeight = 40.0;
  static const Duration _previewDebounceDuration = Duration(milliseconds: 80);

  final FocusScopeNode _focusScopeNode = FocusScopeNode(debugLabel: 'CommandPaletteScope');
  // Keep EditableText mounted across breadcrumb/validation/blur changes so its TextInputConnection stays open.
  final GlobalKey _searchFieldKey = GlobalKey(debugLabel: 'CommandPaletteSearchField');
  late final FocusNode _searchFocusNode = FocusNode(
    debugLabel: 'CommandPaletteSearch',
    onKeyEvent: _handleKeyEvent,
  );
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  CommandPalettePage? _activePage;
  bool get _hasSearchInput => _activePage?.hasSearchInput ?? true;
  // Snapshot MRU while browsing the empty root list so applying a command without closing never
  // shifts rows under the cursor; refreshed when returning from a nested page or clearing a root
  // search query.
  List<String> _recentIds = const [];
  int _highlightedIndex = 0;
  String _lastQueryText = '';
  List<CommandSearchResult> _visibleResults = const [];
  Offset? _lastPointerPosition;
  Timer? _previewDebounceTimer;

  // ====== Lifecycle & Focus ======================================================================

  @override
  void initState() {
    super.initState();
    _recentIds = ref.read(commandHistoryProvider);
    _textController.addListener(_onQueryChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  @override
  void dispose() {
    _revertActivePreview();
    _textController
      ..removeListener(_onQueryChanged)
      ..dispose();
    _scrollController.dispose();
    _searchFocusNode.dispose();
    _focusScopeNode.dispose();
    super.dispose();
  }

  void _ensureFocus() {
    if (!mounted) return;
    if (!_hasSearchInput) {
      if (!_focusScopeNode.hasPrimaryFocus) {
        _focusScopeNode.requestScopeFocus();
      }
      return;
    }
    final searchContext = _searchFocusNode.context;
    final editable = searchContext != null && searchContext.mounted
        ? searchContext.findAncestorStateOfType<EditableTextState>()
        : null;
    if (editable != null) {
      editable.requestKeyboard();
    } else if (searchContext != null && searchContext.mounted) {
      _searchFocusNode.requestFocus();
    }
  }

  void _clearQuerySilently() {
    _lastQueryText = '';
    if (_textController.text.isNotEmpty) {
      _textController.clear();
    }
  }

  // ====== Build ==================================================================================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final resolved = resolvePalettePageItems(
      page: _activePage,
      rootCommands: buildAppCommands(ref),
      recentIds: _recentIds,
      query: _textController.text,
    );
    _visibleResults = resolved.results;
    _highlightedIndex = _visibleResults.isEmpty
        ? 0
        : _highlightedIndex.clamp(0, _visibleResults.length - 1);

    return FocusScope(
      node: _focusScopeNode,
      autofocus: true,
      onKeyEvent: _handleScopeKeyEvent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth, maxHeight: 440.0),
        child: AdaptiveSurface(
          elevation: .high,
          cornerRadius: 10.0,
          alwaysBlur: true,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10.0),
              border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.8)),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Explicit keys keep the TextField Element in place when header/banner children mount.
                  if (_activePage != null)
                    CommandPaletteBreadcrumb(
                      key: const ValueKey('command_palette_breadcrumb'),
                      breadcrumb: _activePage!.breadcrumb,
                      onBack: _popPage,
                      standalone: !_hasSearchInput,
                    ),
                  if (_hasSearchInput)
                    CommandPaletteSearchInput(
                      key: const ValueKey('command_palette_search_input'),
                      fieldKey: _searchFieldKey,
                      controller: _textController,
                      focusNode: _searchFocusNode,
                      placeholder: _activePage?.placeholder ?? rootPalettePlaceholder,
                    ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                  if (resolved.validationMessage != null)
                    CommandPaletteValidationBanner(
                      key: const ValueKey('command_palette_validation'),
                      message: resolved.validationMessage!,
                    ),
                  Flexible(
                    key: const ValueKey('command_palette_results'),
                    child: _buildResultsList(colorScheme, textTheme),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  CommandPaletteFooter(isNested: _activePage != null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultsList(ColorScheme colorScheme, TextTheme textTheme) {
    if (_visibleResults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Center(
          child: Text(
            'No matching commands',
            style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final page = _activePage;
    final committedId = page is SubmenuPalettePage ? page.committedId : null;
    final listHeight = math.min(_visibleResults.length * _rowHeight, _maxListHeight);

    return SizedBox(
      height: listHeight,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: _visibleResults.length,
        itemExtent: _rowHeight,
        itemBuilder: (context, index) {
          final result = _visibleResults[index];
          return CommandPaletteRow(
            result: result,
            isHighlighted: index == _highlightedIndex,
            isSelected: committedId != null
                ? result.command.id == committedId
                : result.command.isSelected,
            onHover: (pointerPos) {
              final prev = _lastPointerPosition;
              _lastPointerPosition = pointerPos;
              if (prev != null && (pointerPos - prev).distanceSquared < 0.5) return;
              if (_highlightedIndex != index) {
                setState(() => _highlightedIndex = index);
                _schedulePreview();
              }
            },
            onTap: () => _executeCommand(result.command),
          );
        },
      ),
    );
  }

  // ====== Keyboard Input =========================================================================

  void _onQueryChanged() {
    final text = _textController.text;
    if (text == _lastQueryText) return;
    _lastQueryText = text;
    _cancelPreviewTimer();

    final page = _activePage;
    final isBlankNumberQuery = page is NumberInputPalettePage && text.trim().isEmpty;
    var nextIndex = 0;
    if (isBlankNumberQuery) {
      page.revert?.call();
      nextIndex = math.max(
        0,
        page.input.presets.indexWhere((p) => (p - page.committedValue).abs() < 0.01),
      );
    } else if (page == null && text.isEmpty) {
      _recentIds = ref.read(commandHistoryProvider);
    }

    setState(() => _highlightedIndex = nextIndex);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
    if (page?.revert != null && !isBlankNumberQuery) {
      _schedulePreview();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      if (_activePage != null) {
        _popPage();
      } else {
        widget.onClose();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace &&
        event is KeyDownEvent &&
        _activePage != null &&
        (!_hasSearchInput || _textController.text.isEmpty)) {
      _popPage();
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final hasOtherModifiers =
        keyboard.isShiftPressed || keyboard.isAltPressed || keyboard.isMetaPressed;
    final isCtrlOnly = keyboard.isControlPressed && !hasOtherModifiers;
    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) &&
        event is KeyDownEvent) {
      _executeHighlighted(closeIfAllowed: !isCtrlOnly);
      return KeyEventResult.handled;
    }
    if (isCtrlOnly && key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        _executeHighlighted(closeIfAllowed: false);
      }
      return KeyEventResult.handled;
    }

    if (!keyboard.isControlPressed && !hasOtherModifiers && event is KeyDownEvent) {
      final selection = _textController.selection;
      if (key == LogicalKeyboardKey.arrowRight && _visibleResults.isNotEmpty) {
        final atEnd =
            !_hasSearchInput ||
            !selection.isValid ||
            (selection.isCollapsed && selection.extentOffset >= _textController.text.length);
        if (atEnd) {
          final command =
              _visibleResults[_highlightedIndex.clamp(0, _visibleResults.length - 1)].command;
          if (command.execution is CommandSubmenu || command.execution is CommandNumberInput) {
            _executeCommand(command);
            return KeyEventResult.handled;
          }
        }
      }
      if (key == LogicalKeyboardKey.arrowLeft && _activePage != null) {
        final atStart =
            !_hasSearchInput ||
            !selection.isValid ||
            (selection.isCollapsed && selection.baseOffset <= 0);
        if (atStart) {
          _popPage();
          return KeyEventResult.handled;
        }
      }
    }

    return KeyEventResult.ignored;
  }

  KeyEventResult _handleScopeKeyEvent(FocusNode node, KeyEvent event) {
    if (_hasSearchInput && _searchFocusNode.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final result = _handleKeyEvent(node, event);
    _ensureFocus();
    return result;
  }

  // ====== Navigation & Execution =================================================================

  void _moveHighlight(int delta) {
    _ensureFocus();
    if (_visibleResults.isEmpty) return;
    final count = _visibleResults.length;
    setState(() {
      _highlightedIndex = (_highlightedIndex + delta) % count;
      if (_highlightedIndex < 0) _highlightedIndex += count;
    });
    _scrollHighlightedIntoView();
    _schedulePreview();
  }

  void _scrollHighlightedIntoView() {
    if (!_scrollController.hasClients || _visibleResults.isEmpty) return;
    final position = _scrollController.position;
    final itemTop = _highlightedIndex * _rowHeight;
    final itemBottom = itemTop + _rowHeight;
    final viewTop = position.pixels;
    final viewBottom = viewTop + position.viewportDimension;

    if (itemTop < viewTop) {
      _scrollController.jumpTo(itemTop);
    } else if (itemBottom > viewBottom) {
      _scrollController.jumpTo(itemBottom - position.viewportDimension);
    }
  }

  void _popPage() {
    if (_activePage == null) return;
    _revertActivePreview();
    setState(() {
      _activePage = null;
      _highlightedIndex = 0;
      _recentIds = ref.read(commandHistoryProvider);
    });
    _clearQuerySilently();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
    _ensureFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  void _pushPage(CommandPalettePage page, {required int initialIndex, required String commandId}) {
    if (_activePage == null) {
      ref.read(commandHistoryProvider.notifier).record(commandId);
    }
    setState(() {
      _activePage = page;
      _highlightedIndex = initialIndex;
    });
    _clearQuerySilently();
    _ensureFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scrollHighlightedIntoView();
        _ensureFocus();
      }
    });
  }

  void _executeHighlighted({bool closeIfAllowed = true}) {
    if (_visibleResults.isEmpty) return;
    final index = _highlightedIndex.clamp(0, _visibleResults.length - 1);
    _executeCommand(_visibleResults[index].command, closeIfAllowed: closeIfAllowed);
  }

  void _executeCommand(PaletteCommand command, {bool closeIfAllowed = true}) {
    switch (command.execution) {
      case CommandAction(:final onRun, :final closeOnRun):
        _cancelPreviewTimer();
        final shouldClose = closeOnRun && closeIfAllowed;
        if (_activePage == null) {
          ref.read(commandHistoryProvider.notifier).record(command.id);
        }
        if (shouldClose) {
          _activePage?.revert = null;
        }
        final result = onRun();
        if (result is Future<void>) {
          unawaited(result);
        }
        if (shouldClose) {
          widget.onClose();
        } else {
          final page = _activePage;
          if (page is SubmenuPalettePage) page.committedId = command.id;
          if (page?.beginPreview != null) page!.revert = page.beginPreview!();
          setState(() {});
          _ensureFocus();
        }
      case final CommandSubmenu submenu:
        final initialItems = submenu.itemsBuilder();
        _pushPage(
          SubmenuPalettePage(
            submenu: submenu,
            breadcrumb: command.fullLabel,
            revert: submenu.beginPreview?.call(),
          ),
          initialIndex: math.max(0, initialItems.indexWhere((c) => c.isSelected)),
          commandId: command.id,
        );
      case final CommandNumberInput input:
        _pushPage(
          NumberInputPalettePage(
            input: input,
            breadcrumb: command.fullLabel,
            committedValue: input.currentValue,
            revert: input.beginPreview?.call(),
          ),
          initialIndex: math.max(
            0,
            input.presets.indexWhere((p) => (p - input.currentValue).abs() < 0.01),
          ),
          commandId: command.id,
        );
    }
  }

  // ====== Live Preview ===========================================================================

  void _cancelPreviewTimer() {
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = null;
  }

  void _schedulePreview() {
    _cancelPreviewTimer();
    if (_activePage?.revert == null) return;

    _previewDebounceTimer = Timer(_previewDebounceDuration, () {
      _previewDebounceTimer = null;
      if (!mounted || _visibleResults.isEmpty) return;
      final index = _highlightedIndex.clamp(0, _visibleResults.length - 1);
      _visibleResults[index].command.onPreview?.call();
    });
  }

  void _revertActivePreview() {
    _cancelPreviewTimer();
    final revert = _activePage?.revert;
    _activePage?.revert = null;
    revert?.call();
  }
}
