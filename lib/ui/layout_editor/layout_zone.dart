/// @docImport 'package:nordplayer/ui/layout_editor/layout_editor.dart';
library;

import 'dart:convert';

import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/now_playing/now_playing_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:typed_config/typed_config.dart';

/// Metadata for a placeable widget within a [LayoutZone].
class const LayoutWidgetDescriptor({required final String type, required final String label});

/// Editable layout zones supported by the [LayoutEditor].
enum LayoutZone({
  required final String label,
  required final String jsonKey,
  required final String description,
  required final IconData icon,
  required final int maxNestingDepth,
}) {
  shell(
    label: 'Shell',
    jsonKey: 'shellLayout',
    description: 'Sidebar, main content, and player bar',
    icon: LucideIcons.layoutDashboard,
    maxNestingDepth: 3,
  ),
  titleBar(
    label: 'Title Bar',
    jsonKey: 'titleBarLayout',
    description: 'App branding, performance metrics, and window controls',
    icon: LucideIcons.panelTop,
    maxNestingDepth: 3,
  ),
  sidebar(
    label: 'Sidebar',
    jsonKey: 'sidebarLayout',
    description: 'Navigation items and sidebar sections',
    icon: LucideIcons.panelLeft,
    maxNestingDepth: 3,
  ),
  playerBar(
    label: 'Player Bar',
    jsonKey: 'playerBarLayout',
    description: 'Track info, playback controls, and volume',
    icon: LucideIcons.music,
    maxNestingDepth: 4,
  ),
  nowPlaying(
    label: 'Now Playing',
    jsonKey: 'nowPlayingLayout',
    description: 'Full-window artwork, track controls, and lyrics',
    icon: LucideIcons.disc3,
    maxNestingDepth: 5,
  );

  ConfigEntry<LayoutNode> configEntry(LayoutConfig config) => switch (this) {
    .shell => config.shellLayout,
    .titleBar => config.titleBarLayout,
    .sidebar => config.sidebarLayout,
    .playerBar => config.playerBarLayout,
    .nowPlaying => config.nowPlayingLayout,
  };

  Set<String> get requiredWidgetTypes => switch (this) {
    .titleBar => requiredTitleBarWidgetTypes,
    _ => const {},
  };

  List<LayoutWidgetDescriptor> get widgets => switch (this) {
    .shell => [
      for (final type in ShellPanelType.values)
        LayoutWidgetDescriptor(type: type.name, label: type.label),
    ],
    .titleBar => [
      for (final type in TitleBarWidgetType.values)
        LayoutWidgetDescriptor(type: type.name, label: type.label),
    ],
    .sidebar => [
      for (final type in SidebarWidgetType.values)
        LayoutWidgetDescriptor(type: type.name, label: type.label),
    ],
    .playerBar => [
      for (final type in PlayerBarWidgetType.values)
        LayoutWidgetDescriptor(type: type.name, label: type.label),
    ],
    .nowPlaying => [
      for (final type in NowPlayingWidgetType.values)
        LayoutWidgetDescriptor(type: type.name, label: type.label),
    ],
  };

  String labelForWidget(String widgetType) => switch (this) {
    .shell => ShellPanelType.tryFromName(widgetType)?.label ?? widgetType,
    .titleBar => TitleBarWidgetType.tryFromName(widgetType)?.label ?? widgetType,
    .sidebar => SidebarWidgetType.tryFromName(widgetType)?.label ?? widgetType,
    .playerBar => PlayerBarWidgetType.tryFromName(widgetType)?.label ?? widgetType,
    .nowPlaying => NowPlayingWidgetType.tryFromName(widgetType)?.label ?? widgetType,
  };
}

// ====== Layout JSON Transfer =====================================================================

const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

/// Formats a single zone's [LayoutNode] as pretty-printed JSON.
String encodeZoneLayoutJson(LayoutNode root) => _prettyJsonEncoder.convert(root.toJson());

/// Formats a map of zone layouts as a single JSON object matching `layout.json` keys.
String encodeAllZonesLayoutJson(Map<LayoutZone, LayoutNode> layouts) => _prettyJsonEncoder.convert({
  for (final zone in LayoutZone.values)
    if (layouts[zone] case final root?) zone.jsonKey: root.toJson(),
});

({dynamic value, String? error}) _tryDecodeJson(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (value: null, error: 'Clipboard is empty');
  try {
    return (value: jsonDecode(trimmed), error: null);
  } on FormatException {
    return (value: null, error: 'Clipboard does not contain valid JSON');
  }
}

