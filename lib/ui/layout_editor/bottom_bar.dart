import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/layout_editor/canvas_viewport.dart';
import 'package:nordplayer/ui/layout_editor/editor_controller.dart';
import 'package:nordplayer/ui/layout_editor/editor_widgets.dart';
import 'package:nordplayer/ui/layout_editor/layout_zone.dart';
import 'package:nordplayer/ui/shared/popover.dart';

// ====== Bottom Bar ===============================================================================

/// Unified bottom status bar for the layout editor.
///
/// Hosts left-dock panel toggles and transient status/preview messages on the left, simulated
/// window size and zoom controls in the center, and JSON transfer, static-theme toggle,
/// shortcuts, and the right-dock inspector toggle on the right.
class const EditorBottomBar({
  super.key,
  required final bool useStaticTheme,
  final double height = 28.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final editor = LayoutEditorScope.of(context);
    final windowSize = MediaQuery.sizeOf(context);
    final metrics = editor.resolveFrameMetrics(windowSize);
    final colorScheme = Theme.of(context).colorScheme;

    final leftControls = Row(
      children: [
        for (var i = 0; i < EditorLeftPanel.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          _StatusIconButton(
            icon: EditorLeftPanel.values[i].icon,
            tooltip: editor.activeLeftPanel == EditorLeftPanel.values[i]
                ? 'Hide ${EditorLeftPanel.values[i].label} (Ctrl+B)'
                : 'Show ${EditorLeftPanel.values[i].label}',
            active: editor.activeLeftPanel == EditorLeftPanel.values[i],
            onPressed: () => editor.toggleLeftPanel(EditorLeftPanel.values[i]),
          ),
        ],
        const SizedBox(width: 8),
        Expanded(
          child: ValueListenableBuilder<EditorStatusMessage?>(
            valueListenable: editor.statusMessage,
            builder: (context, statusMessage, _) => _LeftStatusBanner(
              statusMessage: statusMessage,
              isPreview: editor.isPreview,
              onDismissStatus: editor.clearStatus,
            ),
          ),
        ),
      ],
    );

    final centerControls = Row(
      mainAxisSize: .min,
      children: [
        _WindowSizeControl(
          preset: editor.windowSizePreset,
          customSize: editor.customWindowSize,
          activeSize: metrics.contentSize,
          resolveOptionSize: (option) => editor.resolvePresetOptionSize(option, windowSize),
          onSelectPreset: editor.selectWindowSizePreset,
        ),
        const EditorBarDivider(height: 12, horizontalMargin: 4),
        _ZoomControl(controller: editor.activeViewport),
      ],
    );

    final rightControls = Row(
      mainAxisSize: .min,
      children: [
        _JsonMenu(
          activeZone: editor.activeZone,
          isPreview: editor.isPreview,
          onCopyZone: () => unawaited(editor.copyActiveZoneJson()),
          onPasteZone: () => unawaited(editor.pasteActiveZoneJson()),
          onCopyAllZones: () => unawaited(editor.copyAllZonesJson()),
          onPasteAllZones: () => unawaited(editor.pasteAllZonesJson()),
        ),
        const EditorBarDivider(height: 12, horizontalMargin: 4),
        _StaticThemeButton(useStaticTheme: useStaticTheme, onPressed: editor.toggleStaticTheme),
        const EditorBarDivider(height: 12, horizontalMargin: 4),
        const _ShortcutsMenu(),
        const EditorBarDivider(height: 12, horizontalMargin: 4),
        _StatusIconButton(
          icon: LucideIcons.slidersHorizontal,
          tooltip: editor.showRightBar
              ? 'Hide Inspector (Ctrl+Shift+B)'
              : 'Show Inspector (Ctrl+Shift+B)',
          active: editor.showRightBar,
          onPressed: editor.toggleRightBar,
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

class const _LeftStatusBanner({
  required final EditorStatusMessage? statusMessage,
  required final bool isPreview,
  required final VoidCallback onDismissStatus,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelMedium = theme.textTheme.labelMedium;

    final Widget child;
    if (statusMessage case final message?) {
      final accent = message.isError ? colorScheme.error : colorScheme.primary;
      child = MouseRegion(
        key: ValueKey('status_${message.text}_${message.isError}'),
        cursor: SystemMouseCursors.click,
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
      child = Row(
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
      child = const SizedBox.shrink(key: ValueKey('idle'));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) =>
          Stack(alignment: .centerLeft, children: [...previousChildren, ?currentChild]),
      child: child,
    );
  }
}

// ====== Center Controls: Window Size & Zoom ======================================================

class const _WindowSizeControl({
  required final WindowSizePreset preset,
  required final Size? customSize,
  required final Size activeSize,
  required final Size Function(WindowSizePreset option) resolveOptionSize,
  required final ValueChanged<WindowSizePreset> onSelectPreset,
}) extends StatelessWidget {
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
              const EditorPopoverHeader(title: 'WINDOW SIZE'),
              for (final option in WindowSizePreset.values)
                _WindowSizePresetRow(
                  label: option.label,
                  dimensions: resolveOptionSize(option),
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

    return EditorPopoverItem(
      selected: isSelected,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: .ellipsis,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: isSelected ? .w600 : .w500, color: colorScheme.onSurface),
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
              const EditorPopoverHeader(title: 'EDITING'),
              for (final item in _editingShortcuts)
                _ShortcutRow(action: item.action, keys: item.keys),
              Divider(
                height: 13,
                thickness: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
              const EditorPopoverHeader(title: 'VIEW & CANVAS'),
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

    return EditorPopoverItem(
      onTap: enabled ? onTap : null,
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
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
