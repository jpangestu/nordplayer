import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/layout_editor/left_bar.dart' show EditorLeftPanel;
import 'package:nordplayer/ui/shared/popover.dart';

/// Transient feedback shown on the left side of [EditorBottomBar].
@immutable
class const EditorStatusMessage({required final String text, final bool isError = false});

/// Unified bottom status bar for the layout editor.
///
/// Hosts left-dock panel toggles and transient status/preview messages on the left, simulated
/// window size and zoom controls in the center, and JSON transfer, static-theme toggle,
/// shortcuts, and the right-dock inspector toggle on the right.
class const EditorBottomBar({
  super.key,
  required final LayoutZone activeZone,
  required final EditorLeftPanel? activeLeftPanel,
  required final ValueChanged<EditorLeftPanel> onToggleLeftPanel,
  required final bool showRightBar,
  required final VoidCallback onToggleRightBar,
  required final CanvasViewportController viewportController,
  required final Size windowSize,
  required final Size contentSize,
  final double? fixedWidth,
  final double? fixedHeight,
  final Size Function(Size windowSize)? resolveOptionSize,
  required final WindowSizePreset windowSizePreset,
  required final Size? customWindowSize,
  required final ValueChanged<WindowSizePreset> onSelectWindowSizePreset,
  required final bool isPreview,
  required final bool useStaticTheme,
  required final VoidCallback onToggleStaticTheme,
  required final VoidCallback onCopyZoneJson,
  required final VoidCallback onPasteZoneJson,
  required final VoidCallback onCopyAllZonesJson,
  required final VoidCallback onPasteAllZonesJson,
  final EditorStatusMessage? statusMessage,
  final VoidCallback? onDismissStatus,
  final double height = 28.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelMedium = theme.textTheme.labelMedium;

    final Widget leftStatus;
    if (statusMessage case final message?) {
      final accent = message.isError ? colorScheme.error : colorScheme.primary;
      leftStatus = MouseRegion(
        key: ValueKey('status_${message.text}_${message.isError}'),
        cursor: onDismissStatus != null ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          onTap: onDismissStatus,
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(
                message.isError ? LucideIcons.circleAlert : LucideIcons.check,
                size: 12.5,
                color: accent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  message.text,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: labelMedium?.copyWith(
                    fontWeight: .w500,
                    color: message.isError ? colorScheme.error : colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else if (isPreview) {
      leftStatus = Row(
        key: const ValueKey('preview'),
        mainAxisSize: .min,
        children: [
          Icon(LucideIcons.eye, size: 12, color: colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            'Preview mode',
            style: labelMedium?.copyWith(fontWeight: .w600, color: colorScheme.primary),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '· Press Ctrl+P to return to editing',
              overflow: .ellipsis,
              style: labelMedium?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    } else {
      leftStatus = const SizedBox.shrink(key: ValueKey('idle'));
    }

    final leftControls = Row(
      children: [
        for (var i = 0; i < EditorLeftPanel.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          _StatusIconButton(
            icon: EditorLeftPanel.values[i].icon,
            tooltip: activeLeftPanel == EditorLeftPanel.values[i]
                ? 'Hide ${EditorLeftPanel.values[i].label} (Ctrl+B)'
                : 'Show ${EditorLeftPanel.values[i].label}',
            active: activeLeftPanel == EditorLeftPanel.values[i],
            onPressed: () => onToggleLeftPanel(EditorLeftPanel.values[i]),
          ),
        ],
        const SizedBox(width: 8),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 140),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (currentChild, previousChildren) =>
                Stack(alignment: .centerLeft, children: [...previousChildren, ?currentChild]),
            child: leftStatus,
          ),
        ),
      ],
    );

    final centerControls = Row(
      mainAxisSize: .min,
      children: [
        _WindowSizeControl(
          preset: windowSizePreset,
          customSize: customWindowSize,
          windowSize: windowSize,
          activeSize: contentSize,
          fixedWidth: fixedWidth,
          fixedHeight: fixedHeight,
          resolveOptionSize: resolveOptionSize,
          onSelectPreset: onSelectWindowSizePreset,
        ),
        const _StatusDivider(),
        _ZoomControl(controller: viewportController),
      ],
    );

    final rightControls = Row(
      mainAxisSize: .min,
      children: [
        _JsonMenu(
          activeZone: activeZone,
          isPreview: isPreview,
          onCopyZone: onCopyZoneJson,
          onPasteZone: onPasteZoneJson,
          onCopyAllZones: onCopyAllZonesJson,
          onPasteAllZones: onPasteAllZonesJson,
        ),
        const _StatusDivider(),
        _StaticThemeButton(useStaticTheme: useStaticTheme, onPressed: onToggleStaticTheme),
        const _StatusDivider(),
        const _ShortcutsMenu(),
        const _StatusDivider(),
        _StatusIconButton(
          icon: LucideIcons.slidersHorizontal,
          tooltip: showRightBar ? 'Hide Inspector (Ctrl+Shift+B)' : 'Show Inspector (Ctrl+Shift+B)',
          active: showRightBar,
          onPressed: onToggleRightBar,
        ),
      ],
    );

    return Container(
      height: height,
      padding: const .symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(child: leftControls),
          const SizedBox(width: 8),
          centerControls,
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: .centerRight,
              child: FittedBox(fit: .scaleDown, alignment: .centerRight, child: rightControls),
            ),
          ),
        ],
      ),
    );
  }
}

