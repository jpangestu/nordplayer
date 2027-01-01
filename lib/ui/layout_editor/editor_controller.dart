import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

// ====== Session Models ===========================================================================

/// Panels hosted in the layout editor's left dock.
enum EditorLeftPanel({required final String label, required final IconData icon}) {
  tree(label: 'Tree', icon: LucideIcons.listTree),
  widgets(label: 'Widgets', icon: editorWidgetIcon),
}

/// Simulated window dimensions for the layout editor canvas.
enum WindowSizePreset({required final String label, required final Size? size}) {
  currentWindow(label: 'Current Window', size: null),
  minimum(label: 'Minimum', size: Size(640, 480)),
  defaultWindow(label: 'Default', size: Size(1080, 720)),
  fhd(label: '1080p', size: Size(1920, 1080)),
  qhd(label: '1440p', size: Size(2560, 1440));

  Size resolve(Size windowSize) => size ?? windowSize;
}

/// Transient feedback shown on the left side of the layout editor bottom bar.
@immutable
class const EditorStatusMessage({required final String text, final bool isError = false});

/// Derived frame dimensions and resize capabilities for the active layout zone.
@immutable
class const CanvasFrameMetrics({
  required final Size simulatedWindowSize,
  required final Size contentSize,
  required final bool canResizeWidth,
  required final bool canResizeHeight,
  required final double minContentHeight,
  required final double maxContentHeight,
});

// ====== Editor Controller & Scope ================================================================

