import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show Size;
import 'package:flutter/services.dart' show SystemMouseCursors;
import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar/tree_panel.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

Future<({LayoutEditorController controller, LayoutConfig layoutConfig, AppConfig appConfig})>
_createEditorController() async {
  final tempDir = Directory.systemTemp.createTempSync('nordplayer_editor_controller_test_');
  addTearDown(() => tempDir.deleteSync(recursive: true));

  final layoutConfig = await TypedConfig.initialize(
    configFile: File(p.join(tempDir.path, 'layout.json')),
    create: LayoutConfig.new,
    watchConfigFile: false,
    saveDefaultValues: false,
    schemaVersion: LayoutConfig.schemaVersion,
  );
  addTearDown(layoutConfig.dispose);

  final appConfig = await TypedConfig.initialize(
    configFile: File(p.join(tempDir.path, 'app.json')),
    create: AppConfig.new,
    watchConfigFile: false,
    saveDefaultValues: false,
    schemaVersion: AppConfig.schemaVersion,
  );
  addTearDown(appConfig.dispose);

  final controller = LayoutEditorController(
    layoutConfig: layoutConfig,
    editorConfig: appConfig.layoutEditor,
  );
  addTearDown(controller.dispose);

  return (controller: controller, layoutConfig: layoutConfig, appConfig: appConfig);
}