// ====== Center Controls: Window Size & Zoom ======================================================

class const _WindowSizeControl({
  required final WindowSizePreset preset,
  required final Size? customSize,
  required final Size windowSize,
  required final Size activeSize,
  final double? fixedWidth,
  final double? fixedHeight,
  final Size Function(Size windowSize)? resolveOptionSize,
  required final ValueChanged<WindowSizePreset> onSelectPreset,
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
      preferredAlignment: .center,
      preferAbove: true,
      offset: const Offset(0, 6),
      padding: const .all(6),
      anchorBuilder: (context, controller, _) {
        final isOpen = controller.isShowing;
        final highlight = isOpen || isSimulated;
        return _StatusBarButton(
          tooltip: 'Simulated window size ($label)',
          onPressed: controller.toggle,
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(
                LucideIcons.monitor,
                size: 12,
                color: highlight ? colorScheme.primary : colorScheme.onSurfaceVariant,
              ),
              if (isSimulated) ...[
                const SizedBox(width: 5),
                Text(label, style: textTheme.labelMedium?.copyWith(color: colorScheme.onSurface)),
              ],
              const SizedBox(width: 5),
              Text(
                dimsText,
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 10.5,
                  color: highlight ? colorScheme.primary : colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                isOpen ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                size: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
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
              const _PopoverSectionHeader(title: 'WINDOW SIZE'),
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

class const _ZoomControl({required final CanvasViewportController controller})
    extends StatelessWidget {
  static const Size _buttonSize = Size(20, 20);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<CanvasViewportState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final isActual = controller.isActualSize;
        final isFitted = controller.isFitted;
        final String zoomTooltip;
        final VoidCallback? onZoomTap;
        if (!isFitted) {
          zoomTooltip = 'Fit to view (Ctrl+0)';
          onZoomTap = controller.fitToViewport;
        } else if (!isActual) {
          zoomTooltip = 'Zoom to 100% (Ctrl+1)';
          onZoomTap = controller.zoomToActualSize;
        } else {
          zoomTooltip = 'Fitted at 100%';
          onZoomTap = null;
        }

        return Row(
          mainAxisSize: .min,
          children: [
            EditorIconButton(
              icon: LucideIcons.minus,
              tooltip: 'Zoom out (Ctrl+-)',
              color: colorScheme.onSurface,
              iconSize: 12,
              size: _buttonSize,
              onPressed: state.canZoomOut ? controller.zoomOut : null,
            ),
            _StatusBarButton(
              tooltip: zoomTooltip,
              horizontalPadding: 3,
              onPressed: onZoomTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 34),
                child: Text(
                  '${state.zoomPercent}%',
                  textAlign: .center,
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 10.5,
                    fontWeight: !isFitted ? .w600 : .w400,
                    color: !isFitted ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            EditorIconButton(
              icon: LucideIcons.plus,
              tooltip: 'Zoom in (Ctrl++)',
              color: colorScheme.onSurface,
              iconSize: 12,
              size: _buttonSize,
              onPressed: state.canZoomIn ? controller.zoomIn : null,
            ),
          ],
        );
      },
    );
  }
}

// ====== Right Controls: JSON, Theme & Shortcuts ==================================================

class const _JsonMenu({
  required final LayoutZone activeZone,
  required final bool isPreview,
  required final VoidCallback onCopyZone,
  required final VoidCallback onPasteZone,
  required final VoidCallback onCopyAllZones,
  required final VoidCallback onPasteAllZones,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Popover(
      preferredAlignment: .end,
      preferAbove: true,
      offset: const Offset(0, 6),
      padding: const .all(6),
      anchorBuilder: (context, controller, _) {
        final isOpen = controller.isShowing;
        return _StatusBarButton(
          tooltip: 'Copy or paste layout JSON',
          onPressed: controller.toggle,
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(
                LucideIcons.braces,
                size: 12,
                color: isOpen ? colorScheme.primary : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                'JSON',
                style: textTheme.labelMedium?.copyWith(
                  color: isOpen ? colorScheme.primary : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
      popoverBuilder: (context, controller) {
        return SizedBox(
          width: 216,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              _PopoverActionRow(
                icon: LucideIcons.copy,
                label: 'Copy ${activeZone.label}',
                onTap: () {
                  controller.hide();
                  onCopyZone();
                },
              ),
              _PopoverActionRow(
                icon: LucideIcons.clipboardPaste,
                label: 'Paste into ${activeZone.label}',
                subtitle: isPreview ? 'Exit preview to paste' : null,
                enabled: !isPreview,
                onTap: () {
                  controller.hide();
                  onPasteZone();
                },
              ),
              Divider(
                height: 11,
                thickness: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
              _PopoverActionRow(
                icon: LucideIcons.files,
                label: 'Copy All Zones',
                onTap: () {
                  controller.hide();
                  onCopyAllZones();
                },
              ),
              _PopoverActionRow(
                icon: LucideIcons.clipboardPaste,
                label: 'Paste All Zones',
                subtitle: isPreview ? 'Exit preview to paste' : null,
                enabled: !isPreview,
                onTap: () {
                  controller.hide();
                  onPasteAllZones();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class const _StaticThemeButton({
  required final bool useStaticTheme,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return _StatusBarButton(
      tooltip: useStaticTheme
          ? 'Static theme locked (click to use live theme)'
          : 'Using live theme (click to lock static theme)',
      onPressed: onPressed,
      child: Row(
        mainAxisSize: .min,
        children: [
          Icon(LucideIcons.palette, size: 12, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            useStaticTheme ? 'Static' : 'Live',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: useStaticTheme ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class const _ShortcutsMenu() extends StatelessWidget {
  static const List<({String action, String keys})> _editingShortcuts = [
    (action: 'Undo / Redo', keys: 'Ctrl+Z / Ctrl+Y'),
    (action: 'Save all zones', keys: 'Ctrl+S'),
    (action: 'Toggle preview', keys: 'Ctrl+P'),
    (action: 'Drill into container', keys: 'Double-click'),
    (action: 'Deep-select / drop', keys: 'Ctrl + Click / Drag'),
    (action: 'Select parent', keys: 'Esc'),
    (action: 'Rename in tree', keys: 'F2'),
    (action: 'Remove selected', keys: 'Del'),
    (action: '10× input nudge', keys: 'Shift + ↑/↓'),
  ];

  static const List<({String action, String keys})> _canvasShortcuts = [
    (action: 'Toggle sidebars', keys: 'Ctrl+B / Ctrl+Shift+B'),
    (action: 'Pan canvas', keys: 'Space + Drag'),
    (action: 'Horizontal pan', keys: 'Shift + Scroll'),
    (action: 'Zoom at cursor', keys: 'Ctrl + Scroll'),
    (action: 'Fit / 100% zoom', keys: 'Ctrl+0 / Ctrl+1'),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Popover(
      preferredAlignment: .end,
      preferAbove: true,
      offset: const Offset(0, 6),
      padding: const .all(8),
      anchorBuilder: (context, controller, _) => _StatusIconButton(
        icon: LucideIcons.keyboard,
        tooltip: 'Keyboard shortcuts',
        active: controller.isShowing,
        onPressed: controller.toggle,
      ),
      popoverBuilder: (context, _) {
        return SizedBox(
          width: 268,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const _PopoverSectionHeader(title: 'EDITING'),
              for (final item in _editingShortcuts)
                _ShortcutRow(action: item.action, keys: item.keys),
              Divider(
                height: 13,
                thickness: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
              const _PopoverSectionHeader(title: 'VIEW & CANVAS'),
              for (final item in _canvasShortcuts)
                _ShortcutRow(action: item.action, keys: item.keys),
            ],
          ),
        );
      },
    );
  }
}

class const _ShortcutRow({required final String action, required final String keys})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const .symmetric(horizontal: 6, vertical: 3.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              action,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: colorScheme.onSurface),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const .symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: .circular(4),
              border: .all(color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
            ),
            child: Text(
              keys,
              style: TextStyle(
                fontFamily: 'jetbrains_mono',
                fontSize: 9.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ====== Shared Status Bar Primitives =============================================================

class const _StatusIconButton({
  required final IconData icon,
  required final String tooltip,
  required final bool active,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return _StatusBarButton(
      tooltip: tooltip,
      horizontalPadding: 4,
      onPressed: onPressed,
      child: Icon(
        icon,
        size: 13,
        color: active ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class const _StatusBarButton({
  required final String tooltip,
  required final VoidCallback? onPressed,
  final double horizontalPadding = 6,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: Colors.transparent,
        borderRadius: .circular(4),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onPressed,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.12),
          child: SizedBox(
            height: 22,
            child: Padding(
              padding: .symmetric(horizontal: horizontalPadding),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class const _PopoverSectionHeader({required final String title}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const .fromLTRB(8, 3, 8, 5),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontWeight: .w600,
          letterSpacing: 0.7,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
        ),
      ),
    );
  }
}

class const _PopoverActionRow({
  required final IconData icon,
  required final String label,
  final String? subtitle,
  final bool enabled = true,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.45);
    final iconColor = enabled
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.4);

    return Padding(
      padding: const .symmetric(vertical: 1),
      child: Material(
        color: Colors.transparent,
        borderRadius: .circular(6),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
          splashColor: colorScheme.onSurface.withValues(alpha: 0.10),
          child: Padding(
            padding: const .symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Icon(icon, size: 13.5, color: iconColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: foreground),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class const _StatusDivider() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 12,
      margin: const .symmetric(horizontal: 4),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}
