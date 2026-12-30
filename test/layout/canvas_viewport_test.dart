import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/theme/theme.dart';
import 'package:nordplayer/ui/layout_editor/bottom_bar.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar.dart' show EditorLeftBar, EditorLeftPanel;

Future<void> _mouseDrag(WidgetTester tester, Offset start, Offset delta) async {
  final gesture = await tester.startGesture(start, kind: .mouse);
  await gesture.moveBy(delta);
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

void main() {
  group('CanvasViewportController', () {
    test('keeps focal point stationary when zooming and steps cleanly through zoom presets', () {
      final controller = CanvasViewportController();
      addTearDown(controller.dispose);

      controller.attachMetrics(
        viewportSize: const Size(1000, 800),
        contentSize: const Size(800, 600),
      );
      controller.zoomToActualSize();
      expect(controller.isActualSize, isTrue);

      // Pick a viewport focal point and verify the underlying content coordinate stays fixed.
      const focal = Offset(300, 250);
      final contentBefore = (focal - controller.offset) / controller.scale;
      controller.zoomTo(2.0, focalPoint: focal);
      final contentAfter = (focal - controller.offset) / controller.scale;
      expect(contentAfter.dx, closeTo(contentBefore.dx, 1e-4));
      expect(contentAfter.dy, closeTo(contentBefore.dy, 1e-4));

      // Preset stepping respects bounds.
      controller.zoomTo(1.0);
      controller.zoomIn();
      expect(controller.scale, 1.1);
      controller.zoomOut();
      expect(controller.scale, 1.0);
      controller.zoomTo(CanvasViewportController.maxScale);
      expect(controller.value.canZoomIn, isFalse);
      controller.zoomTo(CanvasViewportController.minScale);
      expect(controller.value.canZoomOut, isFalse);
    });

    testWidgets(
      'auto-fits on attachMetrics, clamps pan offsets, and locks metrics during frame resize',
      (tester) async {
        final controller = CanvasViewportController();
        addTearDown(controller.dispose);

        var notifications = 0;
        controller.addListener(() => notifications++);

        // Initial attach fits content larger than viewport and notifies post-frame.
        controller.attachMetrics(
          viewportSize: const Size(600, 500),
          contentSize: const Size(1920, 1080),
        );
        expect(controller.isFitted, isTrue);
        expect(controller.scale, lessThan(1.0));
        expect(notifications, 0); // Deferred post-frame to avoid notify during layout.
        tester.binding.scheduleFrame();
        await tester.pump();
        expect(notifications, 1);

        // Pan clamping prevents dragging content completely out of reach.
        controller.panBy(const Offset(50000, 50000));
        expect(controller.offset.dx, lessThan(600));
        expect(controller.offset.dy, lessThan(500));

        // Frame resize lock prevents attachMetrics from re-fitting or clamping mid-drag.
        controller.beginFrameResize();
        controller.updateFrameResize(
          contentSize: const Size(1200, 800),
          offset: const Offset(-5000, -5000),
        );
        controller.attachMetrics(
          viewportSize: const Size(600, 500),
          contentSize: const Size(1200, 800),
        );
        expect(controller.offset, const Offset(-5000, -5000));

        // Releasing the lock clamps the offset back into reachable range.
        controller.endFrameResize();
        expect(controller.offset.dx, greaterThan(-5000));
        expect(controller.offset.dy, greaterThan(-5000));
      },
    );
  });

  group('CanvasViewport frame resize', () {
    testWidgets('left and top edge drags anchor the opposite edge and clamp to min/max bounds', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = CanvasViewportController();
      addTearDown(controller.dispose);
      var contentSize = const Size(800, 600);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 1200,
                height: 900,
                child: CanvasViewport(
                  controller: controller,
                  onCursorOverrideChanged: (_) {},
                  contentSize: contentSize,
                  canResizeWidth: true,
                  canResizeHeight: true,
                  onContentSizeResized: (next) => setState(() => contentSize = next),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // At 1200x900 viewport with 800x600 content, fit scale is 1.0 centered at (200, 150).
      expect(controller.scale, 1.0);
      final initialRight = controller.offset.dx + contentSize.width * controller.scale;
      final initialBottom = controller.offset.dy + contentSize.height * controller.scale;

      // Drag left edge 50px left -> width increases to 850, right edge remains anchored.
      final leftEdgeStart = Offset(controller.offset.dx - 5, controller.offset.dy + 200);
      await _mouseDrag(tester, leftEdgeStart, const Offset(-50, 0));
      expect(contentSize.width, 850);
      expect(
        controller.offset.dx + contentSize.width * controller.scale,
        closeTo(initialRight, 0.5),
      );

      // Drag top edge far down past minSimulatedWindowHeight -> clamps cleanly, bottom anchored.
      final topEdgeStart = Offset(controller.offset.dx + 200, controller.offset.dy - 5);
      await _mouseDrag(tester, topEdgeStart, const Offset(0, 500));
      expect(contentSize.height, minSimulatedWindowHeight);
      expect(
        controller.offset.dy + contentSize.height * controller.scale,
        closeTo(initialBottom, 0.5),
      );
    });

    testWidgets('corner drag resizes width and height together without moving origin', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = CanvasViewportController();
      addTearDown(controller.dispose);
      var contentSize = const Size(800, 600);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 1200,
                height: 900,
                child: CanvasViewport(
                  controller: controller,
                  onCursorOverrideChanged: (_) {},
                  contentSize: contentSize,
                  canResizeWidth: true,
                  canResizeHeight: true,
                  onContentSizeResized: (next) => setState(() => contentSize = next),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final initialOffset = controller.offset;
      final bottomRight = Offset(
        controller.offset.dx + contentSize.width * controller.scale + 4,
        controller.offset.dy + contentSize.height * controller.scale + 4,
      );
      await _mouseDrag(tester, bottomRight, const Offset(24, 17));

      expect(contentSize, const Size(824, 617));
      expect(controller.offset, initialOffset);
    });
  });

  group('EditorBottomBar', () {
    testWidgets('toggles dock panels, lerps static/dynamic theme cleanly, and shows status', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final viewportController = CanvasViewportController();
      addTearDown(viewportController.dispose);

      EditorLeftPanel? activeLeftPanel = .tree;
      var showRightBar = true;
      var useStaticTheme = true;
      EditorStatusMessage? statusMessage;
      final dynamicTheme = buildMaterialYouTheme(
        seedColor: const Color(0xFFCC4444),
        variant: .content,
      );

      Future<void> pumpBar() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: dynamicTheme.lightTheme,
            darkTheme: dynamicTheme.darkTheme,
            themeMode: .dark,
            home: Builder(
              builder: (context) => AnimatedTheme(
                data: useStaticTheme
                    ? nordTheme.resolveLocalizedThemeData(context, .dark)
                    : Theme.of(context),
                duration: const Duration(milliseconds: 220),
                child: Scaffold(
                  body: EditorBottomBar(
                    activeZone: .shell,
                    activeLeftPanel: activeLeftPanel,
                    onToggleLeftPanel: (panel) {
                      activeLeftPanel = activeLeftPanel == panel ? null : panel;
                    },
                    showRightBar: showRightBar,
                    onToggleRightBar: () => showRightBar = !showRightBar,
                    viewportController: viewportController,
                    windowSize: const Size(1080, 720),
                    contentSize: const Size(1080, 720),
                    windowSizePreset: .currentWindow,
                    customWindowSize: null,
                    onSelectWindowSizePreset: (_) {},
                    isPreview: false,
                    useStaticTheme: useStaticTheme,
                    onToggleStaticTheme: () => useStaticTheme = !useStaticTheme,
                    onCopyZoneJson: () {},
                    onPasteZoneJson: () {},
                    onCopyAllZonesJson: () {},
                    onPasteAllZonesJson: () {},
                    statusMessage: statusMessage,
                  ),
                ),
              ),
            ),
          ),
        );
      }

      await pumpBar();

      // Left dock switches from Tree -> Widgets and collapses on second click.
      await tester.tap(find.byTooltip('Show Widgets'));
      expect(activeLeftPanel, EditorLeftPanel.widgets);
      await pumpBar();

      await tester.tap(find.byTooltip('Hide Widgets (Ctrl+B)'));
      expect(activeLeftPanel, isNull);
      await pumpBar();

      // Right dock toggles Inspector visibility.
      await tester.tap(find.byTooltip('Hide Inspector (Ctrl+Shift+B)'));
      expect(showRightBar, isFalse);

      // Static theme toggles and AnimatedTheme lerps cleanly mid-transition without TextStyle errors.
      expect(find.text('Static'), findsOneWidget);
      await tester.tap(find.text('Static'));
      expect(useStaticTheme, isFalse);
      await pumpBar();
      await tester.pump(const Duration(milliseconds: 110));
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);

      // Status message displays on the left side of the bottom bar.
      statusMessage = const EditorStatusMessage(text: 'Copied Shell JSON');
      await pumpBar();
      await tester.pumpAndSettle();
      expect(find.text('Copied Shell JSON'), findsOneWidget);
    });
  });

  group('EditorLeftBar Tree View', () {
    testWidgets('drag-and-drop reorders containers, reparents into splits, and moves widgets', (
      tester,
    ) async {
      const root = SplitContainer(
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
      final controller = LayoutEditController(initialRoot: root);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: .topLeft,
              child: SizedBox(
                width: 260,
                height: 500,
                child: ValueListenableBuilder<LayoutEditState>(
                  valueListenable: controller,
                  builder: (_, state, _) => EditorLeftBar(
                    activePanel: .tree,
                    zone: .playerBar,
                    root: state.draft,
                    controller: controller,
                    selectedNodeId: state.selectedNode.id,
                    selectedWidgetId: state.selectedWidget?.item.id,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Drag Right Pane onto the top edge of Left Col -> reorders before Left Col.
      final rightRect = tester.getRect(find.text('Right Pane'));
      final leftRect = tester.getRect(find.text('Left Col'));
      var drag = await tester.startGesture(rightRect.center, kind: .mouse);
      await drag.moveTo(Offset(leftRect.center.dx, leftRect.top + 1));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();

      expect((controller.draft as SplitContainer).children.map((c) => c.id), [
        'right_g',
        'left_col',
      ]);

      // 2. Drag Right Pane onto the middle of Left Col -> moves inside Left Col.
      final rightRect2 = tester.getRect(find.text('Right Pane'));
      final leftRect2 = tester.getRect(find.text('Left Col'));
      drag = await tester.startGesture(rightRect2.center, kind: .mouse);
      await drag.moveTo(leftRect2.center);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();

      // Root unwrapped to left_col since left_col became its only child, now holding 3 panes.
      final afterReparent = controller.draft as SplitContainer;
      expect(afterReparent.id, 'left_col');
      expect(afterReparent.children.map((c) => c.id), ['g1', 'g2', 'right_g']);

      // 3. Drag widget w1 ('Play / Pause') onto Group Two -> moves widget into g2.
      final w1Rect = tester.getRect(find.text(LayoutZone.playerBar.labelForWidget('playPause')));
      final g2Rect = tester.getRect(find.text('Group Two'));
      drag = await tester.startGesture(w1Rect.center, kind: .mouse);
      await drag.moveTo(g2Rect.center);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();

      final g1 = LayoutOps.findNode(controller.draft, 'g1')! as GroupContainer;
      final g2 = LayoutOps.findNode(controller.draft, 'g2')! as GroupContainer;
      expect(g1.items.map((i) => i.id), ['w2']);
      expect(g2.items.map((i) => i.id), ['w1']);
    });
  });
}
