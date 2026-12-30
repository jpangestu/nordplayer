import 'package:flutter/rendering.dart' show BoxConstraints, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/layout/layout.dart';
import 'package:nordplayer/ui/shell/shell_layout.dart';
import 'package:nordplayer/ui/shell/title_bar/title_bar_layout.dart';

void main() {
  group('solveSplitExtents', () {
    test('allocates fixed, fit-content, and weighted flex panes and handles edge extents', () {
      expect(
        solveSplitExtents(
          availableExtent: 500,
          axis: .horizontal,
          sizes: const [],
          bounds: const [],
          fitExtents: const [],
        ),
        isEmpty,
      );

      expect(
        solveSplitExtents(
          availableExtent: 0,
          axis: .horizontal,
          sizes: const [FixedSize(100), FlexSize(1)],
          bounds: const [.none, .none],
          fitExtents: const [null, null],
        ),
        [0.0, 0.0],
      );

      final extents = solveSplitExtents(
        availableExtent: 1000,
        axis: .horizontal,
        sizes: const [FixedSize(200), FitContentSize(), FlexSize(1), FlexSize(3)],
        bounds: const [.none, LayoutBounds(minWidth: 120), .none, .none],
        fitExtents: const [null, 80, null, null],
      );
      // Fixed=200, Fit clamped up to minWidth=120, remaining 680 split 1:3 -> 170 and 510.
      expect(extents, [200.0, 120.0, 170.0, 510.0]);
    });

    test('iteratively redistributes space when flex panes hit min or max bounds', () {
      // 3 equal flex panes in 600px: raw share 200 each.
      // Pane 0 maxWidth=100 clamps -> leftover 100 redistributes to panes 1 & 2 (250 each).
      // Pane 1 minWidth=300 clamps -> remaining 200 goes to pane 2.
      final extents = solveSplitExtents(
        availableExtent: 600,
        axis: .horizontal,
        sizes: const [FlexSize(1), FlexSize(1), FlexSize(1)],
        bounds: const [LayoutBounds(maxWidth: 100), LayoutBounds(minWidth: 300), .none],
        fitExtents: const [null, null, null],
      );
      expect(extents, [100.0, 300.0, 200.0]);
    });

    test('applies largest-first water-filling shrink on overflow before proportional fallback', () {
      // Without minimums: Fixed(500) + Fixed(200) + Fixed(80) = 780 in 400px (380 excess).
      // Pane 0 shrinks 500 -> 200 (300 shed), then panes 0 & 1 shrink together 200 -> 160 (80
      // shed), leaving the small 80px pane completely untouched.
      final waterFilled = solveSplitExtents(
        availableExtent: 400,
        axis: .horizontal,
        sizes: const [FixedSize(500), FixedSize(200), FixedSize(80)],
        bounds: const [.none, .none, .none],
        fitExtents: const [null, null, null],
      );
      expect(waterFilled[0], closeTo(160.0, 1e-6));
      expect(waterFilled[1], closeTo(160.0, 1e-6));
      expect(waterFilled[2], closeTo(80.0, 1e-6));

      // With minimums: Fixed(200, min 180) + Fixed(200) = 400 in 300px (100 excess).
      // Both shrink 200 -> 180 (40 shed), pane 0 hits minWidth=180, pane 1 absorbs the rest -> 120.
      final boundedShrink = solveSplitExtents(
        availableExtent: 300,
        axis: .horizontal,
        sizes: const [FixedSize(200), FixedSize(200)],
        bounds: const [LayoutBounds(minWidth: 180), .none],
        fitExtents: const [null, null],
      );
      expect(boundedShrink[0], closeTo(180.0, 1e-6));
      expect(boundedShrink[1], closeTo(120.0, 1e-6));

      // When even minimums exceed availableExtent (180 + 180 > 180), scales proportionally to 90/90.
      final hardOverflow = solveSplitExtents(
        availableExtent: 180,
        axis: .horizontal,
        sizes: const [FixedSize(200), FixedSize(200)],
        bounds: const [LayoutBounds(minWidth: 180), LayoutBounds(minWidth: 180)],
        fitExtents: const [null, null],
      );
      expect(hardOverflow[0], closeTo(90.0, 1e-6));
      expect(hardOverflow[1], closeTo(90.0, 1e-6));
    });
  });

  group('solveDividerResize', () {
    test('preserves totals and clamps bounds across flex, fixed, and fit-content pairs', () {
      // FitContentSize locks divider resizing.
      expect(canResizeDivider(const FitContentSize(), const FlexSize(1)), isFalse);
      final locked = solveDividerResize(
        axis: .horizontal,
        firstSize: const FitContentSize(),
        secondSize: const FlexSize(1),
        firstExtent: 100,
        secondExtent: 300,
        deltaPixels: 50,
      );
      expect(locked.first, const FitContentSize());
      expect(locked.second, const FlexSize(1));

      // Flex + Flex preserves combined weight and enforces minFlexWeight.
      final flexPair = solveDividerResize(
        axis: .horizontal,
        firstSize: const FlexSize(2),
        secondSize: const FlexSize(2),
        firstExtent: 200,
        secondExtent: 200,
        deltaPixels: 100,
      );
      expect(flexPair.first, const FlexSize(3.0));
      expect(flexPair.second, const FlexSize(1.0));

      final crushedFlex = solveDividerResize(
        axis: .horizontal,
        firstSize: const FlexSize(1),
        secondSize: const FlexSize(1),
        firstExtent: 100,
        secondExtent: 100,
        deltaPixels: -500,
        defaultMinExtent: 0,
        minFlexWeight: 0.05,
      );
      expect(crushedFlex.first, const FlexSize(0.05));
      expect(crushedFlex.second, const FlexSize(1.95));

      // Fixed + Flex adjusts only the Fixed pane and clamps against both panes' bounds.
      final fixedFlex = solveDividerResize(
        axis: .horizontal,
        firstSize: const FixedSize(160),
        secondSize: const FlexSize(1),
        firstBounds: const LayoutBounds(minWidth: 140, maxWidth: 400),
        secondBounds: const LayoutBounds(minWidth: 280),
        firstExtent: 160,
        secondExtent: 340,
        deltaPixels: 200, // Would crush second to 140 < minWidth 280, so first clamps at 220.
      );
      expect(fixedFlex.first, const FixedSize(220));
      expect(fixedFlex.second, const FlexSize(1));

      // Fixed + Fixed preserves combinedExtent while clamping defaultMinExtent.
      final fixedPair = solveDividerResize(
        axis: .vertical,
        firstSize: const FixedSize(100),
        secondSize: const FixedSize(100),
        firstExtent: 100,
        secondExtent: 100,
        deltaPixels: 150,
        defaultMinExtent: 24,
      );
      expect(fixedPair.first, const FixedSize(176));
      expect(fixedPair.second, const FixedSize(24));
    });
  });

  group('LayoutBounds', () {
    test('clamps invalid ranges and resolves tight vs loose BoxConstraints without overflow', () {
      final clamped = LayoutBounds.clamped(
        minWidth: 500,
        maxWidth: 300, // Enforces max >= min.
        minHeight: -20,
        maxHeight: 9999,
      );
      expect(clamped.minWidth, 500);
      expect(clamped.maxWidth, 500);
      expect(clamped.minHeight, 0);
      expect(clamped.maxHeight, 4000);

      // Tight parent stays tight and caps to maxWidth without exceeding parent width.
      const bounds = LayoutBounds(minWidth: 200, maxWidth: 400, minHeight: 150, maxHeight: 300);
      final tightResolved = bounds.resolveBoxConstraints(
        BoxConstraints.tight(const Size(600, 100)),
      );
      expect(tightResolved, const BoxConstraints.tightFor(width: 400, height: 100));

      // Loose parent honors bounds clamped to parent limits.
      final looseResolved = bounds.resolveBoxConstraints(
        const BoxConstraints(minWidth: 0, maxWidth: 350, minHeight: 50, maxHeight: 500),
      );
      expect(
        looseResolved,
        const BoxConstraints(minWidth: 200, maxWidth: 350, minHeight: 150, maxHeight: 300),
      );
    });
  });

  group('Shell extent resolvers', () {
    test('compute sidebar width/height and player bar height across splits and padding', () {
      expect(resolveSidebarWidth(defaultShellLayout), defaultSidebarWidth);
      expect(resolvePlayerBarHeight(defaultShellLayout), defaultPlayerBarHeight);
      expect(
        resolveSidebarHeight(defaultShellLayout, 720),
        720 - defaultTitleBarHeight - defaultPlayerBarHeight,
      );

      // Custom shell with outer vertical padding, spacing, and a non-fixed sidebar width falls back.
      const customShell = SplitContainer(
        id: 'root',
        axis: .vertical,
        padding: .symmetric(vertical: 10),
        spacing: 8,
        children: [
          GroupContainer(
            id: 'sb',
            size: FlexSize(1),
            items: [LayoutWidgetItem(id: 'w1', type: 'sidebar')],
          ),
          GroupContainer(
            id: 'pb',
            size: FixedSize(90),
            items: [LayoutWidgetItem(id: 'w2', type: 'playerBar')],
          ),
        ],
      );
      expect(resolveSidebarWidth(customShell), defaultSidebarWidth);
      expect(resolvePlayerBarHeight(customShell), 90);
      // Body = 720 - 34 = 686; minus 20 padding and 8 spacing = 658; minus 90 playerBar = 568.
      expect(resolveSidebarHeight(customShell, 720), 568);
    });
  });
}
