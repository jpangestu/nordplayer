import 'package:material_ui/material_ui.dart' show EdgeInsets;
import 'package:nordplayer/core/layout/layout.dart';

/// Fixed height of the [TitleBar].
const double defaultTitleBarHeight = 34.0;

/// Dockable widget types available inside the [TitleBar].
enum const TitleBarWidgetType(final String label) {
  appLogo('App Logo'),
  appTitle('App Title'),
  performanceIndicator('Performance Readout'),
  backgroundTasksButton('Background Tasks'),
  performanceButton('Performance Panel'),
  windowControls('Window Controls');

  static TitleBarWidgetType? tryFromName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Widget types that must always remain present in the [TitleBar] layout.
const Set<String> requiredTitleBarWidgetTypes = {'windowControls'};

/// Default Nordplayer title bar layout:
/// - Left (fit-content): App Logo + App Title
/// - Center (1fr): flexible drag space with right-aligned Performance Readout
/// - Actions (fit-content): Background Tasks and Performance Panel popover toggles
/// - Window Controls (fit-content): platform minimize / maximize / close buttons
const LayoutNode defaultTitleBarLayout = SplitContainer(
  id: 'tb_root',
  name: 'Title Bar',
  axis: LayoutAxis.horizontal,
  spacing: 8.0,
  children: [
    GroupContainer(
      id: 'tb_brand',
      name: 'Brand',
      size: FitContentSize(),
      padding: EdgeInsets.only(left: 12.0),
      spacing: 6.0,
      items: [
        LayoutWidgetItem(id: 'tb_w_logo', type: 'appLogo'),
        LayoutWidgetItem(id: 'tb_w_title', type: 'appTitle'),
      ],
    ),
    GroupContainer(
      id: 'tb_center',
      name: 'Center',
      size: FlexSize(1.0, minExtent: 0.0),
      mainAlignment: LayoutAlign.end,
      spacing: 4.0,
      items: [LayoutWidgetItem(id: 'tb_w_perf_indicator', type: 'performanceIndicator')],
    ),
    GroupContainer(
      id: 'tb_actions',
      name: 'Actions',
      size: FitContentSize(),
      padding: EdgeInsets.only(right: 4.0),
      spacing: 4.0,
      items: [
        LayoutWidgetItem(id: 'tb_w_bg_tasks_button', type: 'backgroundTasksButton'),
        LayoutWidgetItem(id: 'tb_w_perf_button', type: 'performanceButton'),
      ],
    ),
    GroupContainer(
      id: 'tb_window_controls',
      name: 'Window Controls',
      size: FitContentSize(),
      crossAlignment: LayoutCrossAlign.stretch,
      items: [LayoutWidgetItem(id: 'tb_w_window_controls', type: 'windowControls')],
    ),
  ],
);
