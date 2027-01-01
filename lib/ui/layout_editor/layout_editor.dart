import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/theme/theme.dart';
import 'package:nordplayer/ui/layout_editor/bottom_bar.dart';
import 'package:nordplayer/ui/layout_editor/canvas.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar/left_bar.dart';
import 'package:nordplayer/ui/layout_editor/right_bar.dart';
import 'package:nordplayer/ui/layout_editor/top_bar.dart';

// ====== Layout Editor ============================================================================

class const LayoutEditor({super.key, final String returnLocation = Routes.libraryView})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends ConsumerState<LayoutEditor> {
  final FocusScopeNode _editorFocusScopeNode = FocusScopeNode(debugLabel: 'layout_editor_scope');
  final FocusNode _canvasFocusNode = FocusNode(debugLabel: 'layout_editor_canvas');

  late final LayoutEditorController _controller;
  bool _isConfirmingClose = false;

  @override
  void initState() {
    super.initState();
    _controller = LayoutEditorController(
      layoutConfig: ref.read(layoutConfigProvider),
      editorConfig: ref.read(appConfigProvider).layoutEditor,
    );
  }

  @override
  void dispose() {
    _editorFocusScopeNode.dispose();
    _canvasFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.read(appConfigProvider);
    final editorConfig = appConfig.layoutEditor;
    final layoutConfig = ref.read(layoutConfigProvider);

    ref.listen<double>(editorConfig.leftBarWidth.provider, (_, next) {
      _controller.syncLeftBarWidth(next);
    });
    for (final zone in LayoutZone.values) {
      ref.listen<LayoutNode>(zone.configEntry(layoutConfig).provider, (_, _) {
        _controller.notifySavedLayoutsChanged();
      });
    }

    final useStaticTheme = ref.watch(editorConfig.useStaticTheme.provider);
    final themeMode = ref.watch(appConfig.themeMode.provider);
    final staticTheme = useStaticTheme ? ref.watch(staticThemeProvider) : null;
    final editorTheme =
        staticTheme?.resolveLocalizedThemeData(context, themeMode) ?? Theme.of(context);

    return LayoutEditorScope(
      controller: _controller,
      child: AnimatedTheme(
        data: editorTheme,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOutCubic,
        child: FocusScope(
          node: _editorFocusScopeNode,
          autofocus: true,
          onKeyEvent: _handleEditorKeyEvent,
          child: Listener(
            behavior: .translucent,
            onPointerDown: (_) {
              if (!_editorFocusScopeNode.hasFocus) {
                _editorFocusScopeNode.requestFocus();
              }
            },
            child: _EditorWorkspace(
              canvasFocusNode: _canvasFocusNode,
              onCanvasKeyEvent: _handleCanvasKeyEvent,
              useStaticTheme: useStaticTheme,
              onClose: () => _handleClose(editorTheme),
            ),
          ),
        ),
      ),
    );
  }

  KeyEventResult _handleEditorKeyEvent(FocusNode _, KeyEvent event) {
    final isDown = event is KeyDownEvent;
    if (!isDown && event is! KeyRepeatEvent) return .ignored;

    final keyboard = HardwareKeyboard.instance;
    final hasPrimaryModifier = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (!hasPrimaryModifier || keyboard.isAltPressed) return .ignored;

    final isShift = keyboard.isShiftPressed;
    final key = event.logicalKey;

    if (key == .keyS && !isShift) {
      if (isDown) {
        if (isEditableTextFocused()) {
          // Unfocus first so the active field commits its pending edit before saving.
          FocusManager.instance.primaryFocus?.unfocus();
          Future.microtask(() {
            if (mounted) _controller.saveAllLayouts();
          });
        } else {
          _controller.saveAllLayouts();
        }
      }
      return .handled;
    }

    if (isEditableTextFocused()) return .ignored;

    final activeController = _controller.activeController;
    if (key == .keyZ) {
      if (!_controller.isPreview) {
        if (isShift) {
          if (activeController.canRedo) activeController.redo();
        } else {
          if (activeController.canUndo) activeController.undo();
        }
      }
      return .handled;
    }
    if (key == .keyY && !isShift) {
      if (!_controller.isPreview && activeController.canRedo) {
        activeController.redo();
      }
      return .handled;
    }
    if (key == .keyP && !isShift) {
      if (isDown) _controller.togglePreview();
      return .handled;
    }
    if (key == .keyB) {
      if (isDown) {
        if (isShift) {
          _controller.toggleRightBar();
        } else {
          _controller.toggleLeftPanel();
        }
      }
      return .handled;
    }

    final viewport = _controller.activeViewport;
    if (key == .equal || key == .add || key == .numpadAdd) {
      viewport.zoomIn();
      return .handled;
    }
    if (key == .minus || key == .numpadSubtract) {
      viewport.zoomOut();
      return .handled;
    }
    if (key == .digit0 || key == .numpad0) {
      viewport.fitToViewport();
      return .handled;
    }
    if (key == .digit1 || key == .numpad1) {
      viewport.zoomToActualSize();
      return .handled;
    }
    return .ignored;
  }