/// Parses and validates a single zone's layout from [raw] JSON.
///
/// Accepts either a standalone node object or an all-zones bundle containing [zone]'s key.
({LayoutNode? node, String? error}) decodeZoneLayoutJson(LayoutZone zone, String raw) {
  final decoded = _tryDecodeJson(raw);
  if (decoded.error != null) return (node: null, error: decoded.error);

  final dynamic candidate = switch (decoded.value) {
    final Map<dynamic, dynamic> map when map.containsKey('node') => map,
    final Map<dynamic, dynamic> map when map.containsKey(zone.jsonKey) => map[zone.jsonKey],
    final Map<dynamic, dynamic> map when map.containsKey(zone.name) => map[zone.name],
    final other => other,
  };
  return _validateZoneLayout(zone, candidate);
}

/// Parses and validates one or more zone layouts from an all-zones [raw] JSON object.
///
/// Validation is all-or-nothing: if any included zone is invalid, returns its error without
/// applying partial updates.
({Map<LayoutZone, LayoutNode>? layouts, String? error}) decodeAllZonesLayoutJson(String raw) {
  final decoded = _tryDecodeJson(raw);
  if (decoded.error != null) return (layouts: null, error: decoded.error);

  final rawMap = decoded.value;
  if (rawMap is! Map) {
    return (layouts: null, error: 'Expected a JSON object mapping layout zones');
  }

  final parsed = <LayoutZone, LayoutNode>{};
  for (final zone in LayoutZone.values) {
    final hasKey = rawMap.containsKey(zone.jsonKey) || rawMap.containsKey(zone.name);
    if (!hasKey) continue;
    final entry = rawMap.containsKey(zone.jsonKey) ? rawMap[zone.jsonKey] : rawMap[zone.name];
    final result = _validateZoneLayout(zone, entry);
    if (result.error != null || result.node == null) {
      return (layouts: null, error: '${zone.label}: ${result.error}');
    }
    parsed[zone] = result.node!;
  }

  if (parsed.isEmpty) {
    return (layouts: null, error: 'No recognized layout zones found in JSON');
  }
  return (layouts: parsed, error: null);
}

({LayoutNode? node, String? error}) _validateZoneLayout(LayoutZone zone, dynamic json) {
  final parsed = LayoutNode.tryFromJson(json);
  if (parsed == null) return (node: null, error: 'Invalid layout structure');

  final normalized = _deduplicateLayoutIds(LayoutOps.normalize(parsed));
  final validTypes = {for (final descriptor in zone.widgets) descriptor.type};
  final unknownType = _findUnknownWidgetType(normalized, validTypes);
  if (unknownType != null) {
    return (node: null, error: "Unknown widget '$unknownType' for ${zone.label}");
  }

  final missingRequired = [
    for (final type in zone.requiredWidgetTypes)
      if (!LayoutOps.containsWidgetType(normalized, type)) zone.labelForWidget(type),
  ];
  if (missingRequired.isNotEmpty) {
    return (node: null, error: 'Missing required widget: ${missingRequired.join(', ')}');
  }

  if (LayoutOps.maxDepth(normalized) > zone.maxNestingDepth) {
    return (
      node: null,
      error: 'Exceeds max nesting depth (${zone.maxNestingDepth}) for ${zone.label}',
    );
  }

  return (node: normalized, error: null);
}

String? _findUnknownWidgetType(LayoutNode node, Set<String> validTypes) {
  return switch (node) {
    GroupContainer(:final items) =>
      items.where((item) => !validTypes.contains(item.type)).firstOrNull?.type,
    SplitContainer(:final children) =>
      children
          .map((child) => _findUnknownWidgetType(child, validTypes))
          .whereType<String>()
          .firstOrNull,
  };
}

LayoutNode _deduplicateLayoutIds(LayoutNode root) {
  final seenNodeIds = <String>{};
  final seenWidgetIds = <String>{};

  LayoutNode visit(LayoutNode node) {
    final nodeId = seenNodeIds.add(node.id)
        ? node.id
        : nextLayoutId(node is SplitContainer ? 's' : 'g');
    seenNodeIds.add(nodeId);

    switch (node) {
      case SplitContainer(:final children):
        var changed = nodeId != node.id;
        final nextChildren = [
          for (final child in children)
            () {
              final next = visit(child);
              if (!identical(next, child)) changed = true;
              return next;
            }(),
        ];
        return changed ? node.copyWith(id: nodeId, children: nextChildren) : node;
      case GroupContainer(:final items):
        var changed = nodeId != node.id;
        final nextItems = [
          for (final item in items)
            () {
              if (seenWidgetIds.add(item.id)) return item;
              changed = true;
              final nextId = nextLayoutId('w');
              seenWidgetIds.add(nextId);
              return LayoutWidgetItem(id: nextId, type: item.type, size: item.size);
            }(),
        ];
        return changed ? node.copyWith(id: nodeId, items: nextItems) : node;
    }
  }

  return visit(root);
}
