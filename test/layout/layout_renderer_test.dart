import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';

Widget _wrapApp(Widget child, {Size size = const Size(800, 400)}) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: .topLeft,
        child: SizedBox(width: size.width, height: size.height, child: child),
      ),
    ),
  );
}

Widget _fakeWidgetBuilder(
  BuildContext context,
  LayoutWidgetItem item,
  LayoutWidgetRenderContext ctx,
) {
  return switch (item.type) {
    'fixedBox' => SizedBox(key: ValueKey('widget_${item.id}'), width: 60, height: 30),
    'wideBox' => SizedBox(key: ValueKey('widget_${item.id}'), width: 100, height: 40),
    'flexWidget' => Flexible(
      child: SizedBox(key: ValueKey('widget_${item.id}'), width: double.infinity, height: 24),
    ),
    _ => SizedBox(key: ValueKey('widget_${item.id}'), width: 40, height: 24),
  };
}

void main() {
  group('RenderSplitLayout & LayoutTreeView', () {
    testWidgets(
      'lays out fixed, fit-content, and flex panes with spacing, padding, and alignment',
      (tester) async {
        const root = SplitContainer(
          id: 'root',
          axis: .horizontal,
          spacing: 10,
          padding: .fromLTRB(20, 10, 20, 10),
          children: [
            GroupContainer(
              id: 'fixed',
              size: FixedSize(150),
              crossAlignment: .stretch,
              items: [LayoutWidgetItem(id: 'w_fixed', type: 'fixedBox')],
            ),
            GroupContainer(
              id: 'fit',
              size: FitContentSize(),
              items: [LayoutWidgetItem(id: 'w_fit', type: 'wideBox')],
            ),
            GroupContainer(
              id: 'flex',
              size: FlexSize(1),
              crossAlignment: .stretch,
              items: [LayoutWidgetItem(id: 'w_flex', type: 'flexWidget')],
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(const LayoutTreeView(root: root, widgetBuilder: _fakeWidgetBuilder)),
        );

        // Total width 800 - 40 horizontal padding - 20 spacing = 740 available.
        // Fixed=150, Fit=100 (wideBox), Flex=490.
        expect(
          tester.getRect(find.byKey(const ValueKey('fixed'))),
          const Rect.fromLTWH(20, 10, 150, 380),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('fit'))),
          const Rect.fromLTWH(180, 10, 100, 380),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('flex'))),
          const Rect.fromLTWH(290, 10, 490, 380),
        );

        // Verify mainAlignment: spaceBetween and crossAlignment: end on non-flex panes.
        const alignedRoot = SplitContainer(
          id: 'aligned',
          axis: .horizontal,
          mainAlignment: .spaceBetween,
          crossAlignment: .end,
          children: [
            GroupContainer(
              id: 'left',
              size: FixedSize(100),
              bounds: LayoutBounds(minHeight: 50, maxHeight: 50),
              items: [LayoutWidgetItem(id: 'w_l', type: 'fixedBox')],
            ),
            GroupContainer(
              id: 'right',
              size: FixedSize(100),
              bounds: LayoutBounds(minHeight: 80, maxHeight: 80),
              items: [LayoutWidgetItem(id: 'w_r', type: 'fixedBox')],
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(const LayoutTreeView(root: alignedRoot, widgetBuilder: _fakeWidgetBuilder)),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('left'))),
          const Rect.fromLTWH(0, 350, 100, 50),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('right'))),
          const Rect.fromLTWH(700, 320, 100, 80),
        );
      },
    );

    testWidgets('shrink-wraps nested splits under unbounded main axis inside FitContentSize', (
      tester,
    ) async {
      const root = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          SplitContainer(
            id: 'fit_split',
            size: FitContentSize(),
            axis: .horizontal,
            spacing: 8,
            children: [
              GroupContainer(
                id: 'g1',
                size: FitContentSize(),
                items: [LayoutWidgetItem(id: 'w1', type: 'fixedBox')],
              ),
              GroupContainer(
                id: 'g2',
                size: FitContentSize(),
                items: [LayoutWidgetItem(id: 'w2', type: 'wideBox')],
              ),
            ],
          ),
          GroupContainer(
            id: 'rest',
            size: FlexSize(1),
            items: [LayoutWidgetItem(id: 'w3', type: 'fixedBox')],
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapApp(const LayoutTreeView(root: root, widgetBuilder: _fakeWidgetBuilder)),
      );

      // fit_split width = 60 + 8 + 100 = 168; rest gets 800 - 168 = 632.
      expect(tester.getRect(find.byKey(const ValueKey('fit_split'))).width, 168);
      expect(tester.getRect(find.byKey(const ValueKey('rest'))).width, 632);
    });

    testWidgets(
      'compresses flexible FitContentSize children without overflowing when width grows at fixed height',
      (tester) async {
        tester.view.physicalSize = const Size(800, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const root = SplitContainer(
          id: 'player',
          axis: .vertical,
          mainAlignment: .center,
          crossAlignment: .center,
          spacing: 24,
          padding: .only(bottom: 24),
          children: [
            GroupContainer(
              id: 'artwork',
              size: FitContentSize(),
              bounds: LayoutBounds(maxWidth: 420, maxHeight: 420),
              axis: .vertical,
              items: [LayoutWidgetItem(id: 'w_art', type: 'squareArt')],
            ),
            GroupContainer(
              id: 'controls',
              size: FitContentSize(),
              bounds: LayoutBounds(maxWidth: 420),
              axis: .vertical,
              items: [LayoutWidgetItem(id: 'w_controls', type: 'controls')],
            ),
          ],
        );

        Widget buildWidget(
          BuildContext context,
          LayoutWidgetItem item,
          LayoutWidgetRenderContext ctx,
        ) => switch (item.type) {
          'squareArt' => ctx.wrapFlexibleMain(
            LayoutBuilder(
              builder: (_, constraints) {
                final side = math.min(constraints.maxWidth, constraints.maxHeight);
                final resolved = side.isFinite ? side : 56.0;
                return SizedBox.square(key: ValueKey('widget_${item.id}'), dimension: resolved);
              },
            ),
          ),
          'controls' => SizedBox(key: ValueKey('widget_${item.id}'), width: 200, height: 150),
          _ => const SizedBox.shrink(),
        };

        Future<void> pumpAt(Size size) => tester.pumpWidget(
          _wrapApp(
            LayoutTreeView(root: root, widgetBuilder: buildWidget),
            size: size,
          ),
        );

        // Short & narrow (available height 402): art compresses to 252x252, controls stay 150.
        await pumpAt(const Size(270, 450));
        expect(tester.getSize(find.byKey(const ValueKey('widget_w_art'))), const Size(252, 252));
        expect(tester.getSize(find.byKey(const ValueKey('controls'))).height, 150);

        // Widening at the same short height must keep art at 252x252 with zero overflow.
        await pumpAt(const Size(600, 450));
        expect(tester.getSize(find.byKey(const ValueKey('widget_w_art'))), const Size(252, 252));
        expect(tester.getSize(find.byKey(const ValueKey('controls'))).height, 150);

        // Tall & narrow: art shrink-wraps vertically to 270x270 (not 420).
        await pumpAt(const Size(270, 700));
        expect(tester.getSize(find.byKey(const ValueKey('widget_w_art'))), const Size(270, 270));
        expect(tester.getSize(find.byKey(const ValueKey('artwork'))), const Size(270, 270));

        // Tall & wide: art grows up to maxWidth/maxHeight = 420x420.
        await pumpAt(const Size(600, 700));
        expect(tester.getSize(find.byKey(const ValueKey('widget_w_art'))), const Size(420, 420));

        // Truly unbounded height with no maxHeight bound must not assert on Flexible.
        const unboundedRoot = SplitContainer(
          id: 'unbounded_split',
          axis: .vertical,
          children: [
            GroupContainer(
              id: 'unbounded_art',
              size: FitContentSize(),
              axis: .vertical,
              items: [LayoutWidgetItem(id: 'w_art', type: 'squareArt')],
            ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 300,
                  child: LayoutTreeView(root: unboundedRoot, widgetBuilder: buildWidget),
                ),
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byKey(const ValueKey('widget_w_art'))), const Size(300, 300));
      },
    );

    testWidgets('renders identical pane geometry in runtime and edit modes (zero layout shift)', (
      tester,
    ) async {
      const root = SplitContainer(
        id: 'root',
        axis: .horizontal,
        spacing: 12,
        padding: .all(10),
        children: [
          GroupContainer(
            id: 'sidebar',
            size: FixedSize(180),
            items: [LayoutWidgetItem(id: 'w1', type: 'fixedBox')],
          ),
          SplitContainer(
            id: 'main',
            size: FlexSize(1),
            axis: .vertical,
            spacing: 8,
            children: [
              GroupContainer(
                id: 'top',
                size: FlexSize(2),
                items: [LayoutWidgetItem(id: 'w2', type: 'flexWidget')],
              ),
              GroupContainer(
                id: 'bottom',
                size: FixedSize(70),
                items: [LayoutWidgetItem(id: 'w3', type: 'wideBox')],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapApp(const LayoutTreeView(root: root, widgetBuilder: _fakeWidgetBuilder)),
      );
      final runtimeRects = {
        for (final id in const ['sidebar', 'main', 'top', 'bottom'])
          id: tester.getRect(find.byKey(ValueKey(id))),
      };

      final controller = LayoutEditController(initialRoot: root);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          LayoutTreeView(root: root, widgetBuilder: _fakeWidgetBuilder, editController: controller),
        ),
      );
      for (final entry in runtimeRects.entries) {
        expect(
          tester.getRect(find.byKey(ValueKey(entry.key))),
          entry.value,
          reason: 'Pane ${entry.key} shifted in edit mode',
        );
      }
    });

    testWidgets('dragging an overlaid resize handle resizes panes live and pushes one undo step', (
      tester,
    ) async {
      const initial = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(
            id: 'left',
            size: FixedSize(200),
            bounds: LayoutBounds(minWidth: 100, maxWidth: 500),
            items: [LayoutWidgetItem(id: 'w1', type: 'fixedBox')],
          ),
          GroupContainer(
            id: 'right',
            size: FlexSize(1),
            items: [LayoutWidgetItem(id: 'w2', type: 'fixedBox')],
          ),
        ],
      );
      final controller = LayoutEditController(initialRoot: initial);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          LayoutTreeView(
            root: initial,
            widgetBuilder: _fakeWidgetBuilder,
            editController: controller,
          ),
        ),
      );

      expect(tester.getRect(find.byKey(const ValueKey('left'))).width, 200);

      // Drag right across the seam at x=200 (the 10px overlaid handle wins hits over the panes).
      final gesture = await tester.startGesture(const Offset(200, 200), kind: .mouse);
      await gesture.moveBy(const Offset(50, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(50, 0));
      await tester.pump();
      expect(controller.canUndo, isFalse); // Still mid-drag.
      await gesture.up();
      await tester.pump();

      expect(controller.value.undoStack, hasLength(1));
      expect((controller.draft as SplitContainer).children.first.size, const FixedSize(300));
      expect(tester.getRect(find.byKey(const ValueKey('left'))).width, 300);
      expect(tester.getRect(find.byKey(const ValueKey('right'))).width, 500);
    });

    testWidgets(
      'hiddenWidgetTypes prunes and reflows in runtime mode but stays visible in edit mode',
      (tester) async {
        const root = SplitContainer(
          id: 'root',
          axis: .horizontal,
          children: [
            GroupContainer(
              id: 'player',
              size: FlexSize(1),
              crossAlignment: .stretch,
              items: [LayoutWidgetItem(id: 'w_player', type: 'flexWidget')],
            ),
            GroupContainer(
              id: 'lyrics',
              size: FlexSize(1),
              items: [LayoutWidgetItem(id: 'w_lyrics', type: 'lyrics')],
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            const LayoutTreeView(
              root: root,
              widgetBuilder: _fakeWidgetBuilder,
              hiddenWidgetTypes: {'lyrics'},
            ),
          ),
        );
        expect(find.byKey(const ValueKey('widget_w_lyrics')), findsNothing);
        expect(tester.getRect(find.byKey(const ValueKey('widget_w_player'))).width, 800);

        // In edit mode, hiddenWidgetTypes is ignored so users can still inspect and edit the pane.
        final controller = LayoutEditController(initialRoot: root);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _wrapApp(
            LayoutTreeView(
              root: root,
              widgetBuilder: _fakeWidgetBuilder,
              editController: controller,
              hiddenWidgetTypes: const {'lyrics'},
            ),
          ),
        );
        expect(find.byKey(const ValueKey('widget_w_lyrics')), findsOneWidget);
        expect(tester.getRect(find.byKey(const ValueKey('player'))).width, 400);
        expect(tester.getRect(find.byKey(const ValueKey('lyrics'))).width, 400);
      },
    );

    testWidgets(
      'supports WidgetFillSize, WidgetFixedSize, lifted Flexible, and single-group widget clicks',
      (tester) async {
        const root = GroupContainer(
          id: 'row',
          axis: .horizontal,
          spacing: 0,
          items: [
            LayoutWidgetItem(id: 'fixed_item', type: 'plain', size: WidgetFixedSize(120)),
            LayoutWidgetItem(id: 'fill_item', type: 'plain', size: WidgetFillSize(1)),
            LayoutWidgetItem(id: 'flex_item', type: 'flexWidget'),
          ],
        );
        final controller = LayoutEditController(initialRoot: root);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapApp(
            LayoutTreeView(
              root: root,
              widgetBuilder: _fakeWidgetBuilder,
              editController: controller,
            ),
          ),
        );

        // Fixed=120, Fill(weight 1 -> flex 100) + Flexible(flex 1) split remaining 680 -> ~673 vs ~7.
        expect(tester.getRect(find.byKey(const ValueKey('widget_fixed_item'))).width, 120);
        expect(
          tester.getRect(find.byKey(const ValueKey('widget_fill_item'))).width,
          closeTo(680 * (100 / 101), 0.5),
        );

        // On a single-GroupContainer root, single-clicking a widget selects it directly, and
        // clicking empty space in the group returns selection to the group.
        final fixedCenter = tester.getCenter(find.byKey(const ValueKey('widget_fixed_item')));
        await tester.tapAt(fixedCenter);
        await tester.pump();
        expect(controller.selectedWidget?.item.id, 'fixed_item');

        await tester.tapAt(const Offset(400, 350));
        await tester.pump();
        expect(controller.selectedWidget, isNull);
        expect(controller.selectedNode.id, 'row');
      },
    );

    testWidgets('Figma top-down selection: single-click, double-click drill-down, and Ctrl+Click', (
      tester,
    ) async {
      const root = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          SplitContainer(
            id: 'left_col',
            name: 'Player Column',
            axis: .vertical,
            children: [
              GroupContainer(
                id: 'art',
                name: 'Art Group',
                items: [LayoutWidgetItem(id: 'w_art', type: 'wideBox')],
              ),
              GroupContainer(
                id: 'controls',
                name: 'Controls',
                items: [LayoutWidgetItem(id: 'w_play', type: 'wideBox')],
              ),
            ],
          ),
          GroupContainer(
            id: 'lyrics',
            name: 'Lyrics',
            items: [LayoutWidgetItem(id: 'w_lyrics', type: 'wideBox')],
          ),
        ],
      );
      final controller = LayoutEditController(initialRoot: root);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          LayoutTreeView(root: root, widgetBuilder: _fakeWidgetBuilder, editController: controller),
        ),
      );

      // Single-click inside Controls selects top-level child Player Column (left_col).
      final playCenter = tester.getCenter(find.byKey(const ValueKey('widget_w_play')));
      await tester.tapAt(playCenter);
      await tester.pump();
      expect(controller.selectedNode.id, 'left_col');
      expect(controller.selectedWidget, isNull);

      // Rapid second click (double-click) drills one level deeper into Controls group.
      await tester.tapAt(playCenter);
      await tester.pump();
      expect(controller.selectedNode.id, 'controls');
      expect(controller.selectedWidget, isNull);

      // Rapid third click drills into the leaf widget w_play.
      await tester.tapAt(playCenter);
      await tester.pump();
      expect(controller.selectedWidget?.item.id, 'w_play');

      // Single-click on Lyrics jumps via LCA to the Lyrics sibling.
      final lyricsCenter = tester.getCenter(find.byKey(const ValueKey('widget_w_lyrics')));
      await tester.tapAt(lyricsCenter);
      await tester.pump();
      expect(controller.selectedNode.id, 'lyrics');
      expect(controller.selectedWidget, isNull);

      // Ctrl+Click deep-selects w_play immediately regardless of current selection.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(playCenter);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(controller.selectedWidget?.item.id, 'w_play');
    });

    testWidgets(
      'dragging a selected SplitContainer (from empty margins or child groups) moves and docks it',
      (tester) async {
        const root = SplitContainer(
          id: 'root',
          axis: .horizontal,
          children: [
            SplitContainer(
              id: 'left_col',
              name: 'Left Column',
              axis: .vertical,
              mainAlignment: .center,
              crossAlignment: .center,
              spacing: 24,
              children: [
                GroupContainer(
                  id: 'top_g',
                  size: FitContentSize(),
                  bounds: LayoutBounds(maxWidth: 120),
                  items: [LayoutWidgetItem(id: 'w_top', type: 'wideBox')],
                ),
                GroupContainer(
                  id: 'bot_g',
                  size: FitContentSize(),
                  bounds: LayoutBounds(maxWidth: 120),
                  items: [LayoutWidgetItem(id: 'w_bot', type: 'wideBox')],
                ),
              ],
            ),
            GroupContainer(
              id: 'right_g',
              name: 'Right Pane',
              items: [LayoutWidgetItem(id: 'w_right', type: 'fixedBox')],
            ),
          ],
        );
        final controller = LayoutEditController(initialRoot: root);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapApp(
            LayoutTreeView(
              root: root,
              widgetBuilder: _fakeWidgetBuilder,
              editController: controller,
            ),
          ),
        );

        // left_col spans x=0..400 while its centered maxWidth children occupy only x=150..250.
        // A jittery click (5px drift < 8px drag threshold) in the empty margin selects left_col
        // cleanly instead of starting an accidental drag.
        final jitterClick = await tester.startGesture(const Offset(30, 100), kind: .mouse);
        await jitterClick.moveBy(const Offset(4, 3));
        await tester.pump();
        expect(find.byType(ContainerDragFeedback), findsNothing);
        await jitterClick.up();
        await tester.pump();
        expect(controller.selectedNode.id, 'left_col');

        // Dragging from the empty margin over to the right seam of right_g moves left_col intact.
        final drag = await tester.startGesture(const Offset(30, 100), kind: .mouse);
        await drag.moveTo(const Offset(50, 100));
        await tester.pump();
        await drag.moveTo(const Offset(760, 200));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();

        final updatedRoot = controller.draft as SplitContainer;
        expect(updatedRoot.children.map((c) => c.id), ['right_g', 'left_col']);
        final movedSplit = updatedRoot.children[1] as SplitContainer;
        expect(movedSplit.children.map((c) => c.id), ['top_g', 'bot_g']);
        expect(controller.selectedNode.id, 'left_col');

        // Dragging from inside a child group (top_g) into the upper ~20% (y=80 of 400px) of
        // right_g docks perpendicularly on top (verifying proportional bands).
        final topGroupCenter = tester.getCenter(find.byKey(const ValueKey('top_g')));
        final topDockDrag = await tester.startGesture(topGroupCenter, kind: .mouse);
        await topDockDrag.moveTo(topGroupCenter - const Offset(20, 0));
        await tester.pump();
        await topDockDrag.moveTo(const Offset(200, 80));
        await tester.pump();
        expect(find.text('DOCK TOP · RIGHT PANE'), findsOneWidget);
        await topDockDrag.up();
        await tester.pumpAndSettle();

        final verticalRoot = controller.draft as SplitContainer;
        expect(verticalRoot.axis, LayoutAxis.vertical);
        expect(verticalRoot.children.map((c) => c.id), ['left_col', 'right_g']);
      },
    );

    testWidgets('skips widget subtree rebuilds when only viewport dimensions change', (
      tester,
    ) async {
      const root = SplitContainer(
        id: 'root',
        axis: .horizontal,
        children: [
          GroupContainer(
            id: 'left',
            size: FixedSize(160),
            items: [LayoutWidgetItem(id: 'w_left', type: 'fixedBox')],
          ),
          GroupContainer(
            id: 'right',
            size: FlexSize(1),
            items: [LayoutWidgetItem(id: 'w_right', type: 'flexWidget')],
          ),
        ],
      );

      var buildCalls = 0;
      Widget countingBuilder(
        BuildContext context,
        LayoutWidgetItem item,
        LayoutWidgetRenderContext ctx,
      ) {
        buildCalls++;
        return _fakeWidgetBuilder(context, item, ctx);
      }

      final sizeNotifier = ValueNotifier(const Size(600, 400));
      addTearDown(sizeNotifier.dispose);

      // Keep the LayoutTreeView instance constant so only its incoming constraints change.
      final tree = LayoutTreeView(root: root, widgetBuilder: countingBuilder);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<Size>(
              valueListenable: sizeNotifier,
              builder: (_, size, child) => Align(
                alignment: .topLeft,
                child: SizedBox(width: size.width, height: size.height, child: child),
              ),
              child: tree,
            ),
          ),
        ),
      );
      expect(buildCalls, 2);
      expect(tester.getRect(find.byKey(const ValueKey('right'))).width, 440);

      sizeNotifier.value = const Size(800, 500);
      await tester.pump();
      expect(buildCalls, 2);
      expect(tester.getRect(find.byKey(const ValueKey('right'))).width, 640);

      sizeNotifier.value = const Size(480, 360);
      await tester.pump();
      expect(buildCalls, 2);
      expect(tester.getRect(find.byKey(const ValueKey('right'))).width, 320);
    });

    testWidgets(
      'rebuilds widget subtree when parent updates with same root and method tear-off builder',
      (tester) async {
        const root = GroupContainer(
          id: 'root',
          items: [LayoutWidgetItem(id: 'content', type: 'content')],
        );
        final pageNotifier = ValueNotifier('library');
        addTearDown(pageNotifier.dispose);

        await tester.pumpWidget(
          _wrapApp(
            ValueListenableBuilder<String>(
              valueListenable: pageNotifier,
              builder: (_, page, _) => _TearOffBuilderHost(root: root, page: page),
            ),
          ),
        );
        expect(find.text('library'), findsOneWidget);

        pageNotifier.value = 'albums';
        await tester.pump();
        expect(find.text('albums'), findsOneWidget);
        expect(find.text('library'), findsNothing);
      },
    );

    testWidgets('updates rendered tree directly from editController without an outer listener', (
      tester,
    ) async {
      const initial = GroupContainer(
        id: 'root',
        items: [LayoutWidgetItem(id: 'w1', type: 'fixedBox')],
      );
      final controller = LayoutEditController(initialRoot: initial);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          LayoutTreeView(
            root: initial,
            widgetBuilder: _fakeWidgetBuilder,
            editController: controller,
          ),
        ),
      );
      expect(find.byKey(const ValueKey('widget_w1')), findsOneWidget);

      // Mutating the controller updates the rendered tree even though widget.root stays `initial`.
      controller.splitNode('root', axis: .horizontal);
      final newGroupId = controller.selectedNode.id;
      controller.placeWidget(
        payload: const LayoutWidgetDragPayload(widgetType: 'wideBox'),
        targetGroupId: newGroupId,
        targetIndex: 0,
      );
      await tester.pump();

      final placedId = controller.selectedWidget!.item.id;
      expect(find.byKey(ValueKey('widget_$placedId')), findsOneWidget);
      expect(tester.getRect(find.byKey(ValueKey(newGroupId))).width, 400);
    });
  });
}

class const _TearOffBuilderHost({required final LayoutNode root, required final String page})
    extends StatefulWidget {
  @override
  State<_TearOffBuilderHost> createState() => _TearOffBuilderHostState();
}

class _TearOffBuilderHostState extends State<_TearOffBuilderHost> {
  Widget _buildItem(BuildContext context, LayoutWidgetItem item, LayoutWidgetRenderContext ctx) =>
      Text(widget.page);

  @override
  Widget build(BuildContext context) {
    return LayoutTreeView(root: widget.root, widgetBuilder: _buildItem);
  }
}
