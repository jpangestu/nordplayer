import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/routing/router.dart';
import 'package:nordplayer/ui/layout_editor/canvas.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar.dart';
import 'package:nordplayer/ui/layout_editor/right_bar.dart';
import 'package:nordplayer/ui/layout_editor/top_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

class const LayoutEditor({super.key, final String returnLocation = Routes.libraryView})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends ConsumerState<LayoutEditor> {
  static const double _handleHitWidth = 7.0;
  static const double _halfHit = (_handleHitWidth + 1.0) / 2;
  static const double _minLeftBarWidth = 180.0;
  static const double _maxLeftBarWidth = 400.0;
  static const Duration _savedFeedbackDuration = Duration(milliseconds: 1400);

  final FocusScopeNode _editorFocusScopeNode = FocusScopeNode(debugLabel: 'layout_editor_scope');
  final FocusNode _canvasFocusNode = FocusNode(debugLabel: 'layout_editor_canvas');

  LayoutZone _activeZone = LayoutZone.shell;
  WindowSizePreset _windowSizePreset = WindowSizePreset.currentWindow;
  Size? _customWindowSize;
  MouseCursor? _cursorOverride;
  bool _isDraggingCanvasWidget = false;
  bool _isPreview = false;
  bool _showLeftBar = true;
  bool _showRightBar = true;
  bool _justSaved = false;
  bool _isConfirmingClose = false;
  Timer? _savedFeedbackTimer;

  late final Map<LayoutZone, LayoutEditController> _controllers;
  late final Map<LayoutZone, CanvasViewportController> _viewportControllers;
  late final ValueNotifier<double> _leftBarWidth;

  LayoutEditController get _activeController => _controllers[_activeZone]!;
  CanvasViewportController get _activeViewport => _viewportControllers[_activeZone]!;

  @override
  void initState() {
    super.initState();
    final layoutConfig = ref.read(layoutConfigProvider);
    _controllers = {
      for (final zone in LayoutZone.values)
        zone:
            LayoutEditController(
                maxNestingDepth: zone.maxNestingDepth,
                requiredWidgetTypes: zone.requiredWidgetTypes,
              )
              ..enter(zone.configEntry(layoutConfig).value)
              ..addListener(_onControllerChanged),
    };
    _viewportControllers = {for (final zone in LayoutZone.values) zone: CanvasViewportController()};
    final initialWidth = ref.read(appConfigProvider).layoutEditor.leftBarWidth.value;
    _leftBarWidth = ValueNotifier<double>(initialWidth.clamp(_minLeftBarWidth, _maxLeftBarWidth));
  }