  KeyEventResult _handleCanvasKeyEvent(FocusNode _, KeyEvent event) {
    if (_controller.isPreview || event is! KeyDownEvent || isEditableTextFocused()) {
      return .ignored;
    }

    final controller = _controller.activeController;
    final key = event.logicalKey;

    if (key == .escape) {
      final selectedWidget = controller.selectedWidget;
      if (selectedWidget != null) {
        controller.selectNode(selectedWidget.group.id);
        return .handled;
      }
      final root = controller.draft;
      final selectedNode = controller.selectedNode;
      if (selectedNode.id != root.id) {
        final parent = LayoutOps.parentOf(root, selectedNode.id);
        if (parent != null) {
          controller.selectNode(parent.id);
          return .handled;
        }
      }
      return .ignored;
    }

    if (key == .delete || key == .backspace) {
      final selectedWidget = controller.selectedWidget;
      if (selectedWidget != null) {
        controller.removeWidget(selectedWidget.item.id);
        return .handled;
      }
      final selectedNode = controller.selectedNode;
      if (selectedNode.id != controller.draft.id) {
        controller.removeNode(selectedNode.id);
        return .handled;
      }
    }

    return .ignored;
  }

  Future<void> _handleClose(ThemeData dialogTheme) async {
    if (_isConfirmingClose) return;
    final dirtyZones = _controller.dirtyZones.toList();
    if (dirtyZones.isEmpty) {
      context.go(widget.returnLocation);
      return;
    }

    _isConfirmingClose = true;
    final action = await showDialog<_UnsavedCloseAction>(
      context: context,
      builder: (_) => Theme(
        data: dialogTheme,
        child: _UnsavedChangesDialog(dirtyZones: dirtyZones),
      ),
    );
    _isConfirmingClose = false;
    if (!mounted || action == null || action == .cancel) return;

    if (action == .saveAndClose) {
      _controller.saveAllLayouts();
    }
    context.go(widget.returnLocation);
  }
}

class const _EditorWorkspace({
  required final FocusNode canvasFocusNode,
  required final FocusOnKeyEventCallback onCanvasKeyEvent,
  required final bool useStaticTheme,
  required final VoidCallback onClose,
}) extends StatelessWidget {
  static const double _handleHitWidth = 7.0;
  static const double _halfHit = (_handleHitWidth + 1.0) / 2;

  @override
  Widget build(BuildContext context) {
    final editor = LayoutEditorScope.of(context);
    final activeLeftPanel = editor.activeLeftPanel;

    final leftBar = activeLeftPanel != null
        ? RepaintBoundary(child: EditorLeftBar(activePanel: activeLeftPanel))
        : null;
    final rightBar = editor.showRightBar ? const RepaintBoundary(child: EditorRightBar()) : null;
    final resizeHandle = activeLeftPanel != null
        ? _VerticalResizeHandle(
            onDragDelta: editor.resizeLeftBar,
            onDragEnd: editor.commitLeftBarWidth,
            onDoubleTap: editor.resetLeftBarWidth,
            onDragActiveChanged: (active) =>
                editor.setCursorOverride(active ? SystemMouseCursors.resizeColumn : null),
          )
        : null;

    final canvas = Expanded(
      child: RepaintBoundary(
        child: Focus(
          focusNode: canvasFocusNode,
          autofocus: true,
          onKeyEvent: onCanvasKeyEvent,
          child: Listener(
            behavior: .translucent,
            onPointerDown: (_) {
              if (!canvasFocusNode.hasFocus) {
                canvasFocusNode.requestFocus();
              }
            },
            child: const EditorCanvas(),
          ),
        ),
      ),
    );

    return ValueListenableBuilder<MouseCursor?>(
      valueListenable: editor.cursorOverride,
      child: Material(
        child: Column(
          children: [
            RepaintBoundary(child: EditorTopBar(onClose: onClose)),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: editor.leftBarWidth,
                builder: (_, width, _) => Stack(
                  children: [
                    Row(
                      children: [
                        if (leftBar != null) SizedBox(width: width, child: leftBar),
                        canvas,
                        ?rightBar,
                      ],
                    ),
                    if (resizeHandle != null)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: width - _halfHit,
                        width: _handleHitWidth,
                        child: resizeHandle,
                      ),
                  ],
                ),
              ),
            ),
            RepaintBoundary(child: EditorBottomBar(useStaticTheme: useStaticTheme)),
          ],
        ),
      ),
      builder: (_, cursor, child) => MouseRegion(cursor: cursor ?? MouseCursor.defer, child: child),
    );
  }
}

