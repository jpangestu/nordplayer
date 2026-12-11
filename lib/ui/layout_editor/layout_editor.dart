import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar.dart';
import 'package:nordplayer/ui/layout_editor/right_bar.dart';
import 'package:nordplayer/ui/layout_editor/top_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

class const LayoutEditor({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends ConsumerState<LayoutEditor> {
  static const double _handleHitWidth = 7.0;
  static const double _halfHit = (_handleHitWidth + 1.0) / 2;
  static const double _minLeftBarWidth = 180.0;
  static const double _maxLeftBarWidth = 400.0;

  final FocusNode _canvasFocusNode = FocusNode(debugLabel: 'layout_editor_canvas');

  LayoutZone _activeZone = LayoutZone.shell;
  WindowSizePreset _windowSizePreset = WindowSizePreset.currentWindow;
  Size? _customWindowSize;
  MouseCursor? _cursorOverride;
  bool _isDraggingCanvasWidget = false;
  bool _isPreview = false;
  bool _showLeftBar = true;
  bool _showRightBar = true;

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
        zone: LayoutEditController(maxNestingDepth: zone.maxNestingDepth)
          ..enter(zone.configEntry(layoutConfig).value),
    };
    _viewportControllers = {for (final zone in LayoutZone.values) zone: CanvasViewportController()};
    final initialWidth = ref.read(appConfigProvider).layoutEditor.leftBarWidth.value;
    _leftBarWidth = ValueNotifier<double>(initialWidth.clamp(_minLeftBarWidth, _maxLeftBarWidth));
  }

  @override
  void dispose() {
    _canvasFocusNode.dispose();
    _leftBarWidth.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final viewport in _viewportControllers.values) {
      viewport.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleEditorKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (!HardwareKeyboard.instance.isControlPressed || isEditableTextFocused()) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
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

    return Focus(
      canRequestFocus: false,
      onKeyEvent: _handleEditorKeyEvent,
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
              final playerBarHeight = resolvePlayerBarHeight(shellRoot);
              final contentSize = switch (_activeZone) {
                LayoutZone.shell => simulatedWindowSize,
                LayoutZone.playerBar => Size(simulatedWindowSize.width, playerBarHeight),
              };
              final dirtyZones = {
                for (final zone in LayoutZone.values)
                  if ((_controllers[zone]!.draft ?? savedLayouts[zone]!) != savedLayouts[zone]!)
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
                        editController: activeController,
                        viewportController: _activeViewport,
                        windowSize: windowSize,
                        contentSize: contentSize,
                        windowSizePreset: _windowSizePreset,
                        customWindowSize: _customWindowSize,
                        onSelectWindowSizePreset: _selectWindowSizePreset,
                        onCustomWindowSizeChanged: _setCustomWindowSize,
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
                      onSelectZone: _selectZone,
                      controller: activeController,
                      isPreview: _isPreview,
                      showLeftBar: _showLeftBar,
                      showRightBar: _showRightBar,
                      onSave: () => _saveLayout(layoutConfig),
                      onRevert: () => activeController.push(currentLayout),
                      onTogglePreview: () => setState(() => _isPreview = !_isPreview),
                      onToggleLeftBar: () => setState(() => _showLeftBar = !_showLeftBar),
                      onToggleRightBar: () => setState(() => _showRightBar = !_showRightBar),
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
    );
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

  void _saveLayout(LayoutConfig layoutConfig) {
    final draft = _activeController.draft;
    if (draft == null) return;
    _activeZone.configEntry(layoutConfig).value = draft;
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
