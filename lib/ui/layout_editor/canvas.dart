import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/shell_preview.dart';
import 'package:nordplayer/ui/now_playing/now_playing_view.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

// ====== Editor Canvas ============================================================================

class const EditorCanvas({super.key}) extends StatelessWidget {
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
    final editor = LayoutEditorScope.of(context);
    final zone = editor.activeZone;
    final isPreview = editor.isPreview;
    final editController = editor.activeController;
    final windowSize = MediaQuery.sizeOf(context);
    final metrics = editor.resolveFrameMetrics(windowSize);
    final colorScheme = Theme.of(context).colorScheme;

    final LayoutItemBuilder widgetBuilder = switch (zone) {
      .shell => (ctx, item, renderCtx) => _buildShellPreviewWidget(editor, ctx, item, renderCtx),
      .titleBar => _titleBarPreviewBuilder.build,
      .sidebar => _sidebarPreviewBuilder.build,
      .playerBar => _playerBarPreviewBuilder.build,
      .nowPlaying => _nowPlayingPreviewBuilder.build,
    };

    final treeView = LayoutTreeView(
      key: ValueKey(zone),
      root: editController.draft,
      widgetBuilder: widgetBuilder,
      dragFeedbackBuilder: (_, widgetType) =>
          EditorWidgetDragFeedback(label: zone.labelForWidget(widgetType)),
      widgetLabelBuilder: zone.labelForWidget,
      editController: isPreview ? null : editController,
      onCursorOverrideChanged: editor.setCursorOverride,
      onRemovableDragChanged: editor.setDraggingRemovable,
    );

    final canvasContent = zone == .shell
        ? Column(
            children: [
              SizedBox(
                height: defaultTitleBarHeight,
                child: ShellEmbeddedPreview(
                  root: editor.draftOf(.titleBar),
                  widgetBuilder: _titleBarPreviewBuilder.build,
                  interactive: isPreview,
                  border: Border(bottom: BorderSide(color: colorScheme.outlineVariant, width: 1)),
                  repaintBoundary: true,
                ),
              ),
              Expanded(child: treeView),
            ],
          )
        : Material(type: .transparency, child: treeView);

    return Stack(
      fit: .expand,
      children: [
        CanvasViewport(
          controller: editor.activeViewport,
          onCursorOverrideChanged: editor.setCursorOverride,
          contentSize: metrics.contentSize,
          contentLabel: zone.label.toUpperCase(),
          contentBackground: zone == .shell || zone == .nowPlaying
              ? colorScheme.surface
              : colorScheme.surfaceContainer,
          canResizeWidth: metrics.canResizeWidth,
          canResizeHeight: metrics.canResizeHeight,
          minContentHeight: metrics.minContentHeight,
          maxContentHeight: metrics.maxContentHeight,
          onContentSizeResized: (size) => editor.updateWindowSizeFromContent(size, windowSize),
          child: canvasContent,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 20,
          child: ValueListenableBuilder<bool>(
            valueListenable: editor.isDraggingRemovable,
            builder: (context, isDraggingRemovable, _) {
              final showRemovePill = !isPreview && isDraggingRemovable;
              return IgnorePointer(
                ignoring: !showRemovePill,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  opacity: showRemovePill ? 1.0 : 0.0,
                  child: AnimatedSlide(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    offset: showRemovePill ? .zero : const Offset(0, 0.35),
                    child: Center(
                      child: _DropToRemovePill(
                        enabled: showRemovePill,
                        editController: editController,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildShellPreviewWidget(
    LayoutEditorController editor,
    BuildContext context,
    LayoutWidgetItem item,
    LayoutWidgetRenderContext renderContext,
  ) {
    final panelType = ShellPanelType.tryFromName(item.type);
    final preview = ShellPanelPreview(
      panelType: panelType,
      fallbackLabel: editor.activeZone.labelForWidget(item.type),
      sidebarRoot: editor.draftOf(.sidebar),
      sidebarWidgetBuilder: _sidebarPreviewBuilder.build,
      playerBarRoot: editor.draftOf(.playerBar),
      playerBarWidgetBuilder: _playerBarPreviewBuilder.build,
      isPreview: editor.isPreview,
    );

    return wrapShellPanel(
      preview,
      renderContext,
      fallbackSize: panelType?.fallbackSize ?? const Size(240.0, 160.0),
    );
  }
}

// ====== Drop-to-Remove Pill ======================================================================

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
            padding: const .symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: .circular(999),
              border: .all(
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
              mainAxisSize: .min,
              children: [
                Icon(LucideIcons.trash2, size: 14, color: fgColor),
                const SizedBox(width: 7),
                Text(
                  'Drop to remove',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(fontWeight: .w600, color: fgColor),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
