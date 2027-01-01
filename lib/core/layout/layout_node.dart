import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart'
    show BoxConstraints, CrossAxisAlignment, EdgeInsets, MainAxisAlignment;

// ====== Container Nodes ==========================================================================

/// Base class for all container nodes in a layout tree.
@immutable
sealed class const LayoutNode({
  required final String id,
  final String? name,
  final LayoutSize size = const FlexSize(1.0),
  final LayoutBounds bounds = .none,
  final LayoutAxis axis = .horizontal,
  final LayoutAlign mainAlignment = .start,
  final LayoutCrossAlign crossAlignment = .stretch,
  final double spacing = 0.0,
  final EdgeInsets padding = .zero,
}) {
  String get defaultLabel;

  String get displayName => (name != null && name!.isNotEmpty) ? name! : defaultLabel;

  /// Returns a copy with the specified container properties replaced.
  LayoutNode copyWith({
    String? id,
    String? name,
    bool clearName = false,
    LayoutSize? size,
    LayoutBounds? bounds,
    LayoutAxis? axis,
    LayoutAlign? mainAlignment,
    LayoutCrossAlign? crossAlignment,
    double? spacing,
    EdgeInsets? padding,
  });

  /// Returns a copy with [nextName] trimmed, or clears the custom name when empty or equal to
  /// [defaultLabel].
  LayoutNode withName(String? nextName) {
    final trimmed = nextName?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty || trimmed == defaultLabel)
        ? null
        : trimmed;
    if (normalized == name) return this;
    return normalized == null ? copyWith(clearName: true) : copyWith(name: normalized);
  }

  Map<String, dynamic> toJson();

  static const int _maxJsonDepth = 32;

  /// Parses a serialized [LayoutNode] tree, clamping negative spacing/padding to `0` and
  /// rejecting malformed or excessively nested (`> 32` levels) payloads.
  static LayoutNode? tryFromJson(dynamic json) => _tryFromJson(json, 0);

  static LayoutNode? _tryFromJson(dynamic json, int depth) {
    if (json is! Map || depth > _maxJsonDepth) return null;
    return switch (json['node']) {
      'split' => SplitContainer._tryFromJson(json, depth),
      'group' => GroupContainer._tryFromJson(json),
      _ => null,
    };
  }

  static _LayoutNodeBaseFields _parseBaseJson(
    Map<dynamic, dynamic> json, {
    required String idPrefix,
    required LayoutAlign defaultMainAlignment,
    required LayoutCrossAlign defaultCrossAlignment,
    required double defaultSpacing,
  }) {
    final id = json['id'] is String && (json['id'] as String).isNotEmpty
        ? json['id'] as String
        : nextLayoutId(idPrefix);
    _bumpLayoutIdCounter(id);
    final rawName = json['name'];
    final name = rawName is String && rawName.trim().isNotEmpty ? rawName.trim() : null;
    final axis = LayoutAxis.values.where((a) => a.name == json['axis']).firstOrNull ?? .horizontal;
    final mainAlignment =
        LayoutAlign.values.where((a) => a.name == json['mainAlignment']).firstOrNull ??
        defaultMainAlignment;
    final crossAlignment =
        LayoutCrossAlign.values.where((a) => a.name == json['crossAlignment']).firstOrNull ??
        defaultCrossAlignment;
    final spacing = math.max(0.0, _readNum(json['spacing']) ?? defaultSpacing);
    final size = LayoutSize.fromJson(json['size']);
    final bounds = LayoutBounds.fromJson(json['bounds']);

    EdgeInsets padding = .zero;
    if (json['padding'] case [final l, final t, final r, final b]) {
      padding = .fromLTRB(
        math.max(0.0, _readNum(l) ?? 0.0),
        math.max(0.0, _readNum(t) ?? 0.0),
        math.max(0.0, _readNum(r) ?? 0.0),
        math.max(0.0, _readNum(b) ?? 0.0),
      );
    }

    return (
      id: id,
      name: name,
      size: size,
      bounds: bounds,
      axis: axis,
      mainAlignment: mainAlignment,
      crossAlignment: crossAlignment,
      spacing: spacing,
      padding: padding,
    );
  }
}

