import 'dart:async';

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
  static const Duration _statusDuration = Duration(milliseconds: 2800);
  static const Duration _errorStatusDuration = Duration(milliseconds: 4200);

  final FocusScopeNode _editorFocusScopeNode = FocusScopeNode(debugLabel: 'layout_editor_scope');
  final FocusNode _canvasFocusNode = FocusNode(debugLabel: 'layout_editor_canvas');

  LayoutZone _activeZone = .shell;
  WindowSizePreset _windowSizePreset = .currentWindow;
  Size? _customWindowSize;
  MouseCursor? _cursorOverride;
  bool _isDraggingRemovable = false;
  bool _isPreview = false;
  EditorLeftPanel? _activeLeftPanel = .tree;
  EditorLeftPanel _lastLeftPanel = .tree;
  bool _showRightBar = true;
  bool _justSaved = false;
  bool _isConfirmingClose = false;
  Timer? _savedFeedbackTimer;
  EditorStatusMessage? _statusMessage;
  Timer? _statusTimer;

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
        zone: LayoutEditController(
          initialRoot: zone.configEntry(layoutConfig).value,
          requiredWidgetTypes: zone.requiredWidgetTypes,
        )..addListener(_onControllerChanged),
    };
    _viewportControllers = {for (final zone in LayoutZone.values) zone: CanvasViewportController()};
    final initialWidth = ref.read(appConfigProvider).layoutEditor.leftBarWidth.value;
    _leftBarWidth = ValueNotifier<double>(initialWidth.clamp(_minLeftBarWidth, _maxLeftBarWidth));
  }

  @override
  void dispose() {
    _savedFeedbackTimer?.cancel();
    _statusTimer?.cancel();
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
            if (mounted) _saveAllLayouts(ref.read(layoutConfigProvider));
          });
        } else {
          _saveAllLayouts(ref.read(layoutConfigProvider));
        }
      }
      return .handled;
    }

    if (isEditableTextFocused()) return .ignored;

    if (key == .keyZ) {
      if (!_isPreview) {
        if (isShift) {
          if (_activeController.canRedo) _activeController.redo();
        } else {
          if (_activeController.canUndo) _activeController.undo();
        }
      }
      return .handled;
    }
    if (key == .keyY && !isShift) {
      if (!_isPreview && _activeController.canRedo) {
        _activeController.redo();
      }
      return .handled;
    }
    if (key == .keyP && !isShift) {
      if (isDown) setState(() => _isPreview = !_isPreview);
      return .handled;
    }
    if (key == .keyB) {
      if (isDown) {
        setState(() {
          if (isShift) {
            _showRightBar = !_showRightBar;
          } else {
            _activeLeftPanel = _activeLeftPanel == null ? _lastLeftPanel : null;
          }
        });
      }
      return .handled;
    }

    if (key == .equal || key == .add || key == .numpadAdd) {
      _activeViewport.zoomIn();
      return .handled;
    }
    if (key == .minus || key == .numpadSubtract) {
      _activeViewport.zoomOut();
      return .handled;
    }
    if (key == .digit0 || key == .numpad0) {
      _activeViewport.fitToViewport();
      return .handled;
    }
    if (key == .digit1 || key == .numpad1) {
      _activeViewport.zoomToActualSize();
      return .handled;
    }
    return .ignored;
  }

  KeyEventResult _handleCanvasKeyEvent(FocusNode _, KeyEvent event) {
    if (_isPreview || event is! KeyDownEvent || isEditableTextFocused()) {
      return .ignored;
    }

    final controller = _activeController;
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

  @override
  Widget build(BuildContext context) {
    final appConfig = ref.read(appConfigProvider);
    final editorConfig = appConfig.layoutEditor;
    ref.listen<double>(editorConfig.leftBarWidth.provider, (_, next) {
      final clamped = next.clamp(_minLeftBarWidth, _maxLeftBarWidth);
      if (_leftBarWidth.value != clamped) {
        _leftBarWidth.value = clamped;
      }
    });

    final useStaticTheme = ref.watch(editorConfig.useStaticTheme.provider);
    final themeMode = ref.watch(appConfig.themeMode.provider);
    final staticTheme = useStaticTheme ? ref.watch(staticThemeProvider) : null;
    final editorTheme =
        staticTheme?.resolveLocalizedThemeData(context, themeMode) ?? Theme.of(context);

    final layoutConfig = ref.read(layoutConfigProvider);
    final savedLayouts = {
      for (final zone in LayoutZone.values)
        zone: ref.watch(zone.configEntry(layoutConfig).provider),
    };
    final currentLayout = savedLayouts[_activeZone]!;
    final activeController = _activeController;
    final windowSize = MediaQuery.sizeOf(context);
    final simulatedWindowSize = _customWindowSize ?? _windowSizePreset.resolve(windowSize);

    return AnimatedTheme(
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
          child: MouseRegion(
            cursor: _cursorOverride ?? MouseCursor.defer,
            child: Material(
              child: ValueListenableBuilder<LayoutEditState>(
                valueListenable: activeController,
                builder: (context, editState, _) {
                  final root = editState.draft;
                  final shellRoot = _controllers[LayoutZone.shell]!.draft;
                  final titleBarRoot = _controllers[LayoutZone.titleBar]!.draft;
                  final sidebarRoot = _controllers[LayoutZone.sidebar]!.draft;
                  final playerBarRoot = _controllers[LayoutZone.playerBar]!.draft;
                  final sidebarWidth = resolveSidebarWidth(shellRoot);
                  final sidebarHeight = resolveSidebarHeight(shellRoot, simulatedWindowSize.height);
                  final minSidebarHeight = resolveSidebarHeight(
                    shellRoot,
                    minSimulatedWindowHeight,
                  );
                  final maxSidebarHeight = resolveSidebarHeight(
                    shellRoot,
                    maxSimulatedWindowHeight,
                  );
                  final playerBarHeight = resolvePlayerBarHeight(shellRoot);
                  final contentSize = switch (_activeZone) {
                    .shell || .nowPlaying => simulatedWindowSize,
                    .titleBar => Size(simulatedWindowSize.width, defaultTitleBarHeight),
                    .sidebar => Size(sidebarWidth, sidebarHeight),
                    .playerBar => Size(simulatedWindowSize.width, playerBarHeight),
                  };
                  final canResizeWidth = _activeZone != .sidebar;
                  final canResizeHeight =
                      _activeZone == .shell ||
                      _activeZone == .nowPlaying ||
                      (_activeZone == .sidebar && maxSidebarHeight > minSidebarHeight);
                  final minContentHeight = _activeZone == .sidebar
                      ? minSidebarHeight
                      : minSimulatedWindowHeight;
                  final maxContentHeight = _activeZone == .sidebar
                      ? maxSidebarHeight
                      : maxSimulatedWindowHeight;
                  final dirtyZones = _dirtyZones(layoutConfig);
                  final nonDefaultZones = {
                    for (final zone in LayoutZone.values)
                      if (_controllers[zone]!.draft != zone.configEntry(layoutConfig).defaultValue)
                        zone,
                  };

                  final leftBar = _activeLeftPanel != null
                      ? RepaintBoundary(
                          child: EditorLeftBar(
                            activePanel: _activeLeftPanel!,
                            zone: _activeZone,
                            root: root,
                            controller: activeController,
                            selectedNodeId: editState.selectedNode.id,
                            selectedWidgetId: editState.selectedWidget?.item.id,
                            onCursorOverrideChanged: _setCursorOverride,
                            onRemovableDragChanged: _setDraggingRemovable,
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
                          behavior: .translucent,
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
                            contentSize: contentSize,
                            minContentHeight: minContentHeight,
                            maxContentHeight: maxContentHeight,
                            onContentSizeResized: (size) => _updateWindowSizeFromContent(
                              size,
                              simulatedWindowSize,
                              sidebarHeight,
                            ),
                            isPreview: _isPreview,
                            isDraggingRemovable: _isDraggingRemovable,
                            onCursorOverrideChanged: _setCursorOverride,
                            onRemovableDragChanged: _setDraggingRemovable,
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
                  final resizeHandle = _activeLeftPanel != null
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
                          onSave: () => _saveAllLayouts(layoutConfig),
                          onRevert: () => activeController.push(currentLayout),
                          onResetZoneToDefault: (zone) => _resetZoneToDefault(layoutConfig, zone),
                          onTogglePreview: () => setState(() => _isPreview = !_isPreview),
                          onClose: () => _handleClose(layoutConfig, editorTheme),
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
                      RepaintBoundary(
                        child: EditorBottomBar(
                          activeZone: _activeZone,
                          activeLeftPanel: _activeLeftPanel,
                          onToggleLeftPanel: _toggleLeftPanel,
                          showRightBar: _showRightBar,
                          onToggleRightBar: () => setState(() => _showRightBar = !_showRightBar),
                          viewportController: _activeViewport,
                          windowSize: windowSize,
                          contentSize: contentSize,
                          fixedWidth: canResizeWidth ? null : contentSize.width,
                          fixedHeight: canResizeHeight ? null : contentSize.height,
                          resolveOptionSize: _activeZone == .sidebar
                              ? (base) =>
                                    Size(sidebarWidth, resolveSidebarHeight(shellRoot, base.height))
                              : null,
                          windowSizePreset: _windowSizePreset,
                          customWindowSize: _customWindowSize,
                          onSelectWindowSizePreset: _selectWindowSizePreset,
                          isPreview: _isPreview,
                          useStaticTheme: useStaticTheme,
                          onToggleStaticTheme: () =>
                              editorConfig.useStaticTheme.value = !useStaticTheme,
                          onCopyZoneJson: () => unawaited(_copyActiveZoneJson()),
                          onPasteZoneJson: () => unawaited(_pasteActiveZoneJson()),
                          onCopyAllZonesJson: () => unawaited(_copyAllZonesJson()),
                          onPasteAllZonesJson: () => unawaited(_pasteAllZonesJson()),
                          statusMessage: _statusMessage,
                          onDismissStatus: _clearStatus,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Set<LayoutZone> _dirtyZones(LayoutConfig layoutConfig) => {
    for (final zone in LayoutZone.values)
      if (_controllers[zone]!.draft != zone.configEntry(layoutConfig).value) zone,
  };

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
      _isDraggingRemovable = false;
      _cursorOverride = null;
    });
  }

  void _toggleLeftPanel(EditorLeftPanel panel) {
    setState(() {
      if (_activeLeftPanel == panel) {
        _activeLeftPanel = null;
      } else {
        _activeLeftPanel = panel;
        _lastLeftPanel = panel;
      }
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

  void _updateWindowSizeFromContent(
    Size nextContentSize,
    Size currentSimulatedWindowSize,
    double currentSidebarHeight,
  ) {
    final nextWindowSize = switch (_activeZone) {
      .shell || .nowPlaying => nextContentSize,
      .sidebar => Size(
        currentSimulatedWindowSize.width,
        (currentSimulatedWindowSize.height + (nextContentSize.height - currentSidebarHeight))
            .clamp(minSimulatedWindowHeight, maxSimulatedWindowHeight)
            .toDouble(),
      ),
      .titleBar || .playerBar => Size(nextContentSize.width, currentSimulatedWindowSize.height),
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

  Future<void> _handleClose(LayoutConfig layoutConfig, ThemeData dialogTheme) async {
    if (_isConfirmingClose) return;
    final dirtyZones = _dirtyZones(layoutConfig).toList();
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
      _saveAllLayouts(layoutConfig);
    }
    context.go(widget.returnLocation);
  }

  Future<void> _copyActiveZoneJson() async {
    final zone = _activeZone;
    final json = encodeZoneLayoutJson(_controllers[zone]!.draft);
    await Clipboard.setData(ClipboardData(text: json));
    _showStatus('Copied ${zone.label} JSON');
  }

  Future<void> _pasteActiveZoneJson() async {
    if (_isPreview) return;
    final zone = _activeZone;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final result = decodeZoneLayoutJson(zone, data?.text ?? '');
    if (result.error != null || result.node == null) {
      _showStatus(result.error ?? 'Invalid layout JSON', isError: true);
      return;
    }
    final controller = _controllers[zone]!;
    if (controller.draft == result.node) {
      _showStatus('${zone.label} layout is already identical');
      return;
    }
    controller.push(result.node!);
    _showStatus('Pasted ${zone.label} JSON (Ctrl+Z to undo)');
  }

  Future<void> _copyAllZonesJson() async {
    final layouts = {for (final zone in LayoutZone.values) zone: _controllers[zone]!.draft};
    await Clipboard.setData(ClipboardData(text: encodeAllZonesLayoutJson(layouts)));
    _showStatus('Copied all ${LayoutZone.values.length} zones as JSON');
  }

  Future<void> _pasteAllZonesJson() async {
    if (_isPreview) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final result = decodeAllZonesLayoutJson(data?.text ?? '');
    if (result.error != null || result.layouts == null) {
      _showStatus(result.error ?? 'Invalid layout JSON', isError: true);
      return;
    }
    var updated = 0;
    for (final entry in result.layouts!.entries) {
      final controller = _controllers[entry.key]!;
      if (controller.draft != entry.value) {
        controller.push(entry.value);
        updated++;
      }
    }
    if (updated == 0) {
      _showStatus('All pasted zones are already identical');
      return;
    }
    final plural = updated == 1 ? 'zone' : 'zones';
    _showStatus('Pasted $updated $plural (Ctrl+Z per zone to undo)');
  }

  void _showStatus(String text, {bool isError = false}) {
    _statusTimer?.cancel();
    if (!mounted) return;
    setState(() => _statusMessage = EditorStatusMessage(text: text, isError: isError));
    _statusTimer = Timer(isError ? _errorStatusDuration : _statusDuration, _clearStatus);
  }

  void _clearStatus() {
    _statusTimer?.cancel();
    _statusTimer = null;
    if (mounted && _statusMessage != null) {
      setState(() => _statusMessage = null);
    }
  }

  void _setCursorOverride(MouseCursor? cursor) {
    if (_cursorOverride != cursor && mounted) {
      setState(() => _cursorOverride = cursor);
    }
  }

  void _setDraggingRemovable(bool dragging) {
    if (_isDraggingRemovable != dragging && mounted) {
      setState(() => _isDraggingRemovable = dragging);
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
}
