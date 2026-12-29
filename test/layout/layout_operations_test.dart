import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/now_playing/now_playing_layout.dart';
import 'package:nordplayer/ui/shell/player_bar/player_bar_layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/sidebar/sidebar_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

void main() {
  group('Serialization, presets & LayoutConfig', () {
    test('all default zone layouts are normalized and round-trip through JSON identically', () {
      const presets = {
        'shell': defaultShellLayout,
        'titleBar': defaultTitleBarLayout,
        'sidebar': defaultSidebarLayout,
        'playerBar': defaultPlayerBarLayout,
        'nowPlaying': defaultNowPlayingLayout,
      };

      for (final entry in presets.entries) {
        final preset = entry.value;
        expect(LayoutOps.normalize(preset), preset, reason: '${entry.key} must be normalized');
        final decoded = LayoutNode.tryFromJson(jsonDecode(jsonEncode(preset.toJson())));
        expect(decoded, preset, reason: '${entry.key} JSON round-trip mismatch');
      }
    });

    test(
      'JSON parsing clamps out-of-range values, rejects empty splits, and avoids ID collisions',
      () {
        expect(LayoutNode.tryFromJson('invalid'), isNull);
        expect(LayoutNode.tryFromJson({'node': 'split', 'children': const []}), isNull);

        final parsed = LayoutNode.tryFromJson({
          'node': 'split',
          'axis': 'vertical',
          'spacing': 999,
          'padding': [4, 'bad', 8, 12],
          'bounds': {'minWidth': 500, 'maxWidth': 100},
          'children': [
            {
              'node': 'group',
              'id': 'g_9000',
              'size': {'type': 'fixed', 'pixels': 99999},
              'items': [
                {
                  'id': 'w_9005',
                  'type': 'playPause',
                  'size': {'type': 'fixed', 'pixels': 2},
                },
                {'id': 'w_bad', 'type': ''}, // Dropped.
              ],
            },
            {
              'node': 'group',
              'size': {'type': 'flex', 'weight': -5},
              'items': const [],
            },
          ],
        }) as SplitContainer?;

        expect(parsed, isNotNull);
        expect(parsed!.spacing, 64.0);
        expect(parsed.padding, const EdgeInsets.fromLTRB(4, 0, 8, 12));
        expect(parsed.bounds, const LayoutBounds(minWidth: 500, maxWidth: 500));

        final first = parsed.children[0] as GroupContainer;
        expect(first.size, const FixedSize(4000.0));
        expect(first.items, hasLength(1));
        expect(first.items.single.size, const WidgetFixedSize(16.0));

        final second = parsed.children[1] as GroupContainer;
        expect(second.size, const FlexSize(0.01));

        // Generated IDs advance past highest numeric suffix present in the parsed tree (9005).
        final generated = nextLayoutId('w');
        final numericSuffix = int.parse(generated.split('_').last);
        expect(numericSuffix, greaterThan(9005));
      },
    );

    test(
      'LayoutConfig falls back when persisted titleBarLayout lacks required windowControls',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('nordplayer_layout_config_test_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final configFile = File(p.join(tempDir.path, 'layout.json'));

        const validTitleBar = GroupContainer(
          id: 'tb_custom',
          items: [LayoutWidgetItem(id: 'tb_wc', type: 'windowControls')],
        );
        const invalidTitleBar = GroupContainer(
          id: 'tb_broken',
          items: [LayoutWidgetItem(id: 'tb_logo', type: 'appLogo')],
        );

        // Write a valid custom title bar and reload to verify persistence works.
        final writer = await TypedConfig.initialize(
          configFile: configFile,
          create: LayoutConfig.new,
          watchConfigFile: false,
          saveDefaultValues: false,
          schemaVersion: LayoutConfig.schemaVersion,
        );
        writer.titleBarLayout.value = validTitleBar;
        await writer.flush();
        writer.dispose();

        final reloadedValid = await TypedConfig.initialize(
          configFile: configFile,
          create: LayoutConfig.new,
          watchConfigFile: false,
          saveDefaultValues: false,
          schemaVersion: LayoutConfig.schemaVersion,
        );
        expect(reloadedValid.titleBarLayout.value, validTitleBar);
        reloadedValid.dispose();

        // Corrupt the persisted titleBarLayout to omit windowControls; reload must fall back.
        final rawJson = jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
        rawJson['titleBarLayout'] = invalidTitleBar.toJson();
        configFile.writeAsStringSync(jsonEncode(rawJson));

        final reloadedInvalid = await TypedConfig.initialize(
          configFile: configFile,
          create: LayoutConfig.new,
          watchConfigFile: false,
          saveDefaultValues: false,
          schemaVersion: LayoutConfig.schemaVersion,
        );
        expect(reloadedInvalid.titleBarLayout.value, defaultTitleBarLayout);
        reloadedInvalid.dispose();
      },
    );

    test(
      'zone JSON transfer round-trips, extracts from bundles, deduplicates IDs, and validates',
      () {
        // Single-zone encode/decode round-trip.
        final singleJson = encodeZoneLayoutJson(defaultTitleBarLayout);
        final singleDecoded = decodeZoneLayoutJson(.titleBar, singleJson);
        expect(singleDecoded.error, isNull);
        expect(singleDecoded.node, defaultTitleBarLayout);

        // All-zones encode/decode round-trip, and single-zone extraction from a bundle.
        const allZones = <LayoutZone, LayoutNode>{
          .shell: defaultShellLayout,
          .titleBar: defaultTitleBarLayout,
          .sidebar: defaultSidebarLayout,
          .playerBar: defaultPlayerBarLayout,
          .nowPlaying: defaultNowPlayingLayout,
        };
        final bundleJson = encodeAllZonesLayoutJson(allZones);
        final bundleDecoded = decodeAllZonesLayoutJson(bundleJson);
        expect(bundleDecoded.error, isNull);
        expect(bundleDecoded.layouts, allZones);

        final extractedFromBundle = decodeZoneLayoutJson(.playerBar, bundleJson);
        expect(extractedFromBundle.error, isNull);
        expect(extractedFromBundle.node, defaultPlayerBarLayout);

        // Validation guards: invalid syntax, wrong-zone widget, missing required, excessive depth.
        expect(decodeZoneLayoutJson(.shell, '{bad').error, isNotNull);
        expect(
          decodeZoneLayoutJson(.titleBar, encodeZoneLayoutJson(defaultPlayerBarLayout)).error,
          contains('Unknown widget'),
        );
        final missingRequired = encodeZoneLayoutJson(
          const GroupContainer(
            id: 'tb',
            items: [LayoutWidgetItem(id: 'w1', type: 'appLogo')],
          ),
        );
        expect(
          decodeZoneLayoutJson(.titleBar, missingRequired).error,
          contains('Missing required widget'),
        );
        const tooDeep = SplitContainer(
          id: 'd0',
          children: [
            SplitContainer(
              id: 'd1',
              children: [
                SplitContainer(
                  id: 'd2',
                  children: [
                    SplitContainer(
                      id: 'd3',
                      children: [
                        GroupContainer(id: 'd4a'),
                        GroupContainer(id: 'd4b'),
                      ],
                    ),
                    GroupContainer(id: 'd3b'),
                  ],
                ),
                GroupContainer(id: 'd2b'),
              ],
            ),
            GroupContainer(id: 'd1b'),
          ],
        );
        expect(
          decodeZoneLayoutJson(.shell, encodeZoneLayoutJson(tooDeep)).error,
          contains('max nesting depth'),
        );

        // All-zones decode is all-or-nothing when any included zone fails validation.
        final badBundle = jsonEncode({
          'shellLayout': defaultShellLayout.toJson(),
          'titleBarLayout': jsonDecode(missingRequired),
        });
        final badBundleResult = decodeAllZonesLayoutJson(badBundle);
        expect(badBundleResult.layouts, isNull);
        expect(badBundleResult.error, contains('Title Bar'));

        // Duplicate container/widget IDs in pasted JSON are automatically deduplicated.
        final dupJson = jsonEncode({
          'node': 'split',
          'id': 'dup',
          'children': [
            {
              'node': 'group',
              'id': 'dup',
              'items': [
                {'id': 'w_dup', 'type': 'appLogo'},
                {'id': 'w_dup', 'type': 'windowControls'},
              ],
            },
            {'node': 'group', 'id': 'dup', 'items': const []},
          ],
        });
        final deduped = decodeZoneLayoutJson(.titleBar, dupJson).node! as SplitContainer;
        final childIds = deduped.children.map((c) => c.id).toSet();
        expect(childIds, hasLength(2));
        expect(childIds, isNot(contains(deduped.id)));
        final items = (deduped.children.first as GroupContainer).items;
        expect(items[0].id, isNot(items[1].id));
      },
    );
  });

  group('LayoutOps', () {
    test(
      'normalize preserves nested same-axis splits, unwraps single-child, and replaces empty',
      () {
        const emptySplit = SplitContainer(id: 'empty', size: FixedSize(120), axis: .vertical);
        expect(
          LayoutOps.normalize(emptySplit),
          const GroupContainer(id: 'empty', size: FixedSize(120), axis: .vertical),
        );

        // Single-child split unwraps, promoting split size and inheriting split bounds if child has none.
        const singleChild = SplitContainer(
          id: 'wrapper',
          size: FixedSize(240),
          bounds: LayoutBounds(minWidth: 100),
          children: [GroupContainer(id: 'leaf', size: FlexSize(2))],
        );
        expect(
          LayoutOps.normalize(singleChild),
          const GroupContainer(
            id: 'leaf',
            size: FixedSize(240),
            bounds: LayoutBounds(minWidth: 100),
          ),
        );

        // Nested same-axis splits stay intact so sections can keep independent sizing/padding.
        const nestedSameAxis = SplitContainer(
          id: 'outer',
          axis: .horizontal,
          children: [
            SplitContainer(
              id: 'inner',
              axis: .horizontal,
              padding: .all(8),
              children: [
                GroupContainer(id: 'a'),
                GroupContainer(id: 'b'),
              ],
            ),
            GroupContainer(id: 'c'),
          ],
        );
        expect(LayoutOps.normalize(nestedSameAxis), nestedSameAxis);
      },
    );

    test('splitNode and unwrapNode handle flat, nested, insertBefore, and cross-axis cases', () {
      const base = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(id: 'a'),
          GroupContainer(id: 'b'),
        ],
      );

      // Flat split along parent's axis inserts a sibling directly into root.
      final flat = LayoutOps.splitNode(base, 'a', axis: .horizontal, insertBefore: true);
      final flatRoot = flat.root as SplitContainer;
      expect(flatRoot.children.map((c) => c.id), [flat.createdId, 'a', 'b']);

      // Nested split wraps 'a' in a same-axis child split preserving 'a''s size.
      final nested = LayoutOps.splitNode(base, 'a', axis: .horizontal, nest: true);
      final nestedRoot = nested.root as SplitContainer;
      expect(nestedRoot.children, hasLength(2));
      final wrapper = nestedRoot.children.first as SplitContainer;
      expect(wrapper.axis, LayoutAxis.horizontal);
      expect(wrapper.children.map((c) => c.id), ['a', nested.createdId]);

      // Unwrapping flattens the same-axis nested split back into root.
      final unwrapped = LayoutOps.unwrapNode(nested.root, wrapper.id) as SplitContainer;
      expect(unwrapped.children.map((c) => c.id), ['a', nested.createdId, 'b']);

      // Cross-axis nested split cannot be unwrapped.
      final cross = LayoutOps.splitNode(base, 'a', axis: .vertical);
      final crossWrapper = (cross.root as SplitContainer).children.first as SplitContainer;
      expect(LayoutOps.unwrapNode(cross.root, crossWrapper.id), cross.root);
    });

    test('moveNode reorders siblings in place, docks across subtrees, and docks to root edges', () {
      const tree = SplitContainer(
        id: 'root',
        name: 'Root',
        axis: .horizontal,
        spacing: 12,
        children: [
          GroupContainer(id: 'a', size: FixedSize(100)),
          GroupContainer(id: 'b', size: FlexSize(1)),
        ],
      );

      // Same-parent reorder preserves parent identity, spacing, and pane sizes.
      final reordered =
          LayoutOps.moveNode(tree, sourceId: 'a', targetId: 'b', zone: .right) as SplitContainer;
      expect(reordered.id, 'root');
      expect(reordered.spacing, 12);
      expect(reordered.children.map((c) => c.id), ['b', 'a']);

      // Same-parent 2-child cross-axis drop re-orients parent in place.
      final reoriented =
          LayoutOps.moveNode(tree, sourceId: 'b', targetId: 'a', zone: .top) as SplitContainer;
      expect(reoriented.id, 'root');
      expect(reoriented.axis, LayoutAxis.vertical);
      expect(reoriented.children.map((c) => c.id), ['b', 'a']);

      // Cross-subtree dock & root-edge dock (targetId == null).
      const deep = SplitContainer(
        id: 'root',
        axis: .vertical,
        children: [
          SplitContainer(
            id: 'top',
            axis: .horizontal,
            children: [
              GroupContainer(id: 'a'),
              GroupContainer(id: 'b'),
            ],
          ),
          GroupContainer(id: 'c'),
        ],
      );
      final dockedToRootLeft =
          LayoutOps.moveNode(deep, sourceId: 'a', zone: .left) as SplitContainer;
      expect(dockedToRootLeft.axis, LayoutAxis.horizontal);
      expect(dockedToRootLeft.children.first.id, 'a');
      // 'top' unwrapped to 'b' when 'a' left.
      final rightSub = dockedToRootLeft.children[1] as SplitContainer;
      expect(rightSub.children.map((c) => c.id), ['b', 'c']);
    });

    test('moveNode swaps panes preserving slot sizes and rejects illegal moves', () {
      const tree = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(id: 'a', size: FixedSize(120)),
          SplitContainer(
            id: 'right',
            size: FlexSize(2),
            axis: .vertical,
            children: [
              GroupContainer(id: 'b', size: FlexSize(1)),
              GroupContainer(id: 'c', size: FixedSize(80)),
            ],
          ),
        ],
      );

      final swapped =
          LayoutOps.moveNode(tree, sourceId: 'a', targetId: 'c', zone: .swap) as SplitContainer;
      expect(swapped.children[0].id, 'c');
      expect(swapped.children[0].size, const FixedSize(120));
      final right = swapped.children[1] as SplitContainer;
      expect(right.children[1].id, 'a');
      expect(right.children[1].size, const FixedSize(80));

      // Reject root as source, self-drop, and ancestor-into-descendant drop.
      expect(LayoutOps.moveNode(tree, sourceId: 'root', targetId: 'a', zone: .left), tree);
      expect(LayoutOps.moveNode(tree, sourceId: 'a', targetId: 'a', zone: .right), tree);
      expect(LayoutOps.moveNode(tree, sourceId: 'right', targetId: 'b', zone: .left), tree);
      expect(LayoutOps.moveNode(tree, sourceId: 'b', targetId: 'right', zone: .swap), tree);
    });

    test('placeWidget, reorderWidget, and removeWidget preserve sizes and adjust indices', () {
      const root = SplitContainer(
        id: 'root',
        children: [
          GroupContainer(
            id: 'g1',
            items: [
              LayoutWidgetItem(id: 'w1', type: 'a', size: WidgetFixedSize(80)),
              LayoutWidgetItem(id: 'w2', type: 'b'),
              LayoutWidgetItem(id: 'w3', type: 'c'),
            ],
          ),
          GroupContainer(id: 'g2'),
        ],
      );

      // Moving w1 forward to index 3 (after w3) inside g1 adjusts for removal and keeps its size.
      final movedForward = LayoutOps.placeWidget(
        root: root,
        widgetType: 'a',
        sourceWidgetId: 'w1',
        targetGroupId: 'g1',
        targetIndex: 3,
      );
      final g1 = LayoutOps.findNode(movedForward, 'g1')! as GroupContainer;
      expect(g1.items.map((i) => i.id), ['w2', 'w3', 'w1']);
      expect(g1.items.last.size, const WidgetFixedSize(80));

      // Palette insert with allowMultiple: false deduplicates existing type across groups.
      final singletonInsert = LayoutOps.placeWidget(
        root: movedForward,
        widgetType: 'b',
        targetGroupId: 'g2',
        targetIndex: 0,
        newWidgetId: 'w_new_b',
        allowMultiple: false,
      );
      expect(LayoutOps.countWidgetType(singletonInsert, 'b'), 1);
      expect(
        (LayoutOps.findNode(singletonInsert, 'g2')! as GroupContainer).items.single.id,
        'w_new_b',
      );

      // Palette insert with allowMultiple: true allows duplicate instances.
      final multiInsert = LayoutOps.placeWidget(
        root: singletonInsert,
        widgetType: 'c',
        targetGroupId: 'g2',
        targetIndex: 1,
        newWidgetId: 'w_dup_c',
        allowMultiple: true,
      );
      expect(LayoutOps.countWidgetType(multiInsert, 'c'), 2);

      // reorderWidget + removeWidget.
      final reordered = LayoutOps.reorderWidget(multiInsert, 'w_dup_c', 0);
      expect((LayoutOps.findNode(reordered, 'g2')! as GroupContainer).items.map((i) => i.id), [
        'w_dup_c',
        'w_new_b',
      ]);
      final removed = LayoutOps.removeWidget(reordered, 'w_dup_c');
      expect((LayoutOps.findNode(removed, 'g2')! as GroupContainer).items.map((i) => i.id), [
        'w_new_b',
      ]);
    });

    test('pruneWidgetTypes drops emptied groups, keeps spacers, cascades, and preserves styled wrappers', () {
      const root = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(id: 'spacer'), // Intentionally empty spacer must survive.
          SplitContainer(
            id: 'plain_split',
            children: [
              GroupContainer(
                id: 'keep_a',
                items: [LayoutWidgetItem(id: 'w1', type: 'title')],
              ),
              GroupContainer(
                id: 'drop_a',
                items: [LayoutWidgetItem(id: 'w2', type: 'lyrics')],
              ),
            ],
          ),
          SplitContainer(
            id: 'styled_split',
            padding: .all(12),
            children: [
              GroupContainer(
                id: 'keep_b',
                items: [LayoutWidgetItem(id: 'w3', type: 'controls')],
              ),
              GroupContainer(
                id: 'drop_b',
                items: [LayoutWidgetItem(id: 'w4', type: 'lyrics')],
              ),
            ],
          ),
        ],
      );

      final pruned = LayoutOps.pruneWidgetTypes(root, const {'lyrics'})! as SplitContainer;
      expect(pruned.children.map((c) => c.id), ['spacer', 'keep_a', 'styled_split']);
      // Styled wrapper stayed mounted to preserve padding: EdgeInsets.all(12).
      final styled = pruned.children[2] as SplitContainer;
      expect(styled.children.map((c) => c.id), ['keep_b']);

      // Pruning the sole widget in a tree cascades all the way to null.
      const onlyLyrics = GroupContainer(
        id: 'g',
        items: [LayoutWidgetItem(id: 'w', type: 'lyrics')],
      );
      expect(LayoutOps.pruneWidgetTypes(onlyLyrics, const {'lyrics'}), isNull);
    });
  });

  group('LayoutEditController', () {
    test('tracks undo/redo with selection recovery and clears redo on new edits', () {
      const initial = GroupContainer(
        id: 'root',
        items: [LayoutWidgetItem(id: 'w1', type: 'playPause')],
      );
      final controller = LayoutEditController(initialRoot: initial);
      addTearDown(controller.dispose);

      controller.splitNode('root', axis: .horizontal);
      final createdGroupId = controller.selectedNode.id;
      expect(createdGroupId, isNot('root'));
      expect(controller.canUndo, isTrue);

      controller.placeWidget(
        payload: const LayoutWidgetDragPayload(widgetType: 'next'),
        targetGroupId: createdGroupId,
        targetIndex: 0,
      );
      final placedWidgetId = controller.selectedWidget!.item.id;
      expect(controller.value.undoStack, hasLength(2));

      // Undo removes placed widget -> selection falls back to owning group.
      controller.undo();
      expect(controller.selectedWidget, isNull);
      expect(controller.selectedNode.id, createdGroupId);
      expect(controller.canRedo, isTrue);

      // Undo again removes split -> selection falls back to root.
      controller.undo();
      expect(controller.draft, initial);
      expect(controller.selectedNode.id, 'root');

      // Redo restores split, then a new edit clears the remaining redo entry.
      controller.redo();
      expect(controller.canRedo, isTrue);
      controller.renameNode('root', 'Main');
      expect(controller.canRedo, isFalse);
      expect(controller.selectedWidget?.item.id, isNot(placedWidgetId));
    });

    test('coalesces rapid edits by key and pops undo entry when reverting to pre-edit state', () {
      const initial = GroupContainer(id: 'root', spacing: 4);
      final controller = LayoutEditController(initialRoot: initial);
      addTearDown(controller.dispose);

      controller.updateNode('root', (n) => n.copyWith(spacing: 6), coalesceKey: 'spacing');
      controller.updateNode('root', (n) => n.copyWith(spacing: 8), coalesceKey: 'spacing');
      expect(controller.value.undoStack, hasLength(1));
      expect(controller.draft.spacing, 8);

      // Stepping back to the original spacing pops the coalesced undo entry cleanly.
      controller.updateNode('root', (n) => n.copyWith(spacing: 4), coalesceKey: 'spacing');
      expect(controller.canUndo, isFalse);
      expect(controller.draft, initial);
    });

    test('commits one undo entry for live divider resizes and ignores unchanged resizes', () {
      const initial = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(id: 'left', size: FixedSize(200)),
          GroupContainer(id: 'right', size: FlexSize(1)),
        ],
      );
      final controller = LayoutEditController(initialRoot: initial);
      addTearDown(controller.dispose);

      controller.beginResize();
      controller.updateResize(
        splitId: 'root',
        dividerIndex: 0,
        axis: .horizontal,
        firstStartSize: const FixedSize(200),
        secondStartSize: const FlexSize(1),
        firstStartExtent: 200,
        secondStartExtent: 400,
        deltaPixels: 40,
      );
      controller.updateResize(
        splitId: 'root',
        dividerIndex: 0,
        axis: .horizontal,
        firstStartSize: const FixedSize(200),
        secondStartSize: const FlexSize(1),
        firstStartExtent: 200,
        secondStartExtent: 400,
        deltaPixels: 80,
      );
      expect(controller.canUndo, isFalse); // No intermediate undo spam during drag.
      controller.endResize();
      expect(controller.value.undoStack, hasLength(1));
      expect((controller.draft as SplitContainer).children.first.size, const FixedSize(280));

      // Dragging out and returning to exact start pushes no undo entry.
      controller.beginResize();
      controller.updateResize(
        splitId: 'root',
        dividerIndex: 0,
        axis: .horizontal,
        firstStartSize: const FixedSize(280),
        secondStartSize: const FlexSize(1),
        firstStartExtent: 280,
        secondStartExtent: 320,
        deltaPixels: 0,
      );
      controller.endResize();
      expect(controller.value.undoStack, hasLength(1));
    });

    test('enforces maxNestingDepth, requiredWidgetTypes locks, and renameNode normalization', () {
      const initial = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(
            id: 'required_group',
            items: [LayoutWidgetItem(id: 'wc1', type: 'windowControls')],
          ),
          GroupContainer(id: 'other'),
        ],
      );
      final controller = LayoutEditController(
        initialRoot: initial,
        maxNestingDepth: 1,
        requiredWidgetTypes: const {'windowControls'},
      );
      addTearDown(controller.dispose);

      // Cross-axis split on child would reach depth 2 > maxNestingDepth(1), so it is blocked.
      expect(controller.canSplit('other', .vertical), isFalse);
      expect(controller.canSplit('other', .horizontal), isTrue);

      // Last required widget and its containing group cannot be removed.
      expect(controller.canRemoveWidget('wc1'), isFalse);
      expect(controller.canRemoveNode('required_group'), isFalse);
      controller.removeWidget('wc1');
      controller.removeNode('required_group');
      expect(controller.draft, initial);

      // Adding a second copy unlocks removing one of them.
      controller.placeWidget(
        payload: const LayoutWidgetDragPayload(widgetType: 'windowControls', allowMultiple: true),
        targetGroupId: 'other',
        targetIndex: 0,
      );
      expect(controller.canRemoveWidget('wc1'), isTrue);
      expect(controller.canRemoveNode('required_group'), isTrue);

      // renameNode trims whitespace and clears empty or defaultLabel names.
      controller.renameNode('other', '  Custom  ');
      expect(LayoutOps.findNode(controller.draft, 'other')!.name, 'Custom');
      controller.renameNode('other', 'Row Group'); // Matches defaultLabel -> cleared to null.
      expect(LayoutOps.findNode(controller.draft, 'other')!.name, isNull);
    });
  });
}
