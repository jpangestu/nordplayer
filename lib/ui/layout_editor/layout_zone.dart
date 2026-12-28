/// @docImport 'package:nordplayer/ui/layout_editor/layout_editor.dart';
library;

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
  required final String description,
  required final IconData icon,
  required final int maxNestingDepth,
}) {
  shell(
    label: 'Shell',
    description: 'Sidebar, main content, and player bar',
    icon: LucideIcons.layoutDashboard,
    maxNestingDepth: 3,
  ),
  titleBar(
    label: 'Title Bar',
    description: 'App branding, performance metrics, and window controls',
    icon: LucideIcons.panelTop,
    maxNestingDepth: 3,
  ),
  sidebar(
    label: 'Sidebar',
    description: 'Navigation items and sidebar sections',
    icon: LucideIcons.panelLeft,
    maxNestingDepth: 3,
  ),
  playerBar(
    label: 'Player Bar',
    description: 'Track info, playback controls, and volume',
    icon: LucideIcons.music,
    maxNestingDepth: 4,
  ),
  nowPlaying(
    label: 'Now Playing',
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