// ====== Unsaved Changes Dialog ===================================================================

enum _UnsavedCloseAction { saveAndClose, discard, cancel }

class const _UnsavedChangesDialog({required final List<LayoutZone> dirtyZones})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final zoneSummary = _formatZoneList();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const .all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Container(
          padding: const .all(18),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: .circular(10),
            border: .all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.triangleAlert, size: 16, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('Unsaved changes', style: textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'You have unsaved changes in $zoneSummary. Save them before closing?',
                style: textTheme.bodyMedium?.copyWith(
                  height: 1.45,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _DialogActionButton(
                    label: 'Discard',
                    foreground: colorScheme.error,
                    hoverColor: colorScheme.errorContainer.withValues(alpha: 0.45),
                    onPressed: () => Navigator.of(context).pop(_UnsavedCloseAction.discard),
                  ),
                  const Spacer(),
                  _DialogActionButton(
                    label: 'Cancel',
                    background: colorScheme.surfaceContainer,
                    borderColor: colorScheme.outlineVariant,
                    foreground: colorScheme.onSurface,
                    hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
                    onPressed: () => Navigator.of(context).pop(_UnsavedCloseAction.cancel),
                  ),
                  const SizedBox(width: 8),
                  _DialogActionButton(
                    label: 'Save & Close',
                    background: colorScheme.primary,
                    foreground: colorScheme.onPrimary,
                    hoverColor: colorScheme.onPrimary.withValues(alpha: 0.12),
                    fontWeight: .w600,
                    onPressed: () => Navigator.of(context).pop(_UnsavedCloseAction.saveAndClose),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatZoneList() {
    final labels = [for (final zone in dirtyZones) zone.label];
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels[0]} and ${labels[1]}';
    return '${labels.sublist(0, labels.length - 1).join(', ')}, and ${labels.last}';
  }
}

class const _DialogActionButton({
  required final String label,
  required final Color foreground,
  required final Color hoverColor,
  required final VoidCallback onPressed,
  final Color background = Colors.transparent,
  final Color? borderColor,
  final FontWeight fontWeight = .w500,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: .circular(6),
        side: borderColor != null ? BorderSide(color: borderColor!) : .none,
      ),
      clipBehavior: .antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: hoverColor,
        splashColor: hoverColor,
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontWeight: fontWeight, color: foreground),
          ),
        ),
      ),
    );
  }
}

// ====== Panel Resize Handle ======================================================================

class const _VerticalResizeHandle({
  required final ValueChanged<double> onDragDelta,
  required final VoidCallback onDragEnd,
  required final VoidCallback onDoubleTap,
  required final ValueChanged<bool> onDragActiveChanged,
}) extends StatefulWidget {
  @override
  State<_VerticalResizeHandle> createState() => _VerticalResizeHandleState();
}

class _VerticalResizeHandleState extends State<_VerticalResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = _hovered || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: .opaque,
        onDoubleTap: widget.onDoubleTap,
        onHorizontalDragStart: (_) {
          setState(() => _dragging = true);
          widget.onDragActiveChanged(true);
        },
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) => _endDrag(),
        onHorizontalDragCancel: _endDrag,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: active ? 2.0 : 1.0,
            color: active ? colorScheme.primary : colorScheme.outlineVariant,
          ),
        ),
      ),
    );
  }

  void _endDrag() {
    if (_dragging) {
      setState(() => _dragging = false);
      widget.onDragActiveChanged(false);
      widget.onDragEnd();
    }
  }
}