/// Feature-local session controller for `LayoutEditor`.
///
/// Owns ephemeral editor state (active zone, per-zone [LayoutEditController]s and
/// [CanvasViewportController]s, dock panel visibility, simulated window dimensions, cursor/drag
/// overlays, and transient feedback) so sibling editor panels read from [LayoutEditorScope]
/// instead of prop-drilling through the coordinator.
class LayoutEditorController({
  required final LayoutConfig _layoutConfig,
  required final LayoutEditorConfig _editorConfig,
}) extends ChangeNotifier {
  this {
    _controllers = {
      for (final zone in LayoutZone.values)
        zone: LayoutEditController(
          initialRoot: zone.configEntry(_layoutConfig).value,
          requiredWidgetTypes: zone.requiredWidgetTypes,
        )..addListener(_onZoneControllerChanged),
    };
    _viewportControllers = {for (final zone in LayoutZone.values) zone: CanvasViewportController()};
    leftBarWidth = ValueNotifier<double>(
      _editorConfig.leftBarWidth.value.clamp(minLeftBarWidth, maxLeftBarWidth),
    );
  }

  static const double minLeftBarWidth = 180.0;
  static const double maxLeftBarWidth = 400.0;
  static const Duration _savedFeedbackDuration = Duration(milliseconds: 1400);
  static const Duration _statusDuration = Duration(milliseconds: 2800);
  static const Duration _errorStatusDuration = Duration(milliseconds: 4200);

  late final Map<LayoutZone, LayoutEditController> _controllers;
  late final Map<LayoutZone, CanvasViewportController> _viewportControllers;
  late final ValueNotifier<double> leftBarWidth;
  final ValueNotifier<MouseCursor?> cursorOverride = ValueNotifier<MouseCursor?>(null);
  final ValueNotifier<bool> isDraggingRemovable = ValueNotifier<bool>(false);
  final ValueNotifier<bool> justSaved = ValueNotifier<bool>(false);
  final ValueNotifier<EditorStatusMessage?> statusMessage = ValueNotifier<EditorStatusMessage?>(
    null,
  );

  LayoutZone _activeZone = .shell;
  WindowSizePreset _windowSizePreset = .currentWindow;
  Size? _customWindowSize;
  bool _isPreview = false;
  EditorLeftPanel? _activeLeftPanel = .tree;
  EditorLeftPanel _lastLeftPanel = .tree;
  bool _showRightBar = true;
  Timer? _savedFeedbackTimer;
  Timer? _statusTimer;
  bool _disposed = false;

  LayoutZone get activeZone => _activeZone;
  LayoutEditController get activeController => _controllers[_activeZone]!;
  CanvasViewportController get activeViewport => _viewportControllers[_activeZone]!;
  WindowSizePreset get windowSizePreset => _windowSizePreset;
  Size? get customWindowSize => _customWindowSize;
  bool get isPreview => _isPreview;
  EditorLeftPanel? get activeLeftPanel => _activeLeftPanel;
  bool get showRightBar => _showRightBar;

  LayoutNode draftOf(LayoutZone zone) => _controllers[zone]!.draft;

  Set<LayoutZone> get dirtyZones => {
    for (final zone in LayoutZone.values)
      if (_controllers[zone]!.draft != zone.configEntry(_layoutConfig).value) zone,
  };

  Set<LayoutZone> get nonDefaultZones => {
    for (final zone in LayoutZone.values)
      if (_controllers[zone]!.draft != zone.configEntry(_layoutConfig).defaultValue) zone,
  };

  /// Computes the simulated window dimensions, active zone content size, and resize constraints
  /// for the given host [windowSize].
  CanvasFrameMetrics resolveFrameMetrics(Size windowSize) {
    final simulatedWindowSize = _customWindowSize ?? _windowSizePreset.resolve(windowSize);
    return switch (_activeZone) {
      .sidebar => _resolveSidebarMetrics(simulatedWindowSize),
      .shell || .nowPlaying => _windowFrameMetrics(
        simulatedWindowSize,
        contentSize: simulatedWindowSize,
        canResizeHeight: true,
      ),
      .titleBar => _windowFrameMetrics(
        simulatedWindowSize,
        contentSize: Size(simulatedWindowSize.width, defaultTitleBarHeight),
      ),
      .playerBar => _windowFrameMetrics(
        simulatedWindowSize,
        contentSize: Size(simulatedWindowSize.width, resolvePlayerBarHeight(draftOf(.shell))),
      ),
    };
  }

  /// Resolves the preview dimensions displayed for [option] in the bottom-bar window-size menu.
  Size resolvePresetOptionSize(WindowSizePreset option, Size windowSize) {
    final base = option.resolve(windowSize);
    return switch (_activeZone) {
      .shell || .nowPlaying => base,
      .titleBar => Size(base.width, defaultTitleBarHeight),
      .playerBar => Size(base.width, resolvePlayerBarHeight(draftOf(.shell))),
      .sidebar => Size(
        resolveSidebarWidth(draftOf(.shell)),
        resolveSidebarHeight(draftOf(.shell), base.height),
      ),
    };
  }

  void selectZone(LayoutZone zone) {
    if (_activeZone == zone) return;
    _activeZone = zone;
    isDraggingRemovable.value = false;
    cursorOverride.value = null;
    notifyListeners();
  }

  void togglePreview() {
    _isPreview = !_isPreview;
    notifyListeners();
  }

  void toggleStaticTheme() {
    _editorConfig.useStaticTheme.value = !_editorConfig.useStaticTheme.value;
  }

  /// Toggles [panel] in the left dock, or toggles the dock open/closed using the last active panel
  /// when [panel] is omitted.
  void toggleLeftPanel([EditorLeftPanel? panel]) {
    if (panel == null) {
      _activeLeftPanel = _activeLeftPanel == null ? _lastLeftPanel : null;
    } else if (_activeLeftPanel == panel) {
      _activeLeftPanel = null;
    } else {
      _activeLeftPanel = panel;
      _lastLeftPanel = panel;
    }
    notifyListeners();
  }

  void toggleRightBar() {
    _showRightBar = !_showRightBar;
    notifyListeners();
  }

  void selectWindowSizePreset(WindowSizePreset preset) {
    if (_customWindowSize == null && _windowSizePreset == preset) return;
    for (final viewport in _viewportControllers.values) {
      viewport.requestFit();
    }
    _windowSizePreset = preset;
    _customWindowSize = null;
    notifyListeners();
  }

  void updateWindowSizeFromContent(Size nextContentSize, Size windowSize) {
    final metrics = resolveFrameMetrics(windowSize);
    final currentSim = metrics.simulatedWindowSize;
    final nextWindowSize = switch (_activeZone) {
      .shell || .nowPlaying => nextContentSize,
      .sidebar => Size(
        currentSim.width,
        (currentSim.height + (nextContentSize.height - metrics.contentSize.height))
            .clamp(minSimulatedWindowHeight, maxSimulatedWindowHeight)
            .toDouble(),
      ),
      .titleBar || .playerBar => Size(nextContentSize.width, currentSim.height),
    };
    if (_customWindowSize == nextWindowSize) return;
    for (final entry in _viewportControllers.entries) {
      if (entry.key != _activeZone) {
        entry.value.requestFit();
      }
    }
    _customWindowSize = nextWindowSize;
    notifyListeners();
  }

  /// Persists every dirty zone draft to [LayoutConfig]. Returns `true` if any zone was saved.
  bool saveAllLayouts() {
    var savedAny = false;
    for (final zone in LayoutZone.values) {
      final draft = _controllers[zone]!.draft;
      final entry = zone.configEntry(_layoutConfig);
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
      if (!_disposed) notifyListeners();
    }
    return savedAny;
  }

  void revertActiveZone() {
    activeController.push(_activeZone.configEntry(_layoutConfig).value);
  }

  void resetZoneToDefault(LayoutZone zone) {
    final defaultLayout = zone.configEntry(_layoutConfig).defaultValue;
    final controller = _controllers[zone]!;
    if (controller.draft == defaultLayout) return;
    controller.push(defaultLayout);
    if (zone != _activeZone) {
      notifyListeners();
    }
  }

  /// Notifies session listeners when persisted layouts change externally.
  void notifySavedLayoutsChanged() {
    if (!_disposed) notifyListeners();
  }

  /// Serializes the active zone's draft as pretty-printed JSON.
  String encodeActiveZoneJson() => encodeZoneLayoutJson(draftOf(_activeZone));

  /// Parses, validates, and applies [raw] JSON to the active zone, updating [statusMessage].
  bool applyActiveZoneJson(String raw) {
    if (_isPreview) return false;
    final zone = _activeZone;
    final result = decodeZoneLayoutJson(zone, raw);
    if (result.error != null || result.node == null) {
      showStatus(result.error ?? 'Invalid layout JSON', isError: true);
      return false;
    }
    final controller = _controllers[zone]!;
    if (controller.draft == result.node) {
      showStatus('${zone.label} layout is already identical');
      return false;
    }
    controller.push(result.node!);
    showStatus('Pasted ${zone.label} JSON (Ctrl+Z to undo)');
    return true;
  }

  /// Serializes every zone's draft as a single JSON bundle.
  String encodeAllZonesJson() =>
      encodeAllZonesLayoutJson({for (final zone in LayoutZone.values) zone: draftOf(zone)});

  /// Parses, validates, and applies an all-zones JSON bundle, updating [statusMessage].
  bool applyAllZonesJson(String raw) {
    if (_isPreview) return false;
    final result = decodeAllZonesLayoutJson(raw);
    if (result.error != null || result.layouts == null) {
      showStatus(result.error ?? 'Invalid layout JSON', isError: true);
      return false;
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
      showStatus('All pasted zones are already identical');
      return false;
    }
    if (!_disposed) notifyListeners();
    final plural = updated == 1 ? 'zone' : 'zones';
    showStatus('Pasted $updated $plural (Ctrl+Z per zone to undo)');
    return true;
  }

  Future<void> copyActiveZoneJson() async {
    final zone = _activeZone;
    await Clipboard.setData(ClipboardData(text: encodeActiveZoneJson()));
    showStatus('Copied ${zone.label} JSON');
  }

  Future<void> pasteActiveZoneJson() async {
    if (_isPreview) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (_disposed) return;
    applyActiveZoneJson(data?.text ?? '');
  }

  Future<void> copyAllZonesJson() async {
    await Clipboard.setData(ClipboardData(text: encodeAllZonesJson()));
    showStatus('Copied all ${LayoutZone.values.length} zones as JSON');
  }

  Future<void> pasteAllZonesJson() async {
    if (_isPreview) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (_disposed) return;
    applyAllZonesJson(data?.text ?? '');
  }

  void showStatus(String text, {bool isError = false}) {
    _statusTimer?.cancel();
    if (_disposed) return;
    statusMessage.value = EditorStatusMessage(text: text, isError: isError);
    _statusTimer = Timer(isError ? _errorStatusDuration : _statusDuration, clearStatus);
  }

  void clearStatus() {
    _statusTimer?.cancel();
    _statusTimer = null;
    if (!_disposed && statusMessage.value != null) {
      statusMessage.value = null;
    }
  }

  void setCursorOverride(MouseCursor? cursor) {
    if (_disposed || cursorOverride.value == cursor) return;
    cursorOverride.value = cursor;
  }

  void setDraggingRemovable(bool dragging) {
    if (_disposed || isDraggingRemovable.value == dragging) return;
    isDraggingRemovable.value = dragging;
  }

  void resizeLeftBar(double deltaDx) {
    final next = (leftBarWidth.value + deltaDx).clamp(minLeftBarWidth, maxLeftBarWidth);
    if (next != leftBarWidth.value) {
      leftBarWidth.value = next;
    }
  }

  void syncLeftBarWidth(double width) {
    final clamped = width.clamp(minLeftBarWidth, maxLeftBarWidth);
    if (leftBarWidth.value != clamped) {
      leftBarWidth.value = clamped;
    }
  }

  void commitLeftBarWidth() {
    if (_editorConfig.leftBarWidth.value != leftBarWidth.value) {
      _editorConfig.leftBarWidth.value = leftBarWidth.value;
    }
  }

  void resetLeftBarWidth() {
    _editorConfig.leftBarWidth.reset();
    syncLeftBarWidth(_editorConfig.leftBarWidth.value);
  }

  @override
  void dispose() {
    _disposed = true;
    _savedFeedbackTimer?.cancel();
    _statusTimer?.cancel();
    leftBarWidth.dispose();
    cursorOverride.dispose();
    isDraggingRemovable.dispose();
    justSaved.dispose();
    statusMessage.dispose();
    for (final controller in _controllers.values) {
      controller.removeListener(_onZoneControllerChanged);
      controller.dispose();
    }
    for (final viewport in _viewportControllers.values) {
      viewport.dispose();
    }
    super.dispose();
  }

  CanvasFrameMetrics _windowFrameMetrics(
    Size simulatedWindowSize, {
    required Size contentSize,
    bool canResizeHeight = false,
  }) => CanvasFrameMetrics(
    simulatedWindowSize: simulatedWindowSize,
    contentSize: contentSize,
    canResizeWidth: true,
    canResizeHeight: canResizeHeight,
    minContentHeight: minSimulatedWindowHeight,
    maxContentHeight: maxSimulatedWindowHeight,
  );

  CanvasFrameMetrics _resolveSidebarMetrics(Size simulatedWindowSize) {
    final shellRoot = draftOf(.shell);
    final sidebarWidth = resolveSidebarWidth(shellRoot);
    final sidebarHeight = resolveSidebarHeight(shellRoot, simulatedWindowSize.height);
    final minSidebarHeight = resolveSidebarHeight(shellRoot, minSimulatedWindowHeight);
    final maxSidebarHeight = resolveSidebarHeight(shellRoot, maxSimulatedWindowHeight);
    return CanvasFrameMetrics(
      simulatedWindowSize: simulatedWindowSize,
      contentSize: Size(sidebarWidth, sidebarHeight),
      canResizeWidth: false,
      canResizeHeight: maxSidebarHeight > minSidebarHeight,
      minContentHeight: minSidebarHeight,
      maxContentHeight: maxSidebarHeight,
    );
  }

  void _onZoneControllerChanged() {
    if (!justSaved.value || dirtyZones.isEmpty) return;
    _savedFeedbackTimer?.cancel();
    _savedFeedbackTimer = null;
    if (!_disposed) justSaved.value = false;
  }

  void _triggerSavedFeedback() {
    _savedFeedbackTimer?.cancel();
    if (!_disposed) justSaved.value = true;
    _savedFeedbackTimer = Timer(_savedFeedbackDuration, () {
      _savedFeedbackTimer = null;
      if (!_disposed && justSaved.value) {
        justSaved.value = false;
      }
    });
  }
}

/// Scoped [InheritedNotifier] exposing [LayoutEditorController] to editor panels.
class const LayoutEditorScope({
  super.key,
  required LayoutEditorController controller,
  required super.child,
}) extends InheritedNotifier<LayoutEditorController> {
  this : super(notifier: controller);

  static LayoutEditorController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LayoutEditorScope>()!.notifier!;

  static LayoutEditorController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LayoutEditorScope>()!.notifier!;
}
