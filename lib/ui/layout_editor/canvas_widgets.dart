import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Minimum and maximum simulated window dimensions supported by the layout editor.
const double minSimulatedWindowWidth = 640.0;
const double maxSimulatedWindowWidth = 3840.0;
const double minSimulatedWindowHeight = 480.0;
const double maxSimulatedWindowHeight = 2160.0;

/// Simulated window dimensions for the layout editor canvas.
enum WindowSizePreset({required final String label, required final Size? size}) {
  currentWindow(label: 'Current Window', size: null),
  minimum(label: 'Minimum', size: Size(640, 480)),
  defaultWindow(label: 'Default', size: Size(1080, 720)),
  fhd(label: '1080p', size: Size(1920, 1080)),
  qhd(label: '1440p', size: Size(2560, 1440));

  Size resolve(Size windowSize) => size ?? windowSize;
}

/// Floating simulated window size selector pill anchored to the bottom-left corner of the canvas.
class const CanvasWindowSizeHud({
  super.key,
  required final WindowSizePreset preset,
  required final Size? customSize,
  required final Size windowSize,
  required final Size activeSize,
  final double? fixedWidth,
  final double? fixedHeight,
  final double minHeight = minSimulatedWindowHeight,
  final double maxHeight = maxSimulatedWindowHeight,
  final Size Function(Size windowSize)? resolveOptionSize,
  required final ValueChanged<WindowSizePreset> onSelectPreset,
  required final ValueChanged<Size> onCustomSizeChanged,
}) extends StatelessWidget {
  Size _resolvedOptionSize(WindowSizePreset option) {
    final base = option.resolve(windowSize);
    if (resolveOptionSize != null) return resolveOptionSize!(base);
    return Size(fixedWidth ?? base.width, fixedHeight ?? base.height);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isSimulated = customSize != null || preset != .currentWindow;
    final label = customSize != null ? 'Custom' : preset.label;
    final dimsText = '${activeSize.width.round()} × ${activeSize.height.round()}';

    return Popover(
      preferredAlignment: .start,
      offset: const Offset(0, 6),
      padding: const .all(6),
      anchorBuilder: (context, controller, _) {
        final isOpen = controller.isShowing;
        return Tooltip(
          message: 'Simulated window size',
          waitDuration: const Duration(milliseconds: 400),
          child: Container(
            height: 28,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: .circular(999),
              border: .all(color: isOpen ? colorScheme.primary : colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: .circular(999),
              clipBehavior: .antiAlias,
              child: InkWell(
                onTap: controller.toggle,
                hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
                splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
                child: Padding(
                  padding: const .only(left: 9, right: 7),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Icon(
                        LucideIcons.monitor,
                        size: 12.5,
                        color: isSimulated ? colorScheme.primary : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: textTheme.labelMedium?.copyWith(color: colorScheme.onSurface),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        dimsText,
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 10.5,
                          color: isSimulated ? colorScheme.primary : colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        isOpen ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                        size: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      popoverBuilder: (context, controller) {
        return SizedBox(
          width: 256,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Padding(
                padding: const .fromLTRB(8, 4, 8, 6),
                child: Text(
                  'WINDOW SIZE',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: .w600,
                    letterSpacing: 0.7,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ),
              for (final option in WindowSizePreset.values)
                _WindowSizePresetRow(
                  label: option.label,
                  dimensions: _resolvedOptionSize(option),
                  isSelected: customSize == null && option == preset,
                  onTap: () {
                    controller.hide();
                    onSelectPreset(option);
                  },
                ),
              Padding(
                padding: const .symmetric(vertical: 6),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              Padding(
                padding: const .fromLTRB(4, 0, 4, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: InspectorNumberInput(
                        fieldKey: 'window_size_w',
                        label: 'W',
                        unit: null,
                        value: fixedWidth ?? activeSize.width,
                        min: minSimulatedWindowWidth,
                        max: maxSimulatedWindowWidth,
                        step: 10,
                        enabled: fixedWidth == null,
                        onCommit: (nextW, _) {
                          if (nextW == null) return;
                          onCustomSizeChanged(Size(nextW, activeSize.height));
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: InspectorNumberInput(
                        fieldKey: 'window_size_h',
                        label: 'H',
                        unit: null,
                        value: fixedHeight ?? activeSize.height,
                        min: minHeight,
                        max: maxHeight,
                        step: 10,
                        enabled: fixedHeight == null,
                        onCommit: (nextH, _) {
                          if (nextH == null) return;
                          onCustomSizeChanged(Size(activeSize.width, nextH));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class const _WindowSizePresetRow({
  required final String label,
  required final Size dimensions,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const .symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: .circular(6),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
          child: Padding(
            padding: const .symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: isSelected ? .w600 : .w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${dimensions.width.round()} × ${dimensions.height.round()}',
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 10.5,
                    color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(
                  width: 18,
                  child: isSelected
                      ? Align(
                          alignment: .centerRight,
                          child: Icon(LucideIcons.check, size: 13, color: colorScheme.primary),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating zoom controls pill anchored to the bottom-right corner of the canvas.
class const CanvasZoomHud({super.key, required final CanvasViewportController controller})
    extends StatelessWidget {
  static const Size _hudButtonSize = Size(22, 22);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<CanvasViewportState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final isActual = controller.isActualSize;
        final isFitted = controller.isFitted;

        return Container(
          height: 28,
          padding: const .symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: .circular(999),
            border: .all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: .min,
            children: [
              EditorIconButton(
                icon: LucideIcons.minus,
                tooltip: 'Zoom out (Ctrl+-)',
                color: colorScheme.onSurface,
                size: _hudButtonSize,
                borderRadius: 999,
                onPressed: state.canZoomOut ? controller.zoomOut : null,
              ),
              Tooltip(
                message: isActual ? 'Actual size (100%)' : 'Zoom to 100% (Ctrl+1)',
                waitDuration: const Duration(milliseconds: 400),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: .circular(4),
                  child: InkWell(
                    onTap: isActual ? null : controller.zoomToActualSize,
                    borderRadius: .circular(4),
                    hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
                    splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 44),
                      height: 22,
                      alignment: .center,
                      padding: const .symmetric(horizontal: 4),
                      child: Text(
                        '${state.zoomPercent}%',
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 10.5,
                          fontWeight: !isFitted ? .w600 : .w400,
                          color: !isFitted ? colorScheme.primary : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              EditorIconButton(
                icon: LucideIcons.plus,
                tooltip: 'Zoom in (Ctrl++)',
                color: colorScheme.onSurface,
                size: _hudButtonSize,
                borderRadius: 999,
                onPressed: state.canZoomIn ? controller.zoomIn : null,
              ),
              Container(
                width: 1,
                height: 12,
                margin: const .symmetric(horizontal: 3),
                color: colorScheme.outlineVariant,
              ),
              EditorIconButton(
                icon: LucideIcons.scan,
                tooltip: 'Fit to view (Ctrl+0)',
                color: colorScheme.onSurface,
                size: _hudButtonSize,
                borderRadius: 999,
                onPressed: isFitted ? null : controller.fitToViewport,
              ),
              EditorIconButton(
                icon: LucideIcons.locateFixed,
                tooltip: 'Center view',
                color: colorScheme.onSurface,
                size: _hudButtonSize,
                borderRadius: 999,
                onPressed: controller.isCentered ? null : controller.center,
              ),
            ],
          ),
        );
      },
    );
  }
}