  @override
  void dispose() {
    _savedFeedbackTimer?.cancel();
    _editorFocusScopeNode.dispose();
    _canvasFocusNode.dispose();
    _leftBarWidth.dispose();
    for (final controller in _controllers.values) {
      controller.removeListener(_onControllerChanged);
      controller.dispose();
    }
    for (final viewport in _viewportControllers.values) {
      viewport.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleEditorKeyEvent(FocusNode _, KeyEvent event) {
    final isDown = event is KeyDownEvent;
    if (!isDown && event is! KeyRepeatEvent) return KeyEventResult.ignored;

    final keyboard = HardwareKeyboard.instance;
    final hasPrimaryModifier = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (!hasPrimaryModifier || keyboard.isAltPressed) return KeyEventResult.ignored;

    final isShift = keyboard.isShiftPressed;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.keyS && !isShift) {
      if (isDown) {
        if (isEditableTextFocused()) {
          // Unfocus first so the active field commits its pending edit before saving.
          FocusManager.instance.primaryFocus?.unfocus();
          Future.microtask(() {
            if (mounted) _saveAllLayouts(ref.read(layoutConfigProvider));
          });
        } else {
          _saveAllLayouts(ref.read(layoutConfigProvider));
        }
      }
      return KeyEventResult.handled;
    }

    if (isEditableTextFocused()) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.keyZ) {
      if (!_isPreview) {
        if (isShift) {
          if (_activeController.canRedo) _activeController.redo();
        } else {
          if (_activeController.canUndo) _activeController.undo();
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyY && !isShift) {
      if (!_isPreview && _activeController.canRedo) {
        _activeController.redo();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && !isShift) {
      if (isDown) setState(() => _isPreview = !_isPreview);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      if (isDown) {
        setState(() {
          if (isShift) {
            _showRightBar = !_showRightBar;
          } else {
            _showLeftBar = !_showLeftBar;
          }
        });
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _activeViewport.zoomIn();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract) {
      _activeViewport.zoomOut();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _activeViewport.fitToViewport();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      _activeViewport.zoomToActualSize();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleCanvasKeyEvent(FocusNode _, KeyEvent event) {
    if (_isPreview || event is! KeyDownEvent || isEditableTextFocused()) {
      return KeyEventResult.ignored;
    }

    final controller = _activeController;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      final selectedWidget = controller.selectedWidget;
      if (selectedWidget != null) {
        controller.selectNode(selectedWidget.group.id);
        return KeyEventResult.handled;
      }
      final root = controller.draft;
      final selectedNode = controller.selectedNode;
      if (root != null && selectedNode != null && selectedNode.id != root.id) {
        final parent = LayoutOps.parentOf(root, selectedNode.id);
        if (parent != null) {
          controller.selectNode(parent.id);
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      final selectedWidget = controller.selectedWidget;
      if (selectedWidget != null) {
        controller.removeWidget(selectedWidget.item.id);
        return KeyEventResult.handled;
      }
      final root = controller.draft;
      final selectedNode = controller.selectedNode;
      if (root != null && selectedNode != null && selectedNode.id != root.id) {
        controller.removeNode(selectedNode.id);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final editorConfig = ref.read(appConfigProvider).layoutEditor;
    ref.listen<double>(editorConfig.leftBarWidth.provider, (_, next) {
      final clamped = next.clamp(_minLeftBarWidth, _maxLeftBarWidth);
      if (_leftBarWidth.value != clamped) {
        _leftBarWidth.value = clamped;
      }
    });

    final layoutConfig = ref.read(layoutConfigProvider);
    final savedLayouts = {
      for (final zone in LayoutZone.values)
        zone: ref.watch(zone.configEntry(layoutConfig).provider),
    };
    final currentLayout = savedLayouts[_activeZone]!;
    final activeController = _activeController;
    final windowSize = MediaQuery.sizeOf(context);
    final simulatedWindowSize = _customWindowSize ?? _windowSizePreset.resolve(windowSize);

    return FocusScope(
      node: _editorFocusScopeNode,
      autofocus: true,
      onKeyEvent: _handleEditorKeyEvent,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!_editorFocusScopeNode.hasFocus) {
            _editorFocusScopeNode.requestFocus();
          }
        },
        child: MouseRegion(
          cursor: _cursorOverride ?? MouseCursor.defer,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: ValueListenableBuilder<LayoutEditState>(
              valueListenable: activeController,
              builder: (context, editState, _) {
                final root = editState.draft ?? currentLayout;
                final shellRoot =
                    _controllers[LayoutZone.shell]!.draft ?? savedLayouts[LayoutZone.shell]!;
                final titleBarRoot =
                    _controllers[LayoutZone.titleBar]!.draft ?? savedLayouts[LayoutZone.titleBar]!;
                final sidebarRoot =
                    _controllers[LayoutZone.sidebar]!.draft ?? savedLayouts[LayoutZone.sidebar]!;
                final playerBarRoot =
                    _controllers[LayoutZone.playerBar]!.draft ??
                    savedLayouts[LayoutZone.playerBar]!;
                final sidebarWidth = resolveSidebarWidth(shellRoot);
                final sidebarHeight = resolveSidebarHeight(shellRoot, simulatedWindowSize.height);
                final minSidebarHeight = resolveSidebarHeight(shellRoot, minSimulatedWindowHeight);
                final maxSidebarHeight = resolveSidebarHeight(shellRoot, maxSimulatedWindowHeight);
                final playerBarHeight = resolvePlayerBarHeight(shellRoot);
                final contentSize = switch (_activeZone) {
                  LayoutZone.shell => simulatedWindowSize,
                  LayoutZone.titleBar => Size(simulatedWindowSize.width, defaultTitleBarHeight),
                  LayoutZone.sidebar => Size(sidebarWidth, sidebarHeight),
                  LayoutZone.playerBar => Size(simulatedWindowSize.width, playerBarHeight),
                };
                final dirtyZones = {
                  for (final zone in LayoutZone.values)
                    if ((_controllers[zone]!.draft ?? savedLayouts[zone]!) != savedLayouts[zone]!)
                      zone,
                };
                final nonDefaultZones = {
                  for (final zone in LayoutZone.values)
                    if ((_controllers[zone]!.draft ?? savedLayouts[zone]!) !=
                        zone.configEntry(layoutConfig).defaultValue)
                      zone,
                };

                final leftBar = _showLeftBar
                    ? RepaintBoundary(
                        child: EditorLeftBar(
                          zone: _activeZone,
                          root: root,
                          controller: activeController,
                          selectedNodeId: editState.selectedNode?.id,
                          selectedWidgetId: editState.selectedWidget?.item.id,
                          onCursorOverrideChanged: _setCursorOverride,
                          isDraggingCanvasWidget: _isDraggingCanvasWidget,
                          isPreview: _isPreview,
                        ),
                      )
                    : null;
                final canvas = Expanded(
                  child: RepaintBoundary(
                    child: Focus(
                      focusNode: _canvasFocusNode,
                      autofocus: true,
                      onKeyEvent: _handleCanvasKeyEvent,
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) {
                          if (!_canvasFocusNode.hasFocus) {
                            _canvasFocusNode.requestFocus();
                          }
                        },
                        child: EditorCanvas(
                          zone: _activeZone,
                          root: root,
                          titleBarRoot: titleBarRoot,
                          sidebarRoot: sidebarRoot,
                          playerBarRoot: playerBarRoot,
                          editController: activeController,
                          viewportController: _activeViewport,
                          windowSize: windowSize,
                          contentSize: contentSize,
                          minContentHeight: _activeZone == LayoutZone.sidebar
                              ? minSidebarHeight
                              : minSimulatedWindowHeight,
                          maxContentHeight: _activeZone == LayoutZone.sidebar
                              ? maxSidebarHeight
                              : maxSimulatedWindowHeight,
                          resolveOptionSize: _activeZone == LayoutZone.sidebar
                              ? (base) =>
                                    Size(sidebarWidth, resolveSidebarHeight(shellRoot, base.height))
                              : null,
                          windowSizePreset: _windowSizePreset,
                          customWindowSize: _customWindowSize,
                          onSelectWindowSizePreset: _selectWindowSizePreset,
                          onCustomWindowSizeChanged: _setCustomWindowSize,
                          onWindowSizeResized: (size) =>
                              _resizeWindowSize(size, simulatedWindowSize, sidebarHeight),
                          isPreview: _isPreview,
                          isDraggingCanvasWidget: _isDraggingCanvasWidget,
                          onCursorOverrideChanged: _setCursorOverride,
                          onWidgetDragChanged: _setDraggingCanvasWidget,
                        ),
                      ),
                    ),
                  ),
                );
                final rightBar = _showRightBar
                    ? RepaintBoundary(
                        child: EditorRightBar(
                          zone: _activeZone,
                          root: root,
                          selectedNode: editState.selectedNode,
                          selectedWidget: editState.selectedWidget,
                          controller: activeController,
                          isPreview: _isPreview,
                        ),
                      )
                    : null;
                final resizeHandle = _showLeftBar
                    ? _VerticalResizeHandle(
                        onDragDelta: _resizeLeft,
                        onDragEnd: () => _commitLeftBarWidth(editorConfig),
                        onDoubleTap: () => _resetLeftBarWidth(editorConfig),
                        onDragActiveChanged: (active) =>
                            _setCursorOverride(active ? SystemMouseCursors.resizeColumn : null),
                      )
                    : null;

                return Column(
                  children: [
                    RepaintBoundary(
                      child: EditorTopBar(
                        activeZone: _activeZone,
                        dirtyZones: dirtyZones,
                        nonDefaultZones: nonDefaultZones,
                        justSaved: _justSaved,
                        onSelectZone: _selectZone,
                        controller: activeController,
                        isPreview: _isPreview,
                        showLeftBar: _showLeftBar,
                        showRightBar: _showRightBar,
                        onSave: () => _saveAllLayouts(layoutConfig),
                        onRevert: () => activeController.push(currentLayout),
                        onResetZoneToDefault: (zone) => _resetZoneToDefault(layoutConfig, zone),
                        onTogglePreview: () => setState(() => _isPreview = !_isPreview),
                        onToggleLeftBar: () => setState(() => _showLeftBar = !_showLeftBar),
                        onToggleRightBar: () => setState(() => _showRightBar = !_showRightBar),
                        onClose: () => _handleClose(layoutConfig),
                      ),
                    ),
                    Expanded(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _leftBarWidth,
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
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<LayoutZone> _dirtyZones(LayoutConfig layoutConfig) => [
    for (final zone in LayoutZone.values)
      if ((_controllers[zone]!.draft ?? zone.configEntry(layoutConfig).value) !=
          zone.configEntry(layoutConfig).value)
        zone,
  ];

  void _onControllerChanged() {
    if (!_justSaved) return;
    if (_dirtyZones(ref.read(layoutConfigProvider)).isEmpty) return;
    _savedFeedbackTimer?.cancel();
    _savedFeedbackTimer = null;
    if (mounted) setState(() => _justSaved = false);
  }

  void _selectZone(LayoutZone zone) {
    if (_activeZone == zone) return;
    setState(() {
      _activeZone = zone;
      _isDraggingCanvasWidget = false;
      _cursorOverride = null;
    });
  }

  void _selectWindowSizePreset(WindowSizePreset preset) {
    if (_customWindowSize == null && _windowSizePreset == preset) return;
    for (final viewport in _viewportControllers.values) {
      viewport.requestFit();
    }
    setState(() {
      _windowSizePreset = preset;
      _customWindowSize = null;
    });
  }

  void _setCustomWindowSize(Size size) {
    if (_customWindowSize == size) return;
    for (final viewport in _viewportControllers.values) {
      viewport.requestFit();
    }
    setState(() => _customWindowSize = size);
  }

  void _resizeWindowSize(
    Size nextContentSize,
    Size currentSimulatedWindowSize,
    double currentSidebarHeight,
  ) {
    final nextWindowSize = switch (_activeZone) {
      LayoutZone.shell => nextContentSize,
      LayoutZone.sidebar => Size(
        currentSimulatedWindowSize.width,
        (currentSimulatedWindowSize.height + (nextContentSize.height - currentSidebarHeight))
            .clamp(minSimulatedWindowHeight, maxSimulatedWindowHeight)
            .toDouble(),
      ),
      LayoutZone.titleBar ||
      LayoutZone.playerBar => Size(nextContentSize.width, currentSimulatedWindowSize.height),
    };
    if (_customWindowSize == nextWindowSize) return;
    for (final entry in _viewportControllers.entries) {
      if (entry.key != _activeZone) {
        entry.value.requestFit();
      }
    }
    setState(() => _customWindowSize = nextWindowSize);
  }

  void _saveAllLayouts(LayoutConfig layoutConfig) {
    var savedAny = false;
    for (final zone in LayoutZone.values) {
      final draft = _controllers[zone]!.draft;
      if (draft == null) continue;
      final entry = zone.configEntry(layoutConfig);
      if (draft == entry.value) continue;
      if (draft == entry.defaultValue) {
        entry.reset();
      } else {
        entry.value = draft;
      }
      savedAny = true;
    }
    if (savedAny) {
      _triggerSavedFeedback();
    }
  }

  void _triggerSavedFeedback() {
    _savedFeedbackTimer?.cancel();
    if (mounted) setState(() => _justSaved = true);
    _savedFeedbackTimer = Timer(_savedFeedbackDuration, () {
      _savedFeedbackTimer = null;
      if (mounted && _justSaved) setState(() => _justSaved = false);
    });
  }

  void _resetZoneToDefault(LayoutConfig layoutConfig, LayoutZone zone) {
    final defaultLayout = zone.configEntry(layoutConfig).defaultValue;
    final controller = _controllers[zone]!;
    if (controller.draft == defaultLayout) return;
    controller.push(defaultLayout);
    if (zone != _activeZone && mounted) {
      setState(() {});
    }
  }

  Future<void> _handleClose(LayoutConfig layoutConfig) async {
    if (_isConfirmingClose) return;
    final dirtyZones = _dirtyZones(layoutConfig);
    if (dirtyZones.isEmpty) {
      context.go(widget.returnLocation);
      return;
    }

    _isConfirmingClose = true;
    final action = await showDialog<_UnsavedCloseAction>(
      context: context,
      builder: (_) => _UnsavedChangesDialog(dirtyZones: dirtyZones),
    );
    _isConfirmingClose = false;
    if (!mounted || action == null || action == _UnsavedCloseAction.cancel) return;

    if (action == _UnsavedCloseAction.saveAndClose) {
      _saveAllLayouts(layoutConfig);
    }
    context.go(widget.returnLocation);
  }

  void _setCursorOverride(MouseCursor? cursor) {
    if (_cursorOverride != cursor && mounted) {
      setState(() => _cursorOverride = cursor);
    }
  }

  void _setDraggingCanvasWidget(bool dragging) {
    if (_isDraggingCanvasWidget != dragging && mounted) {
      setState(() => _isDraggingCanvasWidget = dragging);
    }
  }

  void _resizeLeft(double deltaDx) {
    final next = (_leftBarWidth.value + deltaDx).clamp(_minLeftBarWidth, _maxLeftBarWidth);
    if (next != _leftBarWidth.value) {
      _leftBarWidth.value = next;
    }
  }

  void _commitLeftBarWidth(LayoutEditorConfig config) {
    if (config.leftBarWidth.value != _leftBarWidth.value) {
      config.leftBarWidth.value = _leftBarWidth.value;
    }
  }

  void _resetLeftBarWidth(LayoutEditorConfig config) {
    config.leftBarWidth.reset();
    _leftBarWidth.value = config.leftBarWidth.value.clamp(_minLeftBarWidth, _maxLeftBarWidth);
  }
}

enum _UnsavedCloseAction { saveAndClose, discard, cancel }

class const _UnsavedChangesDialog({required final List<LayoutZone> dirtyZones})
    extends StatelessWidget {
  String _formatZoneList() {
    final labels = [for (final zone in dirtyZones) zone.label];
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels[0]} and ${labels[1]}';
    return '${labels.sublist(0, labels.length - 1).join(', ')}, and ${labels.last}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final zoneSummary = _formatZoneList();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.triangleAlert, size: 16, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    'Unsaved changes',
                    style: TextStyle(
                      fontFamily: 'inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'You have unsaved changes in $zoneSummary. Save them before closing?',
                style: TextStyle(
                  fontFamily: 'inter',
                  fontSize: 12.5,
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
                    fontWeight: FontWeight.w600,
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
}

class const _DialogActionButton({
  required final String label,
  required final Color foreground,
  required final Color hoverColor,
  required final VoidCallback onPressed,
  final Color background = Colors.transparent,
  final Color? borderColor,
  final FontWeight fontWeight = FontWeight.w500,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: borderColor != null ? BorderSide(color: borderColor!) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: hoverColor,
        splashColor: hoverColor,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'inter',
              fontSize: 12,
              fontWeight: fontWeight,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}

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

  void _endDrag() {
    if (_dragging) {
      setState(() => _dragging = false);
      widget.onDragActiveChanged(false);
      widget.onDragEnd();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = _hovered || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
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
}
