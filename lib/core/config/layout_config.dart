// ignore_for_file: type_init_formals

import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/now_playing/now_playing_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:typed_config/typed_config.dart';

final class LayoutConfig(ConfigBuilder super.builder) extends TypedConfig {
  static const schemaVersion = 1;

  final shellLayout = builder.define<LayoutNode>(
    'shellLayout',
    defaultShellLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultShellLayout,
    toJson: (value) => value.toJson(),
  );

  final titleBarLayout = builder.define<LayoutNode>(
    'titleBarLayout',
    defaultTitleBarLayout,
    fromJson: (json) {
      final parsed = LayoutNode.tryFromJson(json);
      if (parsed == null ||
          !LayoutOps.containsAllWidgetTypes(parsed, requiredTitleBarWidgetTypes)) {
        return defaultTitleBarLayout;
      }
      return parsed;
    },
    toJson: (value) => value.toJson(),
  );

  final sidebarLayout = builder.define<LayoutNode>(
    'sidebarLayout',
    defaultSidebarLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultSidebarLayout,
    toJson: (value) => value.toJson(),
  );

  final playerBarLayout = builder.define<LayoutNode>(
    'playerBarLayout',
    defaultPlayerBarLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultPlayerBarLayout,
    toJson: (value) => value.toJson(),
  );

  final nowPlayingLayout = builder.define<LayoutNode>(
    'nowPlayingLayout',
    defaultNowPlayingLayout,
    fromJson: (json) => LayoutNode.tryFromJson(json) ?? defaultNowPlayingLayout,
    toJson: (value) => value.toJson(),
  );
}