void main() {
  group('LayoutEditorController', () {
    test(
      'tracks dirty/non-default zones, saves, reverts, resets, and clears saved state',
      () async {
        final (:controller, :layoutConfig, appConfig: _) = await _createEditorController();

        expect(controller.dirtyZones, isEmpty);
        expect(controller.nonDefaultZones, isEmpty);
        expect(controller.justSaved.value, isFalse);

        // Edit active zone (Shell) and verify dirty + non-default tracking.
        controller.activeController.renameNode('shell_root', 'Custom Shell');
        expect(controller.dirtyZones, <LayoutZone>{.shell});
        expect(controller.nonDefaultZones, <LayoutZone>{.shell});

        // Revert restores saved layout and clears dirty state.
        controller.revertActiveZone();
        expect(controller.dirtyZones, isEmpty);
        expect(controller.draftOf(.shell), defaultShellLayout);

        // Edit two zones, save all, and verify persistence + saved feedback lifecycle.
        controller.activeController.renameNode('shell_root', 'Saved Shell');
        controller.selectZone(.playerBar);
        controller.activeController.renameNode(defaultPlayerBarLayout.id, 'Saved Player Bar');
        expect(controller.dirtyZones, <LayoutZone>{.shell, .playerBar});

        expect(controller.saveAllLayouts(), isTrue);
        expect(controller.dirtyZones, isEmpty);
        expect(controller.justSaved.value, isTrue);
        expect(layoutConfig.shellLayout.value.name, 'Saved Shell');
        expect(layoutConfig.playerBarLayout.value.name, 'Saved Player Bar');
        expect(controller.saveAllLayouts(), isFalse); // No dirty zones left.

        // Resetting an inactive zone notifies session listeners and marks it dirty (differs from saved).
        var sessionNotifications = 0;
        controller.addListener(() => sessionNotifications++);
        controller.resetZoneToDefault(.shell);
        expect(sessionNotifications, greaterThan(0));
        expect(controller.justSaved.value, isFalse);
        expect(controller.dirtyZones, <LayoutZone>{.shell});
        expect(controller.nonDefaultZones, <LayoutZone>{.playerBar});

        // Saving a zone reverted to default resets its config entry back to default cleanly.
        expect(controller.saveAllLayouts(), isTrue);
        expect(layoutConfig.shellLayout.value, defaultShellLayout);
      },
    );

    test('resolves frame metrics, preset sizes, and content-to-window resizing across zones', () async {
      final (:controller, layoutConfig: _, appConfig: _) = await _createEditorController();
      const hostWindow = Size(1280, 800);

      // Shell & Now Playing track full simulated window and allow both axes to resize.
      final shellMetrics = controller.resolveFrameMetrics(hostWindow);
      expect(shellMetrics.contentSize, hostWindow);
      expect(shellMetrics.canResizeWidth, isTrue);
      expect(shellMetrics.canResizeHeight, isTrue);

      // Title Bar & Player Bar lock height to their resolved bar heights.
      controller.selectZone(.titleBar);
      final titleBarMetrics = controller.resolveFrameMetrics(hostWindow);
      expect(titleBarMetrics.contentSize, const Size(1280, defaultTitleBarHeight));
      expect(titleBarMetrics.canResizeWidth, isTrue);
      expect(titleBarMetrics.canResizeHeight, isFalse);
      expect(
        controller.resolvePresetOptionSize(.fhd, hostWindow),
        const Size(1920, defaultTitleBarHeight),
      );

      controller.selectZone(.playerBar);
      final playerBarMetrics = controller.resolveFrameMetrics(hostWindow);
      expect(playerBarMetrics.contentSize, const Size(1280, defaultPlayerBarHeight));
      expect(playerBarMetrics.canResizeHeight, isFalse);

      // Sidebar locks width to Shell's sidebar pane and computes height from Shell + window height.
      controller.selectZone(.sidebar);
      final sidebarMetrics = controller.resolveFrameMetrics(hostWindow);
      expect(sidebarMetrics.canResizeWidth, isFalse);
      expect(sidebarMetrics.canResizeHeight, isTrue);
      expect(sidebarMetrics.contentSize.width, defaultSidebarWidth);
      expect(
        sidebarMetrics.contentSize.height,
        800 - defaultTitleBarHeight - defaultPlayerBarHeight,
      );

      // Resizing Sidebar content height adjusts the simulated window height by the same delta.
      controller.updateWindowSizeFromContent(
        Size(sidebarMetrics.contentSize.width, sidebarMetrics.contentSize.height + 100),
        hostWindow,
      );
      expect(controller.customWindowSize, const Size(1280, 900));

      // Resizing Title Bar width updates width while preserving custom window height.
      controller.selectZone(.titleBar);
      controller.updateWindowSizeFromContent(const Size(1000, defaultTitleBarHeight), hostWindow);
      expect(controller.customWindowSize, const Size(1000, 900));

      // Selecting a preset clears customWindowSize.
      controller.selectWindowSizePreset(.fhd);
      expect(controller.customWindowSize, isNull);
      expect(controller.windowSizePreset, WindowSizePreset.fhd);
    });

    test('validates JSON import/export and respects preview lock', () async {
      final (:controller, layoutConfig: _, appConfig: _) = await _createEditorController();

      // Single-zone paste updates draft and sets non-error status.
      controller.selectZone(.titleBar);
      final customTitleBar = defaultTitleBarLayout.withName('Compact Bar');
      expect(controller.applyActiveZoneJson(encodeZoneLayoutJson(customTitleBar)), isTrue);
      expect(controller.draftOf(.titleBar), customTitleBar);
      expect(controller.statusMessage.value?.isError, isFalse);

      // Pasting identical JSON is a no-op with informational status.
      expect(controller.applyActiveZoneJson(controller.encodeActiveZoneJson()), isFalse);
      expect(controller.statusMessage.value?.isError, isFalse);

      // Wrong-zone widget or malformed JSON reports error status without mutating draft.
      expect(controller.applyActiveZoneJson('{not json'), isFalse);
      expect(controller.statusMessage.value?.isError, isTrue);
      expect(controller.applyActiveZoneJson(encodeZoneLayoutJson(defaultPlayerBarLayout)), isFalse);
      expect(controller.statusMessage.value?.isError, isTrue);
      expect(controller.draftOf(.titleBar), customTitleBar);

      // All-zones paste updates changed zones cleanly and rejects invalid bundles atomically.
      final bundle = jsonEncode({
        LayoutZone.shell.jsonKey: defaultShellLayout.withName('Bundled Shell').toJson(),
        LayoutZone.playerBar.jsonKey: defaultPlayerBarLayout.withName('Bundled Bar').toJson(),
      });
      expect(controller.applyAllZonesJson(bundle), isTrue);
      expect(controller.draftOf(.shell).name, 'Bundled Shell');
      expect(controller.draftOf(.playerBar).name, 'Bundled Bar');

      // Preview mode blocks pasting.
      controller.togglePreview();
      expect(controller.applyActiveZoneJson(encodeZoneLayoutJson(defaultTitleBarLayout)), isFalse);
      expect(controller.applyAllZonesJson(bundle), isFalse);
    });

    test(
      'manages dock toggles, left-bar persistence, static theme, and ValueNotifier isolation',
      () async {
        final (:controller, layoutConfig: _, :appConfig) = await _createEditorController();

        // Left dock switches, collapses, and reopens last active panel via no-arg toggle.
        expect(controller.activeLeftPanel, EditorLeftPanel.tree);
        controller.toggleLeftPanel(.widgets);
        expect(controller.activeLeftPanel, EditorLeftPanel.widgets);
        controller.toggleLeftPanel(.widgets);
        expect(controller.activeLeftPanel, isNull);
        controller.toggleLeftPanel();
        expect(controller.activeLeftPanel, EditorLeftPanel.widgets);

        // Right dock and static theme toggles.
        controller.toggleRightBar();
        expect(controller.showRightBar, isFalse);
        final initialStatic = appConfig.layoutEditor.useStaticTheme.value;
        controller.toggleStaticTheme();
        expect(appConfig.layoutEditor.useStaticTheme.value, !initialStatic);

        // Left-bar width clamps, commits to config, and resets.
        controller.resizeLeftBar(1000);
        expect(controller.leftBarWidth.value, LayoutEditorController.maxLeftBarWidth);
        controller.commitLeftBarWidth();
        expect(appConfig.layoutEditor.leftBarWidth.value, LayoutEditorController.maxLeftBarWidth);
        controller.resetLeftBarWidth();
        expect(controller.leftBarWidth.value, appConfig.layoutEditor.leftBarWidth.defaultValue);

        // Transient feedback/drag ValueNotifiers notify only their own listeners, not the
        // broader session ChangeNotifier, and drag state resets on zone switch.
        var sessionNotifications = 0;
        controller.addListener(() => sessionNotifications++);
        controller.setCursorOverride(SystemMouseCursors.grabbing);
        controller.setDraggingRemovable(true);
        controller.showStatus('Copied JSON');
        controller.clearStatus();
        expect(sessionNotifications, 0);
        expect(controller.cursorOverride.value, SystemMouseCursors.grabbing);
        expect(controller.isDraggingRemovable.value, isTrue);
        expect(controller.statusMessage.value, isNull);

        controller.selectZone(.nowPlaying);
        expect(sessionNotifications, 1);
        expect(controller.cursorOverride.value, isNull);
        expect(controller.isDraggingRemovable.value, isFalse);
      },
    );
  });

  group('resolveTreeDrop', () {
    const sampleTree = SplitContainer(
      id: 'root',
      name: 'Root',
      axis: .horizontal,
      children: [
        SplitContainer(
          id: 'left_col',
          name: 'Left Col',
          axis: .vertical,
          children: [
            GroupContainer(
              id: 'g1',
              name: 'Group One',
              items: [
                LayoutWidgetItem(id: 'w1', type: 'playPause'),
                LayoutWidgetItem(id: 'w2', type: 'next'),
              ],
            ),
            GroupContainer(id: 'g2', name: 'Group Two'),
          ],
        ),
        GroupContainer(
          id: 'right_g',
          name: 'Right Pane',
          items: [LayoutWidgetItem(id: 'w3', type: 'previous')],
        ),
      ],
    );

    ContainerTreeEntry containerEntry(
      LayoutNode node, {
      required int depth,
      String? parentSplitId,
      int? indexInParent,
      bool hasChildren = false,
      bool isExpanded = true,
    }) => ContainerTreeEntry(
      targetNodeId: node.id,
      depth: depth,
      node: node,
      parentSplitId: parentSplitId,
      indexInParent: indexInParent,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
    );

    test('resolves container before/after, expanded-split inside, swap, and root drops', () {
      final controller = LayoutEditController(initialRoot: sampleTree);
      addTearDown(controller.dispose);

      final leftCol = sampleTree.children[0] as SplitContainer;
      final rightGroup = sampleTree.children[1] as GroupContainer;
      final g1 = leftCol.children[0] as GroupContainer;
      final expandedLeftEntry = containerEntry(
        leftCol,
        depth: 1,
        parentSplitId: 'root',
        indexInParent: 0,
        hasChildren: true,
        isExpanded: true,
      );

      // Top 30% of Left Col -> reorder Right Pane before Left Col.
      final beforeDrop = resolveTreeDrop(
        controller: controller,
        target: expandedLeftEntry,
        dragData: const LayoutNodeDragPayload(nodeId: 'right_g'),
        verticalFraction: 0.10,
      );
      expect(beforeDrop?.edge, TreeDropEdge.before);
      expect(beforeDrop?.badge, isNull);
      beforeDrop!.apply();
      expect((controller.draft as SplitContainer).children.map((c) => c.id), [
        'right_g',
        'left_col',
      ]);

      // Bottom 30% of an EXPANDED split reserves the lower zone for moving INSIDE (not after).
      final expandedAfterProbe = resolveTreeDrop(
        controller: controller,
        target: containerEntry(
          leftCol,
          depth: 1,
          parentSplitId: 'root',
          indexInParent: 1,
          hasChildren: true,
          isExpanded: true,
        ),
        dragData: const LayoutNodeDragPayload(nodeId: 'right_g'),
        verticalFraction: 0.90,
      );
      expect(expandedAfterProbe?.edge, TreeDropEdge.inside);
      expect(expandedAfterProbe?.badge, 'INSIDE');

      // Collapsed split allows .after on the bottom 30%, while self-drop returns null.
      final collapsedAfter = resolveTreeDrop(
        controller: controller,
        target: containerEntry(
          leftCol,
          depth: 1,
          parentSplitId: 'root',
          indexInParent: 1,
          hasChildren: true,
          isExpanded: false,
        ),
        dragData: const LayoutNodeDragPayload(nodeId: 'right_g'),
        verticalFraction: 0.90,
      );
      expect(collapsedAfter?.edge, TreeDropEdge.after);
      expect(
        resolveTreeDrop(
          controller: controller,
          target: expandedLeftEntry,
          dragData: const LayoutNodeDragPayload(nodeId: 'left_col'),
          verticalFraction: 0.50,
        ),
        isNull,
      );

      // Applying the INSIDE proposal reparents Right Pane into Left Col (unwrapping root).
      expandedAfterProbe!.apply();
      final afterReparent = controller.draft as SplitContainer;
      expect(afterReparent.id, 'left_col');
      expect(afterReparent.children.map((c) => c.id), ['g1', 'g2', 'right_g']);

      // Center of a GroupContainer proposes SWAP.
      final swapDrop = resolveTreeDrop(
        controller: controller,
        target: containerEntry(
          rightGroup,
          depth: 1,
          parentSplitId: 'left_col',
          indexInParent: 2,
          hasChildren: true,
        ),
        dragData: const LayoutNodeDragPayload(nodeId: 'g1'),
        verticalFraction: 0.50,
      );
      expect(swapDrop?.edge, TreeDropEdge.inside);
      expect(swapDrop?.badge, 'SWAP');
      swapDrop!.apply();
      expect((controller.draft as SplitContainer).children.map((c) => c.id), [
        'right_g',
        'g2',
        'g1',
      ]);

      // Dropping onto a SplitContainer root from a nested child moves into root; g1 is already
      // a direct child at end so moving to root end is a no-op -> returns null.
      expect(
        resolveTreeDrop(
          controller: controller,
          target: containerEntry(controller.draft, depth: 0, hasChildren: true),
          dragData: LayoutNodeDragPayload(nodeId: g1.id),
          verticalFraction: 0.50,
        ),
        isNull,
      );
    });

    test('resolves widget before/after/into-group drops and rejects no-op moves', () {
      final controller = LayoutEditController(initialRoot: sampleTree);
      addTearDown(controller.dispose);

      final leftCol = sampleTree.children[0] as SplitContainer;
      final g1 = leftCol.children[0] as GroupContainer;
      final g2 = leftCol.children[1] as GroupContainer;
      final w1 = g1.items[0];
      final w2 = g1.items[1];

      final w2Entry = WidgetTreeEntry(
        targetNodeId: 'g1',
        depth: 3,
        item: w2,
        widgetLabel: 'Next',
        indexInParent: 1,
      );

      // Dragging w1 onto top half of w2 is a no-op (already right before w2) -> null.
      expect(
        resolveTreeDrop(
          controller: controller,
          target: w2Entry,
          dragData: LayoutWidgetDragPayload(widgetType: w1.type, sourceWidgetId: w1.id),
          verticalFraction: 0.25,
        ),
        isNull,
      );

      // Dragging w1 onto bottom half of w2 reorders w1 after w2.
      final afterW2 = resolveTreeDrop(
        controller: controller,
        target: w2Entry,
        dragData: LayoutWidgetDragPayload(widgetType: w1.type, sourceWidgetId: w1.id),
        verticalFraction: 0.75,
      );
      expect(afterW2?.edge, TreeDropEdge.after);
      expect(afterW2?.isWidget, isTrue);
      afterW2!.apply();
      expect(
        (LayoutOps.findNode(controller.draft, 'g1')! as GroupContainer).items.map((i) => i.id),
        ['w2', 'w1'],
      );

      // Dragging w1 onto Group Two proposes INTO -> moves widget into g2.
      final intoG2 = resolveTreeDrop(
        controller: controller,
        target: containerEntry(g2, depth: 2, parentSplitId: 'left_col', indexInParent: 1),
        dragData: LayoutWidgetDragPayload(widgetType: w1.type, sourceWidgetId: w1.id),
        verticalFraction: 0.50,
      );
      expect(intoG2?.edge, TreeDropEdge.inside);
      expect(intoG2?.badge, 'INTO');
      intoG2!.apply();
      expect(
        (LayoutOps.findNode(controller.draft, 'g1')! as GroupContainer).items.map((i) => i.id),
        ['w2'],
      );
      expect(
        (LayoutOps.findNode(controller.draft, 'g2')! as GroupContainer).items.map((i) => i.id),
        ['w1'],
      );

      // Dropping a widget onto a SplitContainer or onto itself returns null.
      expect(
        resolveTreeDrop(
          controller: controller,
          target: containerEntry(leftCol, depth: 1, parentSplitId: 'root', indexInParent: 0),
          dragData: LayoutWidgetDragPayload(widgetType: w1.type, sourceWidgetId: w1.id),
          verticalFraction: 0.50,
        ),
        isNull,
      );
      expect(
        resolveTreeDrop(
          controller: controller,
          target: w2Entry,
          dragData: LayoutWidgetDragPayload(widgetType: w2.type, sourceWidgetId: w2.id),
          verticalFraction: 0.75,
        ),
        isNull,
      );
    });
  });
}