/// Structural container that divides space along [axis] into resizable child panes.
///
/// Distributes leftover space with [mainAlignment] and aligns cross-axis-clamped panes with
/// [crossAlignment].
final class const SplitContainer({
  required super.id,
  super.name,
  super.size = const FlexSize(1.0),
  super.bounds = .none,
  super.axis = .horizontal,
  super.mainAlignment = .start,
  super.crossAlignment = .stretch,
  super.spacing = 0.0,
  super.padding = .zero,
  final List<LayoutNode> children = const [],
}) extends LayoutNode {
  @override
  String get defaultLabel => axis == .horizontal ? 'Row Split' : 'Col Split';

  @override
  SplitContainer copyWith({
    String? id,
    String? name,
    bool clearName = false,
    LayoutSize? size,
    LayoutBounds? bounds,
    LayoutAxis? axis,
    LayoutAlign? mainAlignment,
    LayoutCrossAlign? crossAlignment,
    double? spacing,
    EdgeInsets? padding,
    List<LayoutNode>? children,
  }) {
    return SplitContainer(
      id: id ?? this.id,
      name: clearName ? null : (name ?? this.name),
      size: size ?? this.size,
      bounds: bounds ?? this.bounds,
      axis: axis ?? this.axis,
      mainAlignment: mainAlignment ?? this.mainAlignment,
      crossAlignment: crossAlignment ?? this.crossAlignment,
      spacing: spacing ?? this.spacing,
      padding: padding ?? this.padding,
      children: children != null ? List.unmodifiableOf(children) : this.children,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'node': 'split',
    'id': id,
    if (name != null) 'name': name,
    'size': size.toJson(),
    if (!bounds.isEmpty) 'bounds': bounds.toJson(),
    'axis': axis.name,
    if (mainAlignment != .start) 'mainAlignment': mainAlignment.name,
    if (crossAlignment != .stretch) 'crossAlignment': crossAlignment.name,
    if (spacing != 0.0) 'spacing': spacing,
    if (padding != .zero) 'padding': [padding.left, padding.top, padding.right, padding.bottom],
    'children': [for (final child in children) child.toJson()],
  };

  static SplitContainer? _tryFromJson(dynamic json, int depth) {
    if (json is! Map) return null;
    final parsedChildren = <LayoutNode>[];
    if (json['children'] is List) {
      for (final raw in json['children'] as List) {
        final node = LayoutNode._tryFromJson(raw, depth + 1);
        if (node != null) parsedChildren.add(node);
      }
    }
    if (parsedChildren.isEmpty) return null;

    final base = LayoutNode._parseBaseJson(
      json,
      idPrefix: 's',
      defaultMainAlignment: .start,
      defaultCrossAlignment: .stretch,
      defaultSpacing: 0.0,
    );
    return SplitContainer(
      id: base.id,
      name: base.name,
      size: base.size,
      bounds: base.bounds,
      axis: base.axis,
      mainAlignment: base.mainAlignment,
      crossAlignment: base.crossAlignment,
      spacing: base.spacing,
      padding: base.padding,
      children: List.unmodifiableOf(parsedChildren),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SplitContainer &&
      other.id == id &&
      other.name == name &&
      other.size == size &&
      other.bounds == bounds &&
      other.axis == axis &&
      other.mainAlignment == mainAlignment &&
      other.crossAlignment == crossAlignment &&
      other.spacing == spacing &&
      other.padding == padding &&
      listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(
    'split',
    id,
    name,
    size,
    bounds,
    axis,
    mainAlignment,
    crossAlignment,
    spacing,
    padding,
    Object.hashAll(children),
  );
}

/// Leaf container that arranges widgets along [axis] with [mainAlignment], [crossAlignment],
/// [spacing], and [padding].
final class const GroupContainer({
  required super.id,
  super.name,
  super.size = const FlexSize(1.0),
  super.bounds = .none,
  super.axis = .horizontal,
  super.mainAlignment = .center,
  super.crossAlignment = .center,
  super.spacing = 2.0,
  super.padding = .zero,
  final List<LayoutWidgetItem> items = const [],
}) extends LayoutNode {
  @override
  String get defaultLabel => axis == .horizontal ? 'Row Group' : 'Col Group';

  @override
  GroupContainer copyWith({
    String? id,
    String? name,
    bool clearName = false,
    LayoutSize? size,
    LayoutBounds? bounds,
    LayoutAxis? axis,
    LayoutAlign? mainAlignment,
    LayoutCrossAlign? crossAlignment,
    double? spacing,
    EdgeInsets? padding,
    List<LayoutWidgetItem>? items,
  }) {
    return GroupContainer(
      id: id ?? this.id,
      name: clearName ? null : (name ?? this.name),
      size: size ?? this.size,
      bounds: bounds ?? this.bounds,
      axis: axis ?? this.axis,
      mainAlignment: mainAlignment ?? this.mainAlignment,
      crossAlignment: crossAlignment ?? this.crossAlignment,
      spacing: spacing ?? this.spacing,
      padding: padding ?? this.padding,
      items: items != null ? List.unmodifiableOf(items) : this.items,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'node': 'group',
    'id': id,
    if (name != null) 'name': name,
    'size': size.toJson(),
    if (!bounds.isEmpty) 'bounds': bounds.toJson(),
    'axis': axis.name,
    'mainAlignment': mainAlignment.name,
    'crossAlignment': crossAlignment.name,
    if (spacing != 2.0) 'spacing': spacing,
    if (padding != .zero) 'padding': [padding.left, padding.top, padding.right, padding.bottom],
    'items': [for (final item in items) item.toJson()],
  };

  static GroupContainer? _tryFromJson(dynamic json) {
    if (json is! Map) return null;
    final base = LayoutNode._parseBaseJson(
      json,
      idPrefix: 'g',
      defaultMainAlignment: .center,
      defaultCrossAlignment: .center,
      defaultSpacing: 2.0,
    );

    final parsedItems = <LayoutWidgetItem>[];
    if (json['items'] is List) {
      for (final raw in json['items'] as List) {
        final item = LayoutWidgetItem.tryFromJson(raw);
        if (item != null) parsedItems.add(item);
      }
    }

    return GroupContainer(
      id: base.id,
      name: base.name,
      size: base.size,
      bounds: base.bounds,
      axis: base.axis,
      mainAlignment: base.mainAlignment,
      crossAlignment: base.crossAlignment,
      spacing: base.spacing,
      padding: base.padding,
      items: List.unmodifiableOf(parsedItems),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GroupContainer &&
      other.id == id &&
      other.name == name &&
      other.size == size &&
      other.bounds == bounds &&
      other.axis == axis &&
      other.mainAlignment == mainAlignment &&
      other.crossAlignment == crossAlignment &&
      other.spacing == spacing &&
      other.padding == padding &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(
    'group',
    id,
    name,
    size,
    bounds,
    axis,
    mainAlignment,
    crossAlignment,
    spacing,
    padding,
    Object.hashAll(items),
  );
}

// ====== Axis & Alignment =========================================================================

/// Direction along which a container lays out its children.
enum LayoutAxis(final String label) {
  horizontal('Horizontal'),
  vertical('Vertical');

  LayoutAxis get opposite => this == .horizontal ? .vertical : .horizontal;
}

/// Main-axis alignment for children inside a [LayoutNode] container.
enum LayoutAlign(final String label) {
  start('Start'),
  center('Center'),
  end('End'),
  spaceBetween('Space Between');

  MainAxisAlignment get mainAxis => switch (this) {
    .start => .start,
    .center => .center,
    .end => .end,
    .spaceBetween => .spaceBetween,
  };
}

/// Cross-axis alignment for children inside a [LayoutNode] container.
///
/// Controls vertical alignment on a horizontal row and horizontal alignment on a vertical column.
enum LayoutCrossAlign(final String label) {
  start('Start'),
  center('Center'),
  end('End'),
  stretch('Stretch');

  CrossAxisAlignment get crossAxis => switch (this) {
    .start => .start,
    .center => .center,
    .end => .end,
    .stretch => .stretch,
  };
}

// ====== Size Bounds ==============================================================================

/// Optional 2D pixel size bounds for a [LayoutNode].
///
/// Unset (`null`) fields impose no constraint on that axis.
@immutable
class const LayoutBounds({
  final double? minWidth,
  final double? maxWidth,
  final double? minHeight,
  final double? maxHeight,
}) {
  static const LayoutBounds none = LayoutBounds();

  /// Creates bounds with minimum values clamped to `0..2000`, maximum values clamped to `0..4000`,
  /// and `max >= min` enforced on each axis.
  factory clamped({double? minWidth, double? maxWidth, double? minHeight, double? maxHeight}) {
    ({double? min, double? max}) clampAxis(double? minVal, double? maxVal) {
      final cMin = minVal?.clamp(0.0, 2000.0);
      final cMax = maxVal == null ? null : math.max(cMin ?? 0.0, maxVal.clamp(0.0, 4000.0));
      return (min: cMin, max: cMax);
    }

    final width = clampAxis(minWidth, maxWidth);
    final height = clampAxis(minHeight, maxHeight);
    return LayoutBounds(
      minWidth: width.min,
      maxWidth: width.max,
      minHeight: height.min,
      maxHeight: height.max,
    );
  }

  bool get isEmpty =>
      minWidth == null && maxWidth == null && minHeight == null && maxHeight == null;

  /// Minimum bound along [axis], or `null` if unset.
  double? minFor(LayoutAxis axis) => axis == .horizontal ? minWidth : minHeight;

  /// Maximum bound along [axis], or `null` if unset.
  double? maxFor(LayoutAxis axis) => axis == .horizontal ? maxWidth : maxHeight;

  /// Clamps [extent] to this object's minimum/maximum along [axis], falling back to [defaultMin]
  /// when no explicit minimum is set.
  double clampExtent(double extent, LayoutAxis axis, {double defaultMin = 0.0}) {
    final minVal = minFor(axis) ?? defaultMin;
    final maxVal = maxFor(axis);
    final clamped = math.max(extent, minVal);
    return maxVal != null ? math.min(clamped, math.max(minVal, maxVal)) : clamped;
  }

  /// Resolves the effective `[min, max]` range along [axis] capped at [limit]
  /// (`0 <= min <= max <= limit`).
  ({double min, double max}) resolveAxisRange(LayoutAxis axis, {double limit = double.infinity}) {
    final rawMin = minFor(axis) ?? 0.0;
    final rawMax = maxFor(axis);
    if (limit.isFinite) {
      final minVal = math.min(rawMin, limit);
      final maxVal = rawMax != null ? math.min(limit, math.max(minVal, rawMax)) : limit;
      return (min: minVal, max: maxVal);
    }
    return (min: rawMin, max: rawMax != null ? math.max(rawMin, rawMax) : double.infinity);
  }

  /// Resolves effective [BoxConstraints] for a root node within [parentConstraints].
  ///
  /// Clamps bounds so the child never overflows [parentConstraints] and preserves tightness on
  /// axes where [parentConstraints] is tight.
  BoxConstraints resolveBoxConstraints(BoxConstraints parentConstraints) {
    ({double min, double max}) resolveAxis(LayoutAxis axis, double pMin, double pMax) {
      final range = resolveAxisRange(axis, limit: pMax);
      if (pMax.isFinite && pMin >= pMax) {
        return (min: range.max, max: range.max);
      }
      final minVal = math.max(pMin, range.min);
      return (min: minVal, max: math.max(minVal, range.max));
    }

    final width = resolveAxis(.horizontal, parentConstraints.minWidth, parentConstraints.maxWidth);
    final height = resolveAxis(.vertical, parentConstraints.minHeight, parentConstraints.maxHeight);
    return BoxConstraints(
      minWidth: width.min,
      maxWidth: width.max,
      minHeight: height.min,
      maxHeight: height.max,
    );
  }

  /// Returns a copy with [axis] bounds replaced and clamped so `max >= min`.
  LayoutBounds withAxis(LayoutAxis axis, {double? min, double? max}) => axis == .horizontal
      ? .clamped(minWidth: min, maxWidth: max, minHeight: minHeight, maxHeight: maxHeight)
      : .clamped(minWidth: minWidth, maxWidth: maxWidth, minHeight: min, maxHeight: max);

  Map<String, dynamic> toJson() => {
    if (minWidth != null) 'minWidth': minWidth,
    if (maxWidth != null) 'maxWidth': maxWidth,
    if (minHeight != null) 'minHeight': minHeight,
    if (maxHeight != null) 'maxHeight': maxHeight,
  };

  static LayoutBounds fromJson(dynamic json) {
    if (json is! Map) return .none;
    return .clamped(
      minWidth: _readNum(json['minWidth']),
      maxWidth: _readNum(json['maxWidth']),
      minHeight: _readNum(json['minHeight']),
      maxHeight: _readNum(json['maxHeight']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LayoutBounds &&
      other.minWidth == minWidth &&
      other.maxWidth == maxWidth &&
      other.minHeight == minHeight &&
      other.maxHeight == maxHeight;

  @override
  int get hashCode => Object.hash(minWidth, maxWidth, minHeight, maxHeight);
}

// ====== Pane & Widget Sizing =====================================================================

/// Sizing policy of a pane inside a [SplitContainer].
@immutable
sealed class const LayoutSize() {
  String get shortLabel;

  Map<String, dynamic> toJson();

  static LayoutSize fromJson(dynamic json) {
    if (json is! Map) return const FlexSize(1.0);
    return switch (json['type']) {
      'fixed' => FixedSize(_readNum(json['pixels'])?.clamp(16.0, 4000.0) ?? 160.0),
      'fit' => const FitContentSize(),
      _ => FlexSize(_readNum(json['weight'])?.clamp(0.01, 100.0) ?? 1.0),
    };
  }
}

/// Proportional share of remaining space inside a [SplitContainer].
final class const FlexSize(final double weight) extends LayoutSize {
  @override
  String get shortLabel => _formatFlexLabel(weight);

  @override
  Map<String, dynamic> toJson() => {'type': 'flex', 'weight': weight};

  @override
  bool operator ==(Object other) => other is FlexSize && other.weight == weight;

  @override
  int get hashCode => Object.hash('flex', weight);
}

/// Fixed pixel size inside a [SplitContainer] (still resizable via drag handles).
final class const FixedSize(final double pixels) extends LayoutSize {
  @override
  String get shortLabel => '${pixels.round()}px';

  @override
  Map<String, dynamic> toJson() => {'type': 'fixed', 'pixels': pixels};

  @override
  bool operator ==(Object other) => other is FixedSize && other.pixels == pixels;

  @override
  int get hashCode => Object.hash('fixed', pixels);
}

/// Shrink-wraps to the child's intrinsic content extent along the parent split axis.
final class const FitContentSize() extends LayoutSize {
  @override
  String get shortLabel => 'fit';

  @override
  Map<String, dynamic> toJson() => const {'type': 'fit'};

  @override
  bool operator ==(Object other) => other is FitContentSize;

  @override
  int get hashCode => 'fit'.hashCode;
}

/// Optional main-axis sizing override for a [LayoutWidgetItem] inside a [GroupContainer].
@immutable
sealed class const LayoutWidgetSize() {
  String get shortLabel;

  Map<String, dynamic> toJson();

  static LayoutWidgetSize? tryFromJson(dynamic json) {
    if (json is! Map) return null;
    return switch (json['type']) {
      'fill' => WidgetFillSize(_readNum(json['weight'])?.clamp(0.01, 100.0) ?? 1.0),
      'fixed' => WidgetFixedSize(_readNum(json['pixels'])?.clamp(16.0, 4000.0) ?? 120.0),
      _ => null,
    };
  }
}

/// Expands to fill available main-axis space inside a [GroupContainer] proportionally to [weight].
final class const WidgetFillSize(final double weight) extends LayoutWidgetSize {
  @override
  String get shortLabel => _formatFlexLabel(weight);

  @override
  Map<String, dynamic> toJson() => {'type': 'fill', if (weight != 1.0) 'weight': weight};

  @override
  bool operator ==(Object other) => other is WidgetFillSize && other.weight == weight;

  @override
  int get hashCode => Object.hash('fill', weight);
}

/// Forces a fixed pixel extent along the owning [GroupContainer]'s main axis.
final class const WidgetFixedSize(final double pixels) extends LayoutWidgetSize {
  @override
  String get shortLabel => '${pixels.round()}px';

  @override
  Map<String, dynamic> toJson() => {'type': 'fixed', 'pixels': pixels};

  @override
  bool operator ==(Object other) => other is WidgetFixedSize && other.pixels == pixels;

  @override
  int get hashCode => Object.hash('fixed', pixels);
}

/// A generic widget entry inside a [GroupContainer].
@immutable
class const LayoutWidgetItem({
  required final String id,
  required final String type,
  final LayoutWidgetSize? size,
}) {
  LayoutWidgetItem withSize(LayoutWidgetSize? nextSize) =>
      LayoutWidgetItem(id: id, type: type, size: nextSize);

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    if (size != null) 'size': size!.toJson(),
  };

  static LayoutWidgetItem? tryFromJson(dynamic json) {
    if (json is! Map) return null;
    final type = json['type'];
    if (type is! String || type.isEmpty) return null;
    final id = json['id'] is String && (json['id'] as String).isNotEmpty
        ? json['id'] as String
        : nextLayoutId('w');
    _bumpLayoutIdCounter(id);
    return LayoutWidgetItem(id: id, type: type, size: LayoutWidgetSize.tryFromJson(json['size']));
  }

  @override
  bool operator ==(Object other) =>
      other is LayoutWidgetItem && other.id == id && other.type == type && other.size == size;

  @override
  int get hashCode => Object.hash(id, type, size);
}

// ====== ID Generation ============================================================================

/// Generates a unique layout ID with [prefix] using the monotonic counter.
///
/// Call [syncLayoutIdCounter] after loading a serialized or preset tree to avoid collisions.
String nextLayoutId([String prefix = 'n']) => '${prefix}_${++_layoutIdCounter}';

/// Advances the internal ID generator past every numeric suffix already present in [root]
/// so newly generated IDs cannot collide with loaded or preset trees.
void syncLayoutIdCounter(LayoutNode root) {
  _bumpLayoutIdCounter(root.id);
  switch (root) {
    case SplitContainer(:final children):
      for (final child in children) {
        syncLayoutIdCounter(child);
      }
    case GroupContainer(:final items):
      for (final item in items) {
        _bumpLayoutIdCounter(item.id);
      }
  }
}

// ====== Private Helpers ==========================================================================

typedef _LayoutNodeBaseFields = ({
  String id,
  String? name,
  LayoutSize size,
  LayoutBounds bounds,
  LayoutAxis axis,
  LayoutAlign mainAlignment,
  LayoutCrossAlign crossAlignment,
  double spacing,
  EdgeInsets padding,
});

int _layoutIdCounter = 0;

void _bumpLayoutIdCounter(String id) {
  final sep = id.lastIndexOf('_');
  if (sep == -1) return;
  final parsed = int.tryParse(id.substring(sep + 1));
  if (parsed != null && parsed > _layoutIdCounter) {
    _layoutIdCounter = parsed;
  }
}

double? _readNum(dynamic value) => value is num && value.isFinite ? value.toDouble() : null;

String _formatFlexLabel(double weight) {
  final fixed = weight.toStringAsFixed(2);
  return '${fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed}fr';
}
