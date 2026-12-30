/// Reusable declarative layout tree, space solver, immutable editor operations,
/// and live/editable renderer.
///
/// ## Architecture
/// - **Model** ([LayoutNode]): Immutable tree of [SplitContainer]s (dividing space
///   into resizable panes via [FlexSize], [FixedSize], or [FitContentSize]) and leaf
///   [GroupContainer]s holding ordered [LayoutWidgetItem]s.
/// - **Invariants** ([LayoutOps]): Preserves nested same-axis splits and auto-unwraps
///   empty or single-child splits.
/// - **Solver** ([solveSplitExtents], [solveDividerResize]): Pure pixel allocation
///   and divider resize math with zero Flutter widget dependencies.
/// - **Editing** ([LayoutEditController], [LayoutEditState]): Draft state,
///   undo/redo with edit coalescing, node + widget selection, and live divider resize.
/// - **Rendering** ([LayoutTreeView]): Renders any [LayoutNode] tree in zero-overhead
///   runtime mode (`editController == null`) or interactive edit mode with overlaid
///   resize handles, container docking, and widget insertion carets (zero layout shift).
library;

export 'layout_edit_controller.dart';
export 'layout_edit_overlays.dart' show ContainerDragFeedback, LayoutDraggable;
export 'layout_node.dart';
export 'layout_operations.dart';
export 'layout_renderer.dart';
export 'layout_solver.dart';
