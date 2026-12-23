import 'dart:math' as math;

import 'package:nordplayer/core/layout/layout_node.dart';

/// Pure Dart space solver for [SplitContainer].
///
/// Given [availableExtent] (already excluding inter-pane spacing), the [axis] of the split,
/// each pane's [sizes] and [bounds], and the pre-measured [fitExtents] for any [FitContentSize]
/// panes, returns the exact pixel extent for every pane without overflowing [availableExtent].
///
/// Allocates [FixedSize] and [FitContentSize] panes first, iteratively distributes remaining
/// space across [FlexSize] panes respecting each pane's [bounds] along [axis], and on overflow
/// shrinks slack above the pane's minimum bound before falling back to proportional scaling.
List<double> solveSplitExtents({
  required double availableExtent,
  required LayoutAxis axis,
  required List<LayoutSize> sizes,
  required List<LayoutBounds> bounds,
  required List<double?> fitExtents,
}) {
  final count = sizes.length;
  if (count == 0) return const [];
  if (availableExtent <= 0) return List<double>.filled(count, 0.0);

  final minExtents = List<double>.generate(count, (i) => bounds[i].minFor(axis) ?? 0.0);
  final maxExtents = List<double?>.generate(count, (i) {
    final rawMax = bounds[i].maxFor(axis);
    return rawMax != null ? math.max(minExtents[i], rawMax) : null;
  });

  final result = List<double>.filled(count, 0.0);
  var remaining = availableExtent;
  final flexIndices = <int>[];

  // Pass 1: Allocate FixedSize and FitContentSize panes first.
  for (var i = 0; i < count; i++) {
    final spec = sizes[i];
    switch (spec) {
      case FixedSize(:final pixels):
        final extent = bounds[i].clampExtent(pixels, axis);
        result[i] = extent;
        remaining -= extent;
      case FitContentSize():
        final extent = bounds[i].clampExtent(fitExtents[i] ?? 0.0, axis);
        result[i] = extent;
        remaining -= extent;
      case FlexSize():
        flexIndices.add(i);
    }
  }

  // Pass 2: Distribute remaining space across FlexSize panes iteratively so
  // min / max bounds redistribute leftover space cleanly.
  if (flexIndices.isNotEmpty) {
    final active = List<int>.of(flexIndices);
    var flexPool = math.max(0.0, remaining);

    while (active.isNotEmpty) {
      final totalWeight = active.fold<double>(
        0.0,
        (sum, idx) => sum + (sizes[idx] as FlexSize).weight,
      );
      if (totalWeight <= 0) break;

      var clampedAny = false;
      final stillActive = <int>[];

      for (final idx in active) {
        final spec = sizes[idx] as FlexSize;
        final share = flexPool * (spec.weight / totalWeight);
        final minExtent = minExtents[idx];
        final maxExtent = maxExtents[idx];
        if (share < minExtent) {
          result[idx] = minExtent;
          flexPool = math.max(0.0, flexPool - minExtent);
          clampedAny = true;
        } else if (maxExtent != null && share > maxExtent) {
          result[idx] = maxExtent;
          flexPool = math.max(0.0, flexPool - maxExtent);
          clampedAny = true;
        } else {
          result[idx] = share;
          stillActive.add(idx);
        }
      }

      if (!clampedAny) break;
      active
        ..clear()
        ..addAll(stillActive);
    }
  }

  // Pass 3: If the sum exceeds availableExtent, first shrink panes proportionally within
  // their shrinkable slack (extent - minExtent) so fixed-minimum siblings keep their minimum.
  // Only fall back to scaling everything proportionally if even minimums exceed availableExtent.
  final totalAllocated = result.fold<double>(0.0, (a, b) => a + b);
  if (totalAllocated > availableExtent && totalAllocated > 0) {
    final excess = totalAllocated - availableExtent;
    var totalSlack = 0.0;
    for (var i = 0; i < count; i++) {
      totalSlack += math.max(0.0, result[i] - minExtents[i]);
    }
    if (totalSlack > 0) {
      final shrinkRatio = math.min(1.0, excess / totalSlack);
      for (var i = 0; i < count; i++) {
        final slack = math.max(0.0, result[i] - minExtents[i]);
        result[i] -= slack * shrinkRatio;
      }
    }

    final remainingTotal = result.fold<double>(0.0, (a, b) => a + b);
    if (remainingTotal > availableExtent && remainingTotal > 0) {
      final scale = availableExtent / remainingTotal;
      for (var i = 0; i < count; i++) {
        result[i] *= scale;
      }
    }
  }

  return result;
}

