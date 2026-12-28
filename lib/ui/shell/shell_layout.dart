/// @docImport 'package:nordplayer/ui/shell/shell.dart';
/// @docImport 'package:nordplayer/ui/shell/title_bar/title_bar.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

/// Dockable panel types available inside the main [Shell].
enum ShellPanelType(final String label, final Size fallbackSize) {
  sidebar('Sidebar', Size(defaultSidebarWidth, 220.0)),
  content('Main Content', Size(360.0, 240.0)),
  playerBar('Player Bar', Size(520.0, defaultPlayerBarHeight));

  static ShellPanelType? tryFromName(String name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// Default width of the Sidebar pane in [defaultShellLayout].
const double defaultSidebarWidth = 160.0;

/// Default height of the Player Bar pane in [defaultShellLayout].
const double defaultPlayerBarHeight = 70.0;

/// Wraps a [Shell] panel (live or editor preview) so it fills bounded axes and falls back to
/// [fallbackSize] along unbounded axes (such as inside a [FitContentSize] pane).
Widget wrapShellPanel(
  Widget panel,
  LayoutWidgetRenderContext ctx, {
  Size fallbackSize = const Size(240.0, 160.0),
}) {
  if (ctx.isHorizontalGroup) {
    final sized = SizedBox(
      height: ctx.hasBoundedHeight ? double.infinity : fallbackSize.height,
      child: panel,
    );
    return ctx.hasBoundedWidth
        ? Expanded(child: sized)
        : SizedBox(width: fallbackSize.width, child: sized);
  }

  final sized = SizedBox(
    width: ctx.hasBoundedWidth ? double.infinity : fallbackSize.width,
    child: panel,
  );
  return ctx.hasBoundedHeight
      ? Expanded(child: sized)
      : SizedBox(height: fallbackSize.height, child: sized);
}

/// Resolves the Sidebar pane's fixed width from [shellRoot], falling back to
/// [defaultSidebarWidth] if the panel is absent or not fixed-width.
double resolveSidebarWidth(LayoutNode shellRoot) {
  return _resolvePanelFixedExtent(
    shellRoot,
    panelType: .sidebar,
    axis: .horizontal,
    fallback: defaultSidebarWidth,
  );
}

/// Resolves the Sidebar pane's solved height inside [shellRoot] for a window of [windowHeight]
/// (accounting for the pinned [TitleBar] and any vertical split siblings such as the Player Bar).
double resolveSidebarHeight(LayoutNode shellRoot, double windowHeight) {
  final shellBodyHeight = math.max(0.0, windowHeight - defaultTitleBarHeight);
  final group = _findPanelGroup(shellRoot, .sidebar);
  if (group == null) return shellBodyHeight;

  final path = LayoutOps.pathTo(shellRoot, group.id);
  var currentHeight = shellBodyHeight;
  for (var i = 0; i < path.length - 1; i++) {
    final parent = path[i];
    final child = path[i + 1];
    if (parent is! SplitContainer) continue;

    currentHeight = math.max(0.0, currentHeight - parent.padding.vertical);
    if (parent.axis != .vertical) continue;

    final childIndex = parent.children.indexWhere((c) => c.id == child.id);
    if (childIndex < 0) break;

    final totalSpacing = parent.children.length > 1
        ? parent.spacing * (parent.children.length - 1)
        : 0.0;
    final available = math.max(0.0, currentHeight - totalSpacing);
    final extents = solveSplitExtents(
      availableExtent: available,
      axis: parent.axis,
      sizes: [for (final c in parent.children) c.size],
      bounds: [for (final c in parent.children) c.bounds],
      fitExtents: List<double?>.filled(parent.children.length, null),
    );
    currentHeight = extents[childIndex];
  }

  return currentHeight;
}

/// Resolves the Player Bar pane's fixed height from [shellRoot], falling back to
/// [defaultPlayerBarHeight] if the panel is absent or not fixed-height.
double resolvePlayerBarHeight(LayoutNode shellRoot) {
  return _resolvePanelFixedExtent(
    shellRoot,
    panelType: .playerBar,
    axis: .vertical,
    fallback: defaultPlayerBarHeight,
  );
}

GroupContainer? _findPanelGroup(LayoutNode node, ShellPanelType panelType) {
  return switch (node) {
    GroupContainer(:final items) => items.any((i) => i.type == panelType.name) ? node : null,
    SplitContainer(:final children) =>
      children.map((c) => _findPanelGroup(c, panelType)).whereType<GroupContainer>().firstOrNull,
  };
}

double _resolvePanelFixedExtent(
  LayoutNode shellRoot, {
  required ShellPanelType panelType,
  required LayoutAxis axis,
  required double fallback,
}) {
  final group = _findPanelGroup(shellRoot, panelType);
  if (group == null) return fallback;

  final path = LayoutOps.pathTo(shellRoot, group.id);
  for (var i = path.length - 1; i >= 1; i--) {
    final parent = path[i - 1];
    final child = path[i];
    if (parent is SplitContainer && parent.axis == axis) {
      if (child.size case FixedSize(:final pixels)) {
        return child.bounds.clampExtent(pixels, axis);
      }
      break;
    }
  }
  return fallback;
}

/// Default Nordplayer shell layout: Sidebar (160px) + Main Content above, Player Bar below.
const LayoutNode defaultShellLayout = SplitContainer(
  id: 'shell_root',
  axis: .vertical,
  children: [
    SplitContainer(
      id: 'shell_body',
      size: FlexSize(1.0),
      bounds: LayoutBounds(minHeight: 16.0),
      axis: .horizontal,
      children: [
        GroupContainer(
          id: 'shell_sidebar',
          size: FixedSize(defaultSidebarWidth),
          bounds: LayoutBounds(minWidth: 140.0, maxWidth: 480.0),
          axis: .vertical,
          mainAlignment: .start,
          crossAlignment: .stretch,
          spacing: 0.0,
          items: [LayoutWidgetItem(id: 'w_sidebar', type: 'sidebar')],
        ),
        GroupContainer(
          id: 'shell_content',
          size: FlexSize(1.0),
          bounds: LayoutBounds(minWidth: 280.0),
          axis: .vertical,
          mainAlignment: .start,
          crossAlignment: .stretch,
          spacing: 0.0,
          items: [LayoutWidgetItem(id: 'w_content', type: 'content')],
        ),
      ],
    ),
    GroupContainer(
      id: 'shell_player_bar',
      size: FixedSize(defaultPlayerBarHeight),
      bounds: LayoutBounds(minHeight: 64.0, maxHeight: 140.0),
      axis: .horizontal,
      mainAlignment: .center,
      crossAlignment: .stretch,
      spacing: 0.0,
      items: [LayoutWidgetItem(id: 'w_player_bar', type: 'playerBar')],
    ),
  ],
);
