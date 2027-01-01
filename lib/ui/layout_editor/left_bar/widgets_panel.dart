import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';

// ====== Widgets Panel ============================================================================

/// Palette of placeable widgets for the active layout zone, also acting as a drop-to-remove zone.
class const EditorWidgetsPanel({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final editor = LayoutEditorScope.of(context);
    final controller = editor.activeController;
    final zone = editor.activeZone;
    final isPreview = editor.isPreview;
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<LayoutEditState>(
      valueListenable: controller,
      builder: (context, editState, _) {
        final root = editState.draft;
        final selectedNodeId = editState.selectedNode.id;
        final selectedWidgetId = editState.selectedWidget?.item.id;
        final placements = _collectPlacements(root);
        final selectedGroup = switch (LayoutOps.findNode(root, selectedNodeId)) {
          final GroupContainer group => group,
          _ => null,
        };
        final widgets = zone.widgets;
        final placedCount = widgets.where((w) => placements.containsKey(w.type)).length;

        return DragTarget<LayoutWidgetDragPayload>(
          onWillAcceptWithDetails: (details) =>
              !isPreview &&
              details.data.sourceWidgetId != null &&
              controller.canRemoveWidget(details.data.sourceWidgetId!),
          onAcceptWithDetails: (details) {
            if (details.data.sourceWidgetId case final itemId?) {
              controller.removeWidget(itemId);
            }
          },
          builder: (context, _, _) {
            return Column(
              crossAxisAlignment: .stretch,
              children: [
                EditorPanelHeader(
                  title: 'WIDGETS',
                  trailing: Text(
                    '$placedCount/${widgets.length}',
                    style: TextStyle(
                      fontFamily: 'jetbrains_mono',
                      fontSize: 10,
                      fontWeight: .w500,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const .fromLTRB(6, 0, 6, 8),
                    itemCount: widgets.length,
                    itemBuilder: (context, index) {
                      final descriptor = widgets[index];
                      final placement = placements[descriptor.type];
                      final canRemove =
                          placement != null && controller.canRemoveWidget(placement.itemId);
                      final isRequired = controller.isWidgetTypeRequired(descriptor.type);

                      return _WidgetRow(
                        descriptor: descriptor,
                        isPlaced: placement != null,
                        isRequired: isRequired,
                        requiredTooltip: 'Required in ${zone.label}',
                        isSelectedWidget: placement != null && placement.itemId == selectedWidgetId,
                        isSelectedGroup:
                            selectedWidgetId == null &&
                            placement != null &&
                            placement.groupId == selectedNodeId,
                        canDrag: !isPreview,
                        selectedGroupLabel: selectedGroup?.displayName,
                        onTap: placement != null
                            ? () => controller.selectWidget(placement.itemId)
                            : null,
                        onAdd: !isPreview && placement == null && selectedGroup != null
                            ? () => controller.placeWidget(
                                payload: LayoutWidgetDragPayload(widgetType: descriptor.type),
                                targetGroupId: selectedGroup.id,
                                targetIndex: selectedGroup.items.length,
                              )
                            : null,
                        onRemove: !isPreview && canRemove
                            ? () => controller.removeWidget(placement.itemId)
                            : null,
                        onDragActiveChanged: (active) =>
                            editor.setCursorOverride(active ? SystemMouseCursors.grabbing : null),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Map<String, ({String groupId, String itemId})> _collectPlacements(LayoutNode root) {
    final placements = <String, ({String groupId, String itemId})>{};

    void visit(LayoutNode node) {
      switch (node) {
        case SplitContainer(:final children):
          for (final child in children) {
            visit(child);
          }
        case GroupContainer(:final items):
          for (final item in items) {
            placements.putIfAbsent(item.type, () => (groupId: node.id, itemId: item.id));
          }
      }
    }

    visit(root);
    return placements;
  }
}

// ====== Widget Row ===============================================================================

class const _WidgetRow({
  required final LayoutWidgetDescriptor descriptor,
  required final bool isPlaced,
  final bool isRequired = false,
  final String? requiredTooltip,
  required final bool isSelectedWidget,
  required final bool isSelectedGroup,
  required final bool canDrag,
  required final String? selectedGroupLabel,
  required final VoidCallback? onTap,
  required final VoidCallback? onAdd,
  required final VoidCallback? onRemove,
  required final ValueChanged<bool> onDragActiveChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = isPlaced
        ? colorScheme.tertiary
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    final labelColor = isSelectedWidget
        ? colorScheme.onTertiaryContainer
        : isPlaced
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.85);

    final row = Padding(
      padding: const .symmetric(vertical: 1),
      child: Material(
        color: isSelectedWidget
            ? colorScheme.tertiaryContainer.withValues(alpha: 0.70)
            : isSelectedGroup
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent,
        borderRadius: .circular(4),
        child: InkWell(
          borderRadius: .circular(4),
          mouseCursor: canDrag
              ? SystemMouseCursors.grab
              : (onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic),
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          onTap: onTap,
          child: Container(
            height: 26,
            padding: const .only(left: 6, right: 4),
            child: Row(
              children: [
                Icon(
                  LucideIcons.gripVertical,
                  size: 11.5,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: canDrag ? 0.5 : 0.2),
                ),
                const SizedBox(width: 4),
                Icon(editorWidgetIcon, size: 13, color: iconColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    descriptor.label,
                    overflow: .ellipsis,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontWeight: isPlaced ? .w500 : .w400, color: labelColor),
                  ),
                ),
                if (isPlaced && onRemove != null)
                  EditorIconButton(
                    icon: LucideIcons.x,
                    tooltip: 'Remove from layout',
                    iconSize: 12,
                    onPressed: onRemove,
                  )
                else if (isPlaced && isRequired)
                  Tooltip(
                    message: requiredTooltip ?? 'Required',
                    waitDuration: const Duration(milliseconds: 400),
                    child: Padding(
                      padding: const .only(right: 4),
                      child: Icon(
                        LucideIcons.lock,
                        size: 11,
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                else if (isPlaced)
                  Padding(
                    padding: const .only(right: 4),
                    child: Icon(
                      LucideIcons.check,
                      size: 11.5,
                      color: colorScheme.tertiary.withValues(alpha: 0.7),
                    ),
                  )
                else if (canDrag)
                  EditorIconButton(
                    icon: LucideIcons.plus,
                    tooltip: selectedGroupLabel != null
                        ? 'Add to $selectedGroupLabel'
                        : 'Select a group or drag onto canvas',
                    iconSize: 12,
                    onPressed: onAdd,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!canDrag) return row;

    return LayoutDraggable<LayoutWidgetDragPayload>(
      data: LayoutWidgetDragPayload(widgetType: descriptor.type),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => onDragActiveChanged(true),
      onDragCompleted: () => onDragActiveChanged(false),
      onDraggableCanceled: (_, _) => onDragActiveChanged(false),
      feedback: EditorWidgetDragFeedback(label: descriptor.label),
      childWhenDragging: Opacity(opacity: 0.35, child: row),
      child: row,
    );
  }
}
