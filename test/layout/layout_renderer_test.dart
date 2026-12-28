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
          ValueListenableBuilder<LayoutEditState>(
            valueListenable: controller,
            builder: (_, state, _) => LayoutTreeView(
              root: state.draft,
              widgetBuilder: _fakeWidgetBuilder,
              editController: controller,
            ),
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
      'supports WidgetFillSize, WidgetFixedSize, lifted Flexible, and click/double-click selection',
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
            ValueListenableBuilder<LayoutEditState>(
              valueListenable: controller,
              builder: (_, state, _) => LayoutTreeView(
                root: state.draft,
                widgetBuilder: _fakeWidgetBuilder,
                editController: controller,
              ),
            ),
          ),
        );

        // Fixed=120, Fill(weight 1 -> flex 100) + Flexible(flex 1) split remaining 680 -> ~673 vs ~7.
        expect(tester.getRect(find.byKey(const ValueKey('widget_fixed_item'))).width, 120);
        expect(
          tester.getRect(find.byKey(const ValueKey('widget_fill_item'))).width,
          closeTo(680 * (100 / 101), 0.5),
        );

        // Single-click selects widget; immediate second click climbs selection to parent group.
        final fixedCenter = tester.getCenter(find.byKey(const ValueKey('widget_fixed_item')));
        await tester.tapAt(fixedCenter);
        await tester.pump();
        expect(controller.selectedWidget?.item.id, 'fixed_item');

        await tester.tapAt(fixedCenter);
        await tester.pump();
        expect(controller.selectedWidget, isNull);
        expect(controller.selectedNode.id, 'row');
      },
    );
  });
}
