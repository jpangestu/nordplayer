import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';

class const EditorRightBar({
  super.key,
  required final LayoutNode root,
  required final LayoutNode? selectedNode,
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
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            child: Text(
              'INSPECTOR',
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
          ),
          Expanded(
            child: node == null
                ? Center(
                    child: Text(
                      'Select a container',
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
                      if (!isRoot)
                        _SizingSection(node: node, controller: controller, enabled: enabled),
                      _LayoutSection(node: node, controller: controller, enabled: enabled),
                    ],
                  ),
          ),
        ],
      ),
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
    final icon = switch (node) {
      SplitContainer(:final axis) =>
        axis == LayoutAxis.horizontal ? LucideIcons.columns2 : LucideIcons.rows2,
      GroupContainer(:final axis) =>
        axis == LayoutAxis.horizontal
            ? LucideIcons.rectangleHorizontal
            : LucideIcons.rectangleVertical,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: colorScheme.primary),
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
            if (parent != null) ...[
              _IconButton(
                icon: LucideIcons.arrowUp,
                tooltip: 'Select parent (${parent.displayName})',
                onPressed: () => controller.select(parent.id),
              ),
              const SizedBox(width: 4),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isRoot ? colorScheme.primaryContainer : colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                isRoot ? 'root' : node.size.shortLabel,
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: isRoot ? colorScheme.primary : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _TextInput(
          fieldKey: node.id,
          value: node.name ?? '',
          placeholder: node.defaultLabel,
          enabled: enabled,
          onCommit: (text, _) {
            final trimmed = text.trim();
            final next = (trimmed.isEmpty || trimmed == node.defaultLabel) ? null : trimmed;
            controller.renameNode(node.id, next);
          },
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
  bool _canSplit(LayoutAxis axis) {
    final parent = LayoutOps.parentOf(root, node.id);
    final willNest = parent == null || parent.axis != axis;
    return !willNest || LayoutOps.depthOf(root, node.id) < controller.maxNestingDepth;
  }

  @override
  Widget build(BuildContext context) {
    final canSplitRow = enabled && _canSplit(LayoutAxis.horizontal);
    final canSplitCol = enabled && _canSplit(LayoutAxis.vertical);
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

    return _Section(
      title: 'Actions',
      children: [
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                icon: LucideIcons.columns2,
                label: 'Split Row',
                onPressed: canSplitRow
                    ? () => controller.split(node.id, axis: LayoutAxis.horizontal)
                    : null,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _ActionButton(
                icon: LucideIcons.rows2,
                label: 'Split Col',
                onPressed: canSplitCol
                    ? () => controller.split(node.id, axis: LayoutAxis.vertical)
                    : null,
              ),
            ),
            if (!isRoot) ...[
              const SizedBox(width: 6),
              _ActionButton(
                icon: LucideIcons.trash2,
                tooltip: 'Delete container',
                destructive: true,
                onPressed: enabled ? () => controller.removeNode(node.id) : null,
              ),
            ],
          ],
        ),
        if (split != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  icon: split.axis == LayoutAxis.horizontal
                      ? LucideIcons.alignHorizontalDistributeCenter
                      : LucideIcons.alignVerticalDistributeCenter,
                  label: 'Equalize',
                  tooltip: 'Reset flex children to equal 1.0fr sizes',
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
                child: _ActionButton(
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
  required final LayoutNode node,
  required final LayoutEditController controller,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final size = node.size;
    final mode = switch (size) {
      FlexSize() => _SizeMode.flex,
      FixedSize() => _SizeMode.fixed,
      FitContentSize() => _SizeMode.fit,
    };

    void updateSize(LayoutSize next, {Object? coalesceKey}) =>
        controller._update<LayoutNode>(node.id, (n) => n.withSize(next), coalesceKey: coalesceKey);

    LayoutSize withBounds({required double minExtent, required double? maxExtent}) {
      final clampedMin = minExtent.clamp(0.0, 2000.0);
      final clampedMax = maxExtent == null
          ? null
          : math.max(clampedMin, maxExtent.clamp(0.0, 4000.0));
      return switch (size) {
        FlexSize(:final weight) => FlexSize(weight, minExtent: clampedMin, maxExtent: clampedMax),
        FixedSize(:final pixels) => FixedSize(pixels, minExtent: clampedMin, maxExtent: clampedMax),
        FitContentSize() => FitContentSize(minExtent: clampedMin, maxExtent: clampedMax),
      };
    }

    return _Section(
      title: 'Sizing',
      children: [
        _SegmentedControl<_SizeMode>(
          value: mode,
          enabled: enabled,
          options: const [
            _SegmentOption(value: _SizeMode.flex, label: 'Flex'),
            _SegmentOption(value: _SizeMode.fixed, label: 'Fixed'),
            _SegmentOption(value: _SizeMode.fit, label: 'Fit'),
          ],
          onChanged: (nextMode) {
            if (nextMode == mode) return;
            updateSize(switch (nextMode) {
              _SizeMode.flex => FlexSize(
                1.0,
                minExtent: size.minExtent == 0.0 ? 16.0 : size.minExtent,
                maxExtent: size.maxExtent,
              ),
              _SizeMode.fixed => FixedSize(
                math.max(200.0, size.minExtent),
                minExtent: size.minExtent == 0.0 ? 16.0 : size.minExtent,
                maxExtent: size.maxExtent,
              ),
              _SizeMode.fit => FitContentSize(
                minExtent: size.minExtent == 16.0 ? 0.0 : size.minExtent,
                maxExtent: size.maxExtent,
              ),
            });
          },
        ),
        if (size is FlexSize) ...[
          const SizedBox(height: 8),
          _NumberInput(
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
          _NumberInput(
            fieldKey: '${node.id}_fixed',
            label: 'Size',
            value: size.pixels,
            min: 16.0,
            max: 4000.0,
            enabled: enabled,
            onCommit: (v, key) => updateSize(size.copyWith(pixels: v!), coalesceKey: key),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _NumberInput(
                fieldKey: '${node.id}_min',
                label: 'Min',
                value: size.minExtent,
                max: 2000.0,
                enabled: enabled,
                onCommit: (v, key) => updateSize(
                  withBounds(minExtent: v!, maxExtent: size.maxExtent),
                  coalesceKey: key,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _NumberInput(
                fieldKey: '${node.id}_max',
                label: 'Max',
                placeholder: 'Auto',
                value: size.maxExtent,
                min: size.minExtent,
                max: 4000.0,
                allowEmpty: true,
                enabled: enabled,
                onCommit: (v, key) => updateSize(
                  withBounds(minExtent: size.minExtent, maxExtent: v),
                  coalesceKey: key,
                ),
              ),
            ),
          ],
        ),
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
    final isHorizontal = node.axis == LayoutAxis.horizontal;
    final padding = node.padding;

    void updatePadding(EdgeInsets next, {Object? coalesceKey}) {
      widget.controller._update<LayoutNode>(
        node.id,
        (n) => n.withPadding(next),
        coalesceKey: coalesceKey,
      );
    }

    Widget padSide(String side, double value, EdgeInsets Function(double) apply) {
      return Expanded(
        child: _NumberInput(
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

    return _Section(
      title: 'Layout',
      children: [
        _PropertyRow(
          label: 'Direction',
          child: _SegmentedControl<LayoutAxis>(
            value: node.axis,
            enabled: enabled,
            options: [
              _SegmentOption(
                value: LayoutAxis.horizontal,
                label: 'Row',
                icon: node is SplitContainer
                    ? LucideIcons.columns2
                    : LucideIcons.rectangleHorizontal,
              ),
              _SegmentOption(
                value: LayoutAxis.vertical,
                label: 'Col',
                icon: node is SplitContainer ? LucideIcons.rows2 : LucideIcons.rectangleVertical,
              ),
            ],
            onChanged: (nextAxis) {
              if (nextAxis == node.axis) return;
              widget.controller._update<LayoutNode>(node.id, (n) => n.withAxis(nextAxis));
            },
          ),
        ),
        if (node is GroupContainer) ...[
          const SizedBox(height: 8),
          _PropertyRow(
            label: 'Main',
            child: _SegmentedControl<LayoutAlign>(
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
                  _SegmentOption(
                    value: value,
                    icon: isHorizontal ? hIcon : vIcon,
                    tooltip: value.label,
                  ),
              ],
              onChanged: (align) {
                if (align != node.mainAlignment) {
                  widget.controller._update<GroupContainer>(
                    node.id,
                    (g) => g.copyWith(mainAlignment: align),
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          _PropertyRow(
            label: 'Cross',
            child: _SegmentedControl<LayoutCrossAlign>(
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
                  _SegmentOption(
                    value: value,
                    icon: isHorizontal ? hIcon : vIcon,
                    tooltip: value.label,
                  ),
              ],
              onChanged: (align) {
                if (align != node.crossAlignment) {
                  widget.controller._update<GroupContainer>(
                    node.id,
                    (g) => g.copyWith(crossAlignment: align),
                  );
                }
              },
            ),
          ),
        ],
        const SizedBox(height: 8),
        switch (node) {
          SplitContainer(:final spacing) => _NumberInput(
            fieldKey: '${node.id}_spacing',
            label: 'Spacing',
            value: spacing,
            max: 64.0,
            enabled: enabled,
            onCommit: (v, key) => widget.controller._update<SplitContainer>(
              node.id,
              (s) => s.copyWith(spacing: v!),
              coalesceKey: key,
            ),
          ),
          GroupContainer(:final gap) => _NumberInput(
            fieldKey: '${node.id}_gap',
            label: 'Gap',
            value: gap,
            max: 48.0,
            enabled: enabled,
            onCommit: (v, key) => widget.controller._update<GroupContainer>(
              node.id,
              (g) => g.copyWith(gap: v!),
              coalesceKey: key,
            ),
          ),
        },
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
              _IconButton(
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
            _IconButton(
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
          _NumberInput(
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

// ====== Inspector Primitives =====================================================================

class const _Section({required final String title, required final List<Widget> children})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(vertical: 12),
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'inter',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.65,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    );
  }
}

class const _PropertyRow({required final String label, required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'inter',
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class const _SegmentOption<T>({
  required final T value,
  final String? label,
  final IconData? icon,
  final String? tooltip,
});

class const _SegmentedControl<T>({
  required final T value,
  required final List<_SegmentOption<T>> options,
  required final ValueChanged<T> onChanged,
  final bool enabled = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: options.map((option) {
          final selected = option.value == value;
          final foreground = !enabled
              ? colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
              : selected
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant;

          Widget content = Material(
            color: selected
                ? colorScheme.primaryContainer.withValues(alpha: enabled ? 1.0 : 0.45)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(3.5),
            child: InkWell(
              onTap: enabled ? () => onChanged(option.value) : null,
              borderRadius: BorderRadius.circular(3.5),
              hoverColor: selected
                  ? Colors.transparent
                  : colorScheme.onSurface.withValues(alpha: 0.06),
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (option.icon != null) Icon(option.icon, size: 12.5, color: foreground),
                    if (option.icon != null && option.label != null) const SizedBox(width: 4),
                    if (option.label != null)
                      Text(
                        option.label!,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );

          if (option.tooltip != null) {
            content = Tooltip(
              message: option.tooltip!,
              waitDuration: const Duration(milliseconds: 400),
              child: content,
            );
          }

          return Expanded(child: content);
        }).toList(),
      ),
    );
  }
}

class const _IconButton({
  required final IconData icon,
  required final String tooltip,
  required final VoidCallback? onPressed,
  final bool active = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(
            icon,
            size: 13,
            color: !enabled
                ? colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
                : active
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class const _ActionButton({
  required final IconData icon,
  final String? label,
  final String? tooltip,
  required final VoidCallback? onPressed,
  final bool destructive = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final baseColor = destructive ? colorScheme.error : colorScheme.onSurface;
    final foreground = enabled ? baseColor : colorScheme.onSurface.withValues(alpha: 0.35);

    Widget button = Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(5),
        hoverColor: baseColor.withValues(alpha: 0.08),
        splashColor: baseColor.withValues(alpha: 0.12),
        child: Container(
          height: 28,
          width: label == null ? 28 : null,
          padding: label == null ? null : const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: destructive && enabled
                  ? colorScheme.error.withValues(alpha: 0.35)
                  : colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: label == null
              ? Center(child: Icon(icon, size: 13, color: foreground))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 12.5, color: foreground),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );

    if (tooltip != null) {
      button = Tooltip(
        message: tooltip!,
        waitDuration: const Duration(milliseconds: 400),
        child: button,
      );
    }

    return button;
  }
}

class const _NumberInput({
  required final String fieldKey,
  required final String label,
  final String? unit = 'px',
  final String? placeholder,
  required final double? value,
  final double min = 0.0,
  required final double max,
  final double step = 1.0,
  final bool decimal = false,
  final bool allowEmpty = false,
  required final bool enabled,
  required final void Function(double? value, Object? coalesceKey) onCommit,
}) extends StatelessWidget {
  String _format(double? v) {
    if (v == null) return '';
    if (!decimal) return v.round().toString();
    final rounded = (v * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) return rounded.toStringAsFixed(1);
    return rounded.toString().replaceAll(RegExp(r'0+$'), '');
  }

  double _normalize(double raw) {
    final clamped = raw.clamp(min, max).toDouble();
    return decimal ? (clamped * 100).round() / 100 : clamped.roundToDouble();
  }

  @override
  Widget build(BuildContext context) {
    return _TextInput(
      fieldKey: fieldKey,
      value: _format(value),
      prefix: label,
      suffix: unit,
      placeholder: placeholder,
      enabled: enabled,
      textAlign: TextAlign.right,
      fontFamily: 'jetbrains_mono',
      fontSize: 11,
      placeholderFontSize: 10.5,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]')),
      ],
      onClear: (allowEmpty && value != null && enabled) ? () => onCommit(null, null) : null,
      onNudge: (direction, controller) {
        final delta = direction * step * (HardwareKeyboard.instance.isShiftPressed ? 10 : 1);
        final base = double.tryParse(controller.text.trim()) ?? value ?? min;
        final next = _normalize(base + delta);
        controller.text = _format(next);
        controller.selection = TextSelection.collapsed(offset: controller.text.length);
        if (next != value) onCommit(next, fieldKey);
      },
      onCommit: (text, controller) {
        final trimmed = text.trim();
        if (trimmed.isEmpty) {
          if (allowEmpty) {
            if (value != null) onCommit(null, null);
          } else {
            controller.text = _format(value);
          }
          return;
        }
        final parsed = double.tryParse(trimmed);
        if (parsed == null) {
          controller.text = _format(value);
          return;
        }
        final next = _normalize(parsed);
        controller.text = _format(next);
        if (next != value) onCommit(next, null);
      },
    );
  }
}

class const _TextInput({
  required final String fieldKey,
  required final String value,
  final String? prefix,
  final String? suffix,
  final String? placeholder,
  required final bool enabled,
  final TextAlign textAlign = TextAlign.left,
  final String fontFamily = 'inter',
  final double fontSize = 11.5,
  final double placeholderFontSize = 11.5,
  final TextInputType? keyboardType,
  final List<TextInputFormatter>? inputFormatters,
  final VoidCallback? onClear,
  final void Function(int direction, TextEditingController controller)? onNudge,
  required final void Function(String text, TextEditingController controller) onCommit,
}) extends StatefulWidget {
  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _skipBlurCommit = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _focusNode = FocusNode(
      debugLabel: 'inspector_field',
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;

        if (key == LogicalKeyboardKey.escape) {
          _skipBlurCommit = true;
          _controller.text = widget.value;
          _focusNode.unfocus();
          return KeyEventResult.handled;
        }

        if (widget.onNudge != null &&
            (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown)) {
          widget.onNudge!(key == LogicalKeyboardKey.arrowUp ? 1 : -1, _controller);
          return KeyEventResult.handled;
        }

        return KeyEventResult.ignored;
      },
    )..addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_TextInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final valueChanged = widget.value != oldWidget.value;
    if (widget.fieldKey != oldWidget.fieldKey ||
        (valueChanged && widget.value != _controller.text) ||
        (!_focusNode.hasFocus && widget.value != _controller.text)) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _skipBlurCommit = false;
      _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    } else {
      if (!_skipBlurCommit && _controller.text != widget.value) {
        widget.onCommit(_controller.text, _controller);
      }
      _skipBlurCommit = false;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final focused = _focusNode.hasFocus;

    return Listener(
      onPointerSignal: widget.onNudge == null
          ? null
          : (event) {
              if (!widget.enabled || !_focusNode.hasFocus || event is! PointerScrollEvent) return;
              final delta = event.scrollDelta.dy != 0 ? event.scrollDelta.dy : event.scrollDelta.dx;
              if (delta == 0) return;
              GestureBinding.instance.pointerSignalResolver.register(event, (_) {
                if (mounted && widget.enabled && _focusNode.hasFocus) {
                  widget.onNudge!(delta < 0 ? 1 : -1, _controller);
                }
              });
            },
      child: TapRegion(
        groupId: _focusNode,
        child: MouseRegion(
          cursor: widget.enabled ? SystemMouseCursors.text : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled
                ? () {
                    if (!_focusNode.hasFocus) _focusNode.requestFocus();
                  }
                : null,
            child: Container(
              height: 26,
              padding: widget.prefix == null ? const EdgeInsets.symmetric(horizontal: 8) : null,
              decoration: BoxDecoration(
                color: focused ? colorScheme.surface : colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: focused
                      ? colorScheme.primary
                      : colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                children: [
                  if (widget.prefix != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 7, right: 5),
                      child: Text(
                        widget.prefix!,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: widget.enabled ? 0.8 : 0.4,
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      groupId: _focusNode,
                      enabled: widget.enabled,
                      textAlign: widget.textAlign,
                      keyboardType: widget.keyboardType,
                      inputFormatters: widget.inputFormatters,
                      onTapOutside: (_) => _focusNode.unfocus(),
                      onSubmitted: (text) {
                        _skipBlurCommit = true;
                        if (text != widget.value) widget.onCommit(text, _controller);
                        _focusNode.unfocus();
                      },
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
                        fontSize: widget.fontSize,
                        color: widget.enabled
                            ? colorScheme.onSurface
                            : colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                      cursorWidth: 1.2,
                      cursorColor: colorScheme.primary,
                      decoration: InputDecoration(
                        isDense: true,
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: widget.placeholder,
                        hintStyle: TextStyle(
                          fontFamily: 'inter',
                          fontSize: widget.placeholderFontSize,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                  if (widget.suffix != null)
                    Padding(
                      padding: EdgeInsets.only(left: 3, right: widget.onClear != null ? 2 : 7),
                      child: Text(
                        widget.suffix!,
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 9.5,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                        ),
                      ),
                    )
                  else if (widget.prefix != null && widget.onClear == null)
                    const SizedBox(width: 7),
                  if (widget.onClear != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: widget.placeholder != null
                            ? 'Reset to ${widget.placeholder}'
                            : 'Clear',
                        waitDuration: const Duration(milliseconds: 400),
                        child: InkWell(
                          onTap: () {
                            if (_focusNode.hasFocus) {
                              _skipBlurCommit = true;
                              _focusNode.unfocus();
                            }
                            _controller.clear();
                            widget.onClear!();
                          },
                          borderRadius: BorderRadius.circular(3),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              LucideIcons.x,
                              size: 11,
                              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