/// Whether the divider between [first] and [second] can be dragged to resize them.
bool canResizeDivider(LayoutSize first, LayoutSize second) {
  return first is! FitContentSize && second is! FitContentSize;
}

/// Computes updated [LayoutSize] values for an adjacent pane pair ([firstSize], [secondSize])
/// when their shared divider along [axis] is dragged by [deltaPixels].
///
/// [firstExtent] and [secondExtent] are their measured pixel extents at drag start.
/// Unbounded panes fall back to [defaultMinExtent] so dragging cannot crush a pane to zero.
({LayoutSize first, LayoutSize second}) solveDividerResize({
  required LayoutAxis axis,
  required LayoutSize firstSize,
  required LayoutSize secondSize,
  LayoutBounds firstBounds = LayoutBounds.none,
  LayoutBounds secondBounds = LayoutBounds.none,
  required double firstExtent,
  required double secondExtent,
  required double deltaPixels,
  double defaultMinExtent = 16.0,
  double minFlexWeight = 0.01,
}) {
  if (!canResizeDivider(firstSize, secondSize)) {
    return (first: firstSize, second: secondSize);
  }

  final combinedExtent = firstExtent + secondExtent;
  if (combinedExtent <= 0) return (first: firstSize, second: secondSize);

  double clampExtent(double value, LayoutBounds bounds) =>
      bounds.clampExtent(value, axis, defaultMin: defaultMinExtent);

  // Compute clamped target pixel extents while preserving combinedExtent.
  var targetFirst = clampExtent(firstExtent + deltaPixels, firstBounds);
  var targetSecond = clampExtent(combinedExtent - targetFirst, secondBounds);
  targetFirst = clampExtent(combinedExtent - targetSecond, firstBounds);

  return switch ((firstSize, secondSize)) {
    (FlexSize f1, FlexSize f2) => () {
      final combinedWeight = f1.weight + f2.weight;
      final ratio = (targetFirst / combinedExtent).clamp(0.0, 1.0);
      var newW1 = combinedWeight * ratio;
      var newW2 = combinedWeight - newW1;
      if (newW1 < minFlexWeight) {
        newW1 = minFlexWeight;
        newW2 = math.max(minFlexWeight, combinedWeight - newW1);
      } else if (newW2 < minFlexWeight) {
        newW2 = minFlexWeight;
        newW1 = math.max(minFlexWeight, combinedWeight - newW2);
      }
      return (
        first: f1.copyWith(weight: _round2(newW1)),
        second: f2.copyWith(weight: _round2(newW2)),
      );
    }(),
    (FixedSize x1, FlexSize f2) => (
      first: x1.copyWith(pixels: targetFirst.roundToDouble()),
      second: f2,
    ),
    (FlexSize f1, FixedSize x2) => (
      first: f1,
      second: x2.copyWith(pixels: targetSecond.roundToDouble()),
    ),
    (FixedSize x1, FixedSize x2) => (
      first: x1.copyWith(pixels: targetFirst.roundToDouble()),
      second: x2.copyWith(pixels: targetSecond.roundToDouble()),
    ),
    _ => (first: firstSize, second: secondSize),
  };
}

double _round2(double v) => (v * 100).round() / 100;
