import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' hide LayoutWidgetBuilder;
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/shell_preview.dart';
import 'package:nordplayer/ui/now_playing/now_playing_view.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

class const EditorCanvas({
  super.key,
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutNode titleBarRoot,
  required final LayoutNode sidebarRoot,
  required final LayoutNode playerBarRoot,
  required final LayoutEditController editController,
  required final CanvasViewportController viewportController,
  required final Size windowSize,
  required final Size contentSize,
  final double minContentHeight = minSimulatedWindowHeight,
  final double maxContentHeight = maxSimulatedWindowHeight,
  final Size Function(Size windowSize)? resolveOptionSize,
  required final WindowSizePreset windowSizePreset,
  required final Size? customWindowSize,
  required final ValueChanged<WindowSizePreset> onSelectWindowSizePreset,
  required final ValueChanged<Size> onCustomWindowSizeChanged,
  required final ValueChanged<Size> onWindowSizeResized,
  required final void Function(MouseCursor? value) onCursorOverrideChanged,
  final ValueChanged<bool>? onRemovableDragChanged,
  final bool isDraggingRemovable = false,
  final bool isPreview = false,
}) extends StatelessWidget {
  static const TitleBarWidgetBuilder _titleBarPreviewBuilder = TitleBarWidgetBuilder(
    previewOnly: true,
  );
  static const SidebarWidgetBuilder _sidebarPreviewBuilder = SidebarWidgetBuilder(
    previewOnly: true,
  );
  static const PlayerBarWidgetBuilder _playerBarPreviewBuilder = PlayerBarWidgetBuilder(
    previewOnly: true,
  );
  static const NowPlayingWidgetBuilder _nowPlayingPreviewBuilder = NowPlayingWidgetBuilder(
    previewOnly: true,
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final showRemovePill = !isPreview && isDraggingRemovable;

    final canvasContent = switch (zone) {
      LayoutZone.shell => Column(
        children: [
          SizedBox(
            height: defaultTitleBarHeight,
            child: ShellPinnedTitleBarPreview(
              root: titleBarRoot,
              widgetBuilder: _titleBarPreviewBuilder.build,
              interactive: isPreview,
            ),
          ),
          Expanded(
            child: LayoutTreeView(
              key: const ValueKey(LayoutZone.shell),
              root: root,
              widgetBuilder: _buildShellPreviewWidget,
              dragFeedbackBuilder: _buildDragFeedback,
              widgetLabelBuilder: zone.labelForWidget,
              editController: isPreview ? null : editController,
              onCursorOverrideChanged: onCursorOverrideChanged,
              onRemovableDragChanged: onRemovableDragChanged,
            ),
          ),
        ],
      ),
      LayoutZone.titleBar => Material(
        type: MaterialType.transparency,
        child: LayoutTreeView(
          key: const ValueKey(LayoutZone.titleBar),
          root: root,
          widgetBuilder: _titleBarPreviewBuilder.build,
          dragFeedbackBuilder: _buildDragFeedback,
          widgetLabelBuilder: zone.labelForWidget,
          editController: isPreview ? null : editController,
          onCursorOverrideChanged: onCursorOverrideChanged,
          onRemovableDragChanged: onRemovableDragChanged,
        ),
      ),
      LayoutZone.sidebar => Material(
        type: MaterialType.transparency,
        child: LayoutTreeView(
          key: const ValueKey(LayoutZone.sidebar),
          root: root,
          widgetBuilder: _sidebarPreviewBuilder.build,
          dragFeedbackBuilder: _buildDragFeedback,
          widgetLabelBuilder: zone.labelForWidget,
          editController: isPreview ? null : editController,
          onCursorOverrideChanged: onCursorOverrideChanged,
          onRemovableDragChanged: onRemovableDragChanged,
        ),
      ),
      LayoutZone.playerBar => Material(
        type: MaterialType.transparency,
        child: LayoutTreeView(
          key: const ValueKey(LayoutZone.playerBar),
          root: root,
          widgetBuilder: _playerBarPreviewBuilder.build,
          dragFeedbackBuilder: _buildDragFeedback,
          widgetLabelBuilder: zone.labelForWidget,
          editController: isPreview ? null : editController,
          onCursorOverrideChanged: onCursorOverrideChanged,
          onRemovableDragChanged: onRemovableDragChanged,
        ),
      ),
      LayoutZone.nowPlaying => Column(
        children: [
          SizedBox(
            height: defaultTitleBarHeight,
            child: ShellPinnedTitleBarPreview(
              root: titleBarRoot,
              widgetBuilder: _titleBarPreviewBuilder.build,
              interactive: isPreview,
            ),
          ),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: LayoutTreeView(
                key: const ValueKey(LayoutZone.nowPlaying),
                root: root,
                widgetBuilder: _nowPlayingPreviewBuilder.build,
                dragFeedbackBuilder: _buildDragFeedback,
                widgetLabelBuilder: zone.labelForWidget,
                editController: isPreview ? null : editController,
                onCursorOverrideChanged: onCursorOverrideChanged,
                onRemovableDragChanged: onRemovableDragChanged,
              ),
            ),
          ),
        ],
      ),
    };

    final canResizeWidth = zone != LayoutZone.sidebar;
    final canResizeHeight =
        zone == LayoutZone.shell ||
        zone == LayoutZone.nowPlaying ||
        (zone == LayoutZone.sidebar && maxContentHeight > minContentHeight);

    return Stack(
      fit: StackFit.expand,
      children: [
        CanvasViewport(
          controller: viewportController,
          onCursorOverrideChanged: onCursorOverrideChanged,
          contentSize: contentSize,
          contentLabel: zone.label.toUpperCase(),
          contentBackground: zone == LayoutZone.shell || zone == LayoutZone.nowPlaying
              ? colorScheme.surface
              : colorScheme.surfaceContainer,
          canResizeWidth: canResizeWidth,
          canResizeHeight: canResizeHeight,
          minContentHeight: minContentHeight,
          maxContentHeight: maxContentHeight,
          onContentSizeResized: onWindowSizeResized,
          child: canvasContent,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 20,
          child: IgnorePointer(
            ignoring: !showRemovePill,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              opacity: showRemovePill ? 1.0 : 0.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                offset: showRemovePill ? Offset.zero : const Offset(0, 0.35),
                child: Center(
                  child: _DropToRemovePill(enabled: showRemovePill, editController: editController),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 14,
          bottom: 14,
          child: CanvasWindowSizeHud(
            preset: windowSizePreset,
            customSize: customWindowSize,
            windowSize: windowSize,
            activeSize: contentSize,
            fixedWidth: canResizeWidth ? null : contentSize.width,
            fixedHeight: canResizeHeight ? null : contentSize.height,
            minHeight: minContentHeight,
            maxHeight: maxContentHeight,
            resolveOptionSize: resolveOptionSize,
            onSelectPreset: onSelectWindowSizePreset,
            onCustomSizeChanged: onCustomWindowSizeChanged,
            onCustomHeightChanged: zone == LayoutZone.sidebar
                ? (nextH) => onWindowSizeResized(Size(contentSize.width, nextH))
                : null,
          ),
        ),
        Positioned(right: 14, bottom: 14, child: CanvasZoomHud(controller: viewportController)),
      ],
    );
  }

  Widget _buildShellPreviewWidget(
    BuildContext context,
    LayoutWidgetItem item,
    LayoutWidgetRenderContext renderContext,
  ) {
    final panelType = ShellPanelType.tryFromName(item.type);
    final preview = ShellPanelPreview(
      panelType: panelType,
      fallbackLabel: zone.labelForWidget(item.type),
      sidebarRoot: sidebarRoot,
      sidebarWidgetBuilder: _sidebarPreviewBuilder.build,
      playerBarRoot: playerBarRoot,
      playerBarWidgetBuilder: _playerBarPreviewBuilder.build,
      isPreview: isPreview,
    );

    final (fallbackWidth, fallbackHeight) = switch (panelType) {
      ShellPanelType.sidebar => (defaultSidebarWidth, 220.0),
      ShellPanelType.content => (360.0, 240.0),
      ShellPanelType.playerBar => (520.0, defaultPlayerBarHeight),
      null => (240.0, 160.0),
    };

    if (renderContext.isHorizontalGroup) {
      final sized = SizedBox(
        height: renderContext.hasBoundedHeight ? double.infinity : fallbackHeight,
        child: preview,
      );
      return renderContext.hasBoundedWidth
          ? Expanded(child: sized)
          : SizedBox(width: fallbackWidth, child: sized);
    }

    final sized = SizedBox(
      width: renderContext.hasBoundedWidth ? double.infinity : fallbackWidth,
      child: preview,
    );
    return renderContext.hasBoundedHeight
        ? Expanded(child: sized)
        : SizedBox(height: fallbackHeight, child: sized);
  }

  Widget _buildDragFeedback(BuildContext context, String widgetType) =>
      EditorWidgetDragFeedback(label: zone.labelForWidget(widgetType));
}

class const _DropToRemovePill({
  required final bool enabled,
  required final LayoutEditController editController,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) =>
          enabled &&
          switch (details.data) {
            LayoutWidgetDragPayload(:final sourceWidgetId?) => editController.canRemoveWidget(
              sourceWidgetId,
            ),
            LayoutNodeDragPayload(:final nodeId) => editController.canRemoveNode(nodeId),
            _ => false,
          },
      onAcceptWithDetails: (details) {
        switch (details.data) {
          case LayoutWidgetDragPayload(:final sourceWidgetId?):
            editController.removeWidget(sourceWidgetId);
          case LayoutNodeDragPayload(:final nodeId):
            editController.removeNode(nodeId);
        }
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        final bgColor = isHovered ? colorScheme.error : colorScheme.surfaceContainerHigh;
        final fgColor = isHovered ? colorScheme.onError : colorScheme.error;

        return AnimatedScale(
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          scale: isHovered ? 1.04 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: colorScheme.error.withValues(alpha: isHovered ? 1.0 : 0.65),
                width: isHovered ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isHovered ? 0.28 : 0.18),
                  blurRadius: isHovered ? 14 : 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.trash2, size: 14, color: fgColor),
                const SizedBox(width: 7),
                Text(
                  'Drop to remove',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
