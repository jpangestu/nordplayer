import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';

class const EditorCanvas({
  super.key,
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutEditController editController,
  required final CanvasViewportController viewportController,
  required final void Function(MouseCursor? value) onCursorOverrideChanged,
  final ValueChanged<bool>? onWidgetDragChanged,
  final double playerBarHeight = defaultPlayerBarHeight,
  final bool isDraggingCanvasWidget = false,
  final bool isPreview = false,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showRemovePill = !isPreview && isDraggingCanvasWidget;

    final canvasContent = switch (zone) {
      LayoutZone.shell => LayoutTreeView(
        key: const ValueKey(LayoutZone.shell),
        root: root,
        widgetBuilder: _buildShellPreviewWidget,
        dragFeedbackBuilder: _buildDragFeedback,
        widgetLabelBuilder: zone.labelForWidget,
        editController: isPreview ? null : editController,
        onCursorOverrideChanged: onCursorOverrideChanged,
        onWidgetDragChanged: onWidgetDragChanged,
      ),
      LayoutZone.playerBar => _buildPlayerBarCanvas(context, ref),
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        CanvasViewport(
          controller: viewportController,
          onCursorOverrideChanged: onCursorOverrideChanged,
          frameChildWhenTransformed: zone == LayoutZone.shell,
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
                  child: _DropToRemovePill(
                    enabled: showRemovePill,
                    onRemoveWidget: editController.removeWidget,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(right: 14, bottom: 14, child: CanvasZoomHud(controller: viewportController)),
      ],
    );
  }

  Widget _buildPlayerBarCanvas(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final playerBarBuilder = ref.watch(playerBarWidgetBuilderProvider);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'PLAYER BAR',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.7,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${playerBarHeight.round()}px',
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 10.5,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              height: playerBarHeight,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainer,
                border: Border.all(color: colorScheme.outlineVariant),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: LayoutTreeView(
                  key: const ValueKey(LayoutZone.playerBar),
                  root: root,
                  widgetBuilder: playerBarBuilder.build,
                  dragFeedbackBuilder: _buildDragFeedback,
                  widgetLabelBuilder: zone.labelForWidget,
                  editController: isPreview ? null : editController,
                  onCursorOverrideChanged: onCursorOverrideChanged,
                  onWidgetDragChanged: onWidgetDragChanged,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShellPreviewWidget(
    BuildContext context,
    LayoutWidgetItem item,
    LayoutWidgetRenderContext renderContext,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = zone.labelForWidget(item.type);

    final card = Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(editorWidgetIcon, size: 15, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );

    if (renderContext.isHorizontalGroup) {
      final sized = SizedBox(
        height: renderContext.hasBoundedHeight ? double.infinity : 84.0,
        child: card,
      );
      return renderContext.hasBoundedWidth
          ? Expanded(child: sized)
          : SizedBox(width: 240.0, child: sized);
    }

    final sized = SizedBox(
      width: renderContext.hasBoundedWidth ? double.infinity : 240.0,
      child: card,
    );
    return renderContext.hasBoundedHeight
        ? Expanded(child: sized)
        : SizedBox(height: 160.0, child: sized);
  }

  Widget _buildDragFeedback(BuildContext context, String widgetType) =>
      EditorWidgetDragFeedback(label: zone.labelForWidget(widgetType));
}

class const _DropToRemovePill({
  required final bool enabled,
  required final ValueChanged<String> onRemoveWidget,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DragTarget<LayoutWidgetDragPayload>(
      onWillAcceptWithDetails: (details) => enabled && details.data.sourceWidgetId != null,
      onAcceptWithDetails: (details) {
        if (details.data.sourceWidgetId case final itemId?) {
          onRemoveWidget(itemId);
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
