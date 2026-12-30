import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/now_playing/lyrics/lyrics_widgets.dart';

void main() {
  group('ViewportCulledColumn', () {
    testWidgets(
      'paints only children intersecting the viewport + cacheExtent across resize and ensureVisible',
      (tester) async {
        final heightNotifier = ValueNotifier(250.0);
        addTearDown(heightNotifier.dispose);

        const lineCount = 60;
        const lineHeight = 50.0;
        final itemKeys = List<GlobalKey>.generate(lineCount, (_) => GlobalKey());
        final paintedIndices = <int>{};

        final column = ViewportCulledColumn(
          cacheExtent: 100,
          children: [
            for (var i = 0; i < lineCount; i++)
              RepaintBoundary(
                child: SizedBox(
                  key: itemKeys[i],
                  height: lineHeight,
                  child: CustomPaint(painter: _PaintSpy(() => paintedIndices.add(i))),
                ),
              ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<double>(
                valueListenable: heightNotifier,
                builder: (_, height, child) => Align(
                  alignment: .topLeft,
                  child: SizedBox(
                    width: 400,
                    height: height,
                    child: SingleChildScrollView(child: child),
                  ),
                ),
                child: column,
              ),
            ),
          ),
        );

        // Height 250 + cacheExtent 100 => lines 0..7 only (not all 60).
        expect(paintedIndices.contains(0), isTrue);
        expect(paintedIndices.contains(4), isTrue);
        expect(paintedIndices.contains(10), isFalse);
        expect(paintedIndices.contains(59), isFalse);

        // Expanding viewport height without scrolling paints newly exposed lines.
        paintedIndices.clear();
        heightNotifier.value = 550.0;
        await tester.pump();
        expect(paintedIndices.contains(10), isTrue);
        expect(paintedIndices.contains(40), isFalse);

        // Distant offscreen lines stay mounted & laid out so Scrollable.ensureVisible works.
        paintedIndices.clear();
        final targetContext = itemKeys[45].currentContext;
        expect(targetContext, isNotNull);
        await Scrollable.ensureVisible(targetContext!, alignment: 0.5);
        await tester.pump();
        expect(paintedIndices.contains(45), isTrue);
        expect(paintedIndices.contains(0), isFalse);
      },
    );
  });
}

class const _PaintSpy(final VoidCallback onPaint) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_PaintSpy oldDelegate) => false;
}
