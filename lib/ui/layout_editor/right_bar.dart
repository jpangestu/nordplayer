import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';

class const EditorRightBar({
  super.key,
  required final LayoutZone zone,
  required final LayoutNode root,
  required final LayoutNode? selectedNode,
  final LayoutWidgetLocation? selectedWidget,
  required final LayoutEditController controller,
  final bool isPreview = false,
  final double width = 260.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final node = selectedNode;
    final isRoot = node != null && node.id == root.id;
    final enabled = !isPreview;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(left: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const EditorPanelHeader(title: 'INSPECTOR'),
          Expanded(
            child: selectedWidget != null
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
                    children: [
                      _WidgetInspector(
                        zone: zone,
                        location: selectedWidget!,
                        controller: controller,
                        enabled: enabled,
                      ),
                    ],
                  )
                : node == null
                ? Center(
                    child: Text(
                      'Select a container or widget',
                      style: TextStyle(
                        fontFamily: 'inter',
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
                    children: [
                      _HeaderSection(
                        root: root,
                        node: node,
                        isRoot: isRoot,
                        controller: controller,
                        enabled: enabled,
                      ),
                      _ActionsSection(
                        root: root,
                        node: node,
                        isRoot: isRoot,
                        controller: controller,
                        enabled: enabled,
                      ),
                      _SizingSection(
                        root: root,
                        node: node,
                        isRoot: isRoot,
                        controller: controller,
                        enabled: enabled,
                      ),
                      _LayoutSection(node: node, controller: controller, enabled: enabled),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

enum _WidgetSizeMode { auto, fill, fixed }

class const _WidgetInspector({
  required final LayoutZone zone,
  required final LayoutWidgetLocation location,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final group = location.group;
    final item = location.item;
    final index = location.index;
    final count = group.items.length;
    final label = zone.labelForWidget(item.type);
    final isHorizontal = group.axis == LayoutAxis.horizontal;
    final groupTag = '${isHorizontal ? 'Row' : 'Col'} · ${group.size.shortLabel}';
    final isRequired = controller.isWidgetTypeRequired(item.type);
    final canRemove = controller.canRemoveWidget(item.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 20,
          child: Row(
            children: [
              Icon(editorWidgetIcon, size: 14, color: colorScheme.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Widget',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              EditorIconButton(
                icon: LucideIcons.arrowUp,
                tooltip: 'Select parent: ${group.displayName} (Esc)',
                onPressed: () => controller.selectNode(group.id),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: colorScheme.tertiary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                item.type,
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 9.5,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
              if (isRequired) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Required in ${zone.label}',
                  waitDuration: const Duration(milliseconds: 400),
                  child: Icon(
                    LucideIcons.lock,
                    size: 11,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ],
          ),
        ),
        InspectorSection(
          title: 'Container',
          children: [
            Tooltip(
              message: 'Select parent: ${group.displayName} (Esc)',
              waitDuration: const Duration(milliseconds: 400),
              child: Material(
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(5),
                  onTap: () => controller.selectNode(group.id),
                  hoverColor: colorScheme.primary.withValues(alpha: 0.08),
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      children: [
                        Icon(group.editorIcon, size: 13, color: colorScheme.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            group.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'inter',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          groupTag,
                          style: TextStyle(
                            fontFamily: 'jetbrains_mono',
                            fontSize: 9.5,
                            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 12,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        InspectorSection(
          title: 'Sizing',
          children: [
            InspectorSegmentedControl<_WidgetSizeMode>(
              value: switch (item.size) {
                null => _WidgetSizeMode.auto,
                WidgetFillSize() => _WidgetSizeMode.fill,
                WidgetFixedSize() => _WidgetSizeMode.fixed,
              },
              enabled: enabled,
              options: const [
                InspectorSegmentOption(value: _WidgetSizeMode.auto, label: 'Auto'),
                InspectorSegmentOption(value: _WidgetSizeMode.fill, label: 'Fill'),
                InspectorSegmentOption(value: _WidgetSizeMode.fixed, label: 'Fixed'),
              ],
              onChanged: (nextMode) {
                final currentMode = switch (item.size) {
                  null => _WidgetSizeMode.auto,
                  WidgetFillSize() => _WidgetSizeMode.fill,
                  WidgetFixedSize() => _WidgetSizeMode.fixed,
                };
                if (nextMode == currentMode) return;
                controller.updateWidget(
                  item.id,
                  (w) => w.withSize(switch (nextMode) {
                    _WidgetSizeMode.auto => null,
                    _WidgetSizeMode.fill => const WidgetFillSize(1.0),
                    _WidgetSizeMode.fixed => const WidgetFixedSize(160.0),
                  }),
                );
              },
            ),
            if (item.size case final WidgetFillSize fill) ...[
              const SizedBox(height: 8),
              InspectorNumberInput(
                fieldKey: '${item.id}_fill',
                label: 'Weight',
                unit: 'fr',
                value: fill.weight,
                min: 0.01,
                max: 100.0,
                step: 0.1,
                decimal: true,
                enabled: enabled,
                onCommit: (v, key) => controller.updateWidget(
                  item.id,
                  (w) => w.withSize(WidgetFillSize(v!)),
                  coalesceKey: key,
                ),
              ),
            ] else if (item.size case final WidgetFixedSize fixed) ...[
              const SizedBox(height: 8),
              InspectorNumberInput(
                fieldKey: '${item.id}_fixed',
                label: isHorizontal ? 'Width' : 'Height',
                value: fixed.pixels,
                min: 16.0,
                max: 4000.0,
                enabled: enabled,
                onCommit: (v, key) => controller.updateWidget(
                  item.id,
                  (w) => w.withSize(WidgetFixedSize(v!)),
                  coalesceKey: key,
                ),
              ),
            ],
          ],
        ),
        InspectorSection(
          title: 'Position',
          children: [
            Row(
              children: [
                Text(
                  'Item ${index + 1} of $count',
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  isHorizontal ? 'Horizontal' : 'Vertical',
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 9.5,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: InspectorActionButton(
                    icon: isHorizontal ? LucideIcons.arrowLeft : LucideIcons.arrowUp,
                    label: isHorizontal ? 'Move Left' : 'Move Up',
                    onPressed: enabled && index > 0
                        ? () => controller.reorderWidget(item.id, index - 1)
                        : null,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: InspectorActionButton(
                    icon: isHorizontal ? LucideIcons.arrowRight : LucideIcons.arrowDown,
                    label: isHorizontal ? 'Move Right' : 'Move Down',
                    onPressed: enabled && index < count - 1
                        ? () => controller.reorderWidget(item.id, index + 1)
                        : null,
                  ),
                ),
              ],
            ),
          ],
        ),
        InspectorSection(
          title: 'Actions',
          children: [
            InspectorActionButton(
              icon: LucideIcons.trash2,
              label: 'Remove Widget',
              tooltip: canRemove
                  ? 'Remove widget from layout (Delete)'
                  : 'Required in ${zone.label} — cannot be removed',
              destructive: true,
              onPressed: enabled && canRemove ? () => controller.removeWidget(item.id) : null,
            ),
          ],
        ),
      ],
    );
  }
}

extension on LayoutEditController {
  void _update<T extends LayoutNode>(
    String nodeId,
    T Function(T node) transform, {
    Object? coalesceKey,
  }) {
    updateNode(nodeId, (n) => transform(n as T), coalesceKey: coalesceKey);
  }
}

// ====== Header ===================================================================================

class const _HeaderSection({
  required final LayoutNode root,
  required final LayoutNode node,
  required final bool isRoot,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final parent = isRoot ? null : LayoutOps.parentOf(root, node.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 20,
          child: Row(
            children: [
              Icon(node.editorIcon, size: 14, color: colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  node is SplitContainer ? 'Split Container' : 'Group Container',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (parent != null)
                EditorIconButton(
                  icon: LucideIcons.arrowUp,
                  tooltip: 'Select parent: ${parent.displayName} (Esc)',
                  onPressed: () => controller.selectNode(parent.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        InspectorTextInput(
          fieldKey: node.id,
          value: node.name ?? '',
          placeholder: node.defaultLabel,
          enabled: enabled,
          onCommit: (text, _) => controller.renameNode(node.id, text),
        ),
      ],
    );
  }
}

// ====== Actions ==================================================================================

class const _ActionsSection({
  required final LayoutNode root,
  required final LayoutNode node,
  required final bool isRoot,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final parent = isRoot ? null : LayoutOps.parentOf(root, node.id);
    final canSplitRow = controller.canSplit(node.id, LayoutAxis.horizontal);
    final canSplitCol = controller.canSplit(node.id, LayoutAxis.vertical);
    final canDelete = controller.canRemoveNode(node.id);
    final canNest = parent != null && controller.canSplit(node.id, parent.axis, nest: true);
    final canUnwrap = parent != null && controller.canUnwrapNode(node.id);
    final split = switch (node) {
      final SplitContainer s => s,
      _ => null,
    };
    final flexChildren =
        split?.children.where((c) => c.size is FlexSize).toList() ?? const <LayoutNode>[];
    final canEqualize =
        enabled &&
        flexChildren.length >= 2 &&
        flexChildren.any((c) => ((c.size as FlexSize).weight - 1.0).abs() > 0.001);

    return InspectorSection(
      title: 'Actions',
      children: [
        Row(
          children: [
            Expanded(
              child: InspectorActionButton(
                icon: LucideIcons.columns2,
                label: 'Split Row',
                tooltip: enabled && !canSplitRow ? 'Maximum nesting depth reached' : null,
                onPressed: enabled && canSplitRow
                    ? () => controller.splitNode(node.id, axis: LayoutAxis.horizontal)
                    : null,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: InspectorActionButton(
                icon: LucideIcons.rows2,
                label: 'Split Col',
                tooltip: enabled && !canSplitCol ? 'Maximum nesting depth reached' : null,
                onPressed: enabled && canSplitCol
                    ? () => controller.splitNode(node.id, axis: LayoutAxis.vertical)
                    : null,
              ),
            ),
            if (!isRoot) ...[
              const SizedBox(width: 6),
              InspectorActionButton(
                icon: LucideIcons.trash2,
                tooltip: canDelete
                    ? 'Delete container (Delete)'
                    : 'Contains a required widget — move it out before deleting',
                destructive: true,
                onPressed: enabled && canDelete ? () => controller.removeNode(node.id) : null,
              ),
            ],
          ],
        ),
        if (parent != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: InspectorActionButton(
                  icon: parent.axis == LayoutAxis.horizontal
                      ? LucideIcons.columns2
                      : LucideIcons.rows2,
                  label: parent.axis == LayoutAxis.horizontal ? 'Nest Row' : 'Nest Col',
                  tooltip: enabled && !canNest
                      ? 'Maximum nesting depth reached'
                      : 'Wrap in a nested ${parent.axis == LayoutAxis.horizontal ? 'Row' : 'Col'} Split while keeping this container\'s size',
                  onPressed: enabled && canNest
                      ? () => controller.splitNode(node.id, axis: parent.axis, nest: true)
                      : null,
                ),
              ),
              if (canUnwrap) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: InspectorActionButton(
                    icon: LucideIcons.ungroup,
                    label: 'Unwrap',
                    tooltip: 'Move child panes directly into ${parent.displayName}',
                    onPressed: enabled ? () => controller.unwrapNode(node.id) : null,
                  ),
                ),
              ],
            ],
          ),
        ],
        if (split != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: InspectorActionButton(
                  icon: split.axis == LayoutAxis.horizontal
                      ? LucideIcons.alignHorizontalDistributeCenter
                      : LucideIcons.alignVerticalDistributeCenter,
                  label: 'Equalize',
                  tooltip: 'Reset flex children to equal sizes',
                  onPressed: canEqualize
                      ? () => controller._update<SplitContainer>(
                          split.id,
                          (s) => s.copyWith(
                            children: [
                              for (final child in s.children)
                                if (child.size case final FlexSize flex)
                                  child.withSize(flex.copyWith(weight: 1.0))
                                else
                                  child,
                            ],
                          ),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: InspectorActionButton(
                  icon: split.axis == LayoutAxis.horizontal
                      ? LucideIcons.arrowLeftRight
                      : LucideIcons.arrowUpDown,
                  label: 'Reverse',
                  tooltip: 'Reverse child order',
                  onPressed: enabled && split.children.length >= 2
                      ? () => controller._update<SplitContainer>(
                          split.id,
                          (s) => s.copyWith(children: s.children.reversed.toList()),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ====== Sizing ===================================================================================

enum _SizeMode { flex, fixed, fit }

class const _SizingSection({
  required final LayoutNode root,
  required final LayoutNode node,
  required final bool isRoot,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final parent = isRoot ? null : LayoutOps.parentOf(root, node.id);
    final size = node.size;
    final bounds = node.bounds;
    final mode = switch (size) {
      FlexSize() => _SizeMode.flex,
      FixedSize() => _SizeMode.fixed,
      FitContentSize() => _SizeMode.fit,
    };

    void updateSize(LayoutSize next, {Object? coalesceKey}) =>
        controller.updateNode(node.id, (n) => n.withSize(next), coalesceKey: coalesceKey);

    void updateBounds(LayoutBounds next, {Object? coalesceKey}) =>
        controller.updateNode(node.id, (n) => n.withBounds(next), coalesceKey: coalesceKey);

    final fixedLabel = switch (parent?.axis) {
      LayoutAxis.horizontal => 'Width',
      LayoutAxis.vertical => 'Height',
      null => 'Size',
    };

    final resetBoundsButton = !bounds.isEmpty
        ? EditorIconButton(
            icon: LucideIcons.rotateCcw,
            tooltip: 'Reset bounds',
            onPressed: enabled ? () => updateBounds(LayoutBounds.none) : null,
          )
        : null;

    Widget axisBoundsRow(LayoutAxis axis) {
      final isHorizontal = axis == LayoutAxis.horizontal;
      final label = isHorizontal ? 'Width' : 'Height';
      final suffix = isHorizontal ? 'w' : 'h';
      final minVal = bounds.minFor(axis);
      final maxVal = bounds.maxFor(axis);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: InspectorNumberInput(
                  fieldKey: '${node.id}_min_$suffix',
                  label: 'Min',
                  placeholder: 'Auto',
                  value: minVal,
                  max: 2000.0,
                  allowEmpty: true,
                  enabled: enabled,
                  onCommit: (v, key) => updateBounds(
                    bounds.withAxis(axis, min: v, max: maxVal),
                    coalesceKey: key,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: InspectorNumberInput(
                  fieldKey: '${node.id}_max_$suffix',
                  label: 'Max',
                  placeholder: 'Auto',
                  value: maxVal,
                  min: minVal ?? 0.0,
                  max: 4000.0,
                  allowEmpty: true,
                  enabled: enabled,
                  onCommit: (v, key) => updateBounds(
                    bounds.withAxis(axis, min: minVal, max: v),
                    coalesceKey: key,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return InspectorSection(
      title: isRoot ? 'Bounds' : 'Sizing',
      children: [
        if (!isRoot) ...[
          InspectorSegmentedControl<_SizeMode>(
            value: mode,
            enabled: enabled,
            options: const [
              InspectorSegmentOption(value: _SizeMode.flex, label: 'Flex'),
              InspectorSegmentOption(value: _SizeMode.fixed, label: 'Fixed'),
              InspectorSegmentOption(value: _SizeMode.fit, label: 'Fit'),
            ],
            onChanged: (nextMode) {
              if (nextMode == mode) return;
              updateSize(switch (nextMode) {
                _SizeMode.flex => const FlexSize(1.0),
                _SizeMode.fixed => FixedSize(
                  parent != null ? bounds.clampExtent(200.0, parent.axis, defaultMin: 16.0) : 200.0,
                ),
                _SizeMode.fit => const FitContentSize(),
              });
            },
          ),
          if (size is FlexSize) ...[
            const SizedBox(height: 8),
            InspectorNumberInput(
              fieldKey: '${node.id}_flex',
              label: 'Weight',
              unit: 'fr',
              value: size.weight,
              min: 0.01,
              max: 100.0,
              step: 0.1,
              decimal: true,
              enabled: enabled,
              onCommit: (v, key) => updateSize(size.copyWith(weight: v!), coalesceKey: key),
            ),
          ] else if (size is FixedSize) ...[
            const SizedBox(height: 8),
            InspectorNumberInput(
              fieldKey: '${node.id}_fixed',
              label: fixedLabel,
              value: size.pixels,
              min: 16.0,
              max: 4000.0,
              enabled: enabled,
              onCommit: (v, key) => updateSize(size.copyWith(pixels: v!), coalesceKey: key),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'Bounds',
                style: TextStyle(
                  fontFamily: 'inter',
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              ?resetBoundsButton,
            ],
          ),
          const SizedBox(height: 6),
        ] else if (resetBoundsButton != null) ...[
          Align(alignment: Alignment.centerRight, child: resetBoundsButton),
          const SizedBox(height: 4),
        ],
        axisBoundsRow(LayoutAxis.horizontal),
        const SizedBox(height: 8),
        axisBoundsRow(LayoutAxis.vertical),
      ],
    );
  }
}

// ====== Layout ===================================================================================

class const _LayoutSection({
  required final LayoutNode node,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatefulWidget {
  @override
  State<_LayoutSection> createState() => _LayoutSectionState();
}

class _LayoutSectionState extends State<_LayoutSection> {
  bool _individualPadding = false;

  @override
  void initState() {
    super.initState();
    _individualPadding = !_isUniformPadding(widget.node.padding);
  }

  @override
  void didUpdateWidget(_LayoutSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nonUniform = !_isUniformPadding(widget.node.padding);
    if (widget.node.id != oldWidget.node.id) {
      _individualPadding = nonUniform;
    } else if (nonUniform) {
      _individualPadding = true;
    }
  }

  bool _isUniformPadding(EdgeInsets p) =>
      p.left == p.top && p.top == p.right && p.right == p.bottom;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final node = widget.node;
    final enabled = widget.enabled;
    final isSplit = node is SplitContainer;
    final isHorizontal = node.axis == LayoutAxis.horizontal;
    final padding = node.padding;

    void updatePadding(EdgeInsets next, {Object? coalesceKey}) {
      widget.controller.updateNode(node.id, (n) => n.withPadding(next), coalesceKey: coalesceKey);
    }

    Widget padSide(String side, double value, EdgeInsets Function(double) apply) {
      return Expanded(
        child: InspectorNumberInput(
          fieldKey: '${node.id}_pad_$side',
          label: side,
          unit: null,
          value: value,
          max: 128.0,
          enabled: enabled,
          onCommit: (v, key) => updatePadding(apply(v!), coalesceKey: key),
        ),
      );
    }

    return InspectorSection(
      title: 'Layout',
      children: [
        InspectorPropertyRow(
          label: 'Direction',
          child: InspectorSegmentedControl<LayoutAxis>(
            value: node.axis,
            enabled: enabled,
            options: [
              InspectorSegmentOption(
                value: LayoutAxis.horizontal,
                label: 'Row',
                icon: editorContainerAxisIcon(isSplit: isSplit, axis: LayoutAxis.horizontal),
              ),
              InspectorSegmentOption(
                value: LayoutAxis.vertical,
                label: 'Col',
                icon: editorContainerAxisIcon(isSplit: isSplit, axis: LayoutAxis.vertical),
              ),
            ],
            onChanged: (nextAxis) {
              if (nextAxis == node.axis) return;
              widget.controller.updateNode(node.id, (n) => n.withAxis(nextAxis));
            },
          ),
        ),
        const SizedBox(height: 8),
        InspectorPropertyRow(
          label: 'Main',
          child: InspectorSegmentedControl<LayoutAlign>(
            value: node.mainAlignment,
            enabled: enabled,
            options: [
              for (final (value, hIcon, vIcon) in const [
                (
                  LayoutAlign.start,
                  LucideIcons.alignStartVertical,
                  LucideIcons.alignStartHorizontal,
                ),
                (
                  LayoutAlign.center,
                  LucideIcons.alignCenterVertical,
                  LucideIcons.alignCenterHorizontal,
                ),
                (LayoutAlign.end, LucideIcons.alignEndVertical, LucideIcons.alignEndHorizontal),
                (
                  LayoutAlign.spaceBetween,
                  LucideIcons.alignHorizontalSpaceBetween,
                  LucideIcons.alignVerticalSpaceBetween,
                ),
              ])
                InspectorSegmentOption(
                  value: value,
                  icon: isHorizontal ? hIcon : vIcon,
                  tooltip: value.label,
                ),
            ],
            onChanged: (align) {
              if (align != node.mainAlignment) {
                widget.controller.updateNode(node.id, (n) => n.withMainAlignment(align));
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        InspectorPropertyRow(
          label: 'Cross',
          child: InspectorSegmentedControl<LayoutCrossAlign>(
            value: node.crossAlignment,
            enabled: enabled,
            options: [
              for (final (value, hIcon, vIcon) in const [
                (
                  LayoutCrossAlign.start,
                  LucideIcons.alignStartHorizontal,
                  LucideIcons.alignStartVertical,
                ),
                (
                  LayoutCrossAlign.center,
                  LucideIcons.alignCenterHorizontal,
                  LucideIcons.alignCenterVertical,
                ),
                (
                  LayoutCrossAlign.end,
                  LucideIcons.alignEndHorizontal,
                  LucideIcons.alignEndVertical,
                ),
                (
                  LayoutCrossAlign.stretch,
                  LucideIcons.unfoldVertical,
                  LucideIcons.unfoldHorizontal,
                ),
              ])
                InspectorSegmentOption(
                  value: value,
                  icon: isHorizontal ? hIcon : vIcon,
                  tooltip: value.label,
                ),
            ],
            onChanged: (align) {
              if (align != node.crossAlignment) {
                widget.controller.updateNode(node.id, (n) => n.withCrossAlignment(align));
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        InspectorNumberInput(
          fieldKey: '${node.id}_spacing',
          label: 'Spacing',
          value: node.spacing,
          max: 64.0,
          enabled: enabled,
          onCommit: (v, key) =>
              widget.controller.updateNode(node.id, (n) => n.withSpacing(v!), coalesceKey: key),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              'Padding',
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            if (padding != EdgeInsets.zero) ...[
              EditorIconButton(
                icon: LucideIcons.rotateCcw,
                tooltip: 'Reset padding',
                onPressed: enabled
                    ? () {
                        setState(() => _individualPadding = false);
                        updatePadding(EdgeInsets.zero);
                      }
                    : null,
              ),
              const SizedBox(width: 2),
            ],
            EditorIconButton(
              icon: _individualPadding ? LucideIcons.scan : LucideIcons.square,
              tooltip: _individualPadding ? 'Use uniform padding' : 'Edit individual sides',
              active: _individualPadding,
              onPressed: enabled
                  ? () {
                      final next = !_individualPadding;
                      setState(() => _individualPadding = next);
                      if (!next && !_isUniformPadding(padding)) {
                        updatePadding(EdgeInsets.all(padding.left));
                      }
                    }
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (!_individualPadding)
          InspectorNumberInput(
            fieldKey: '${node.id}_pad_all',
            label: 'All',
            value: padding.left,
            max: 128.0,
            enabled: enabled,
            onCommit: (v, key) => updatePadding(EdgeInsets.all(v!), coalesceKey: key),
          )
        else ...[
          Row(
            children: [
              padSide('L', padding.left, (v) => padding.copyWith(left: v)),
              const SizedBox(width: 6),
              padSide('R', padding.right, (v) => padding.copyWith(right: v)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              padSide('T', padding.top, (v) => padding.copyWith(top: v)),
              const SizedBox(width: 6),
              padSide('B', padding.bottom, (v) => padding.copyWith(bottom: v)),
            ],
          ),
        ],
      ],
    );
  }
}
