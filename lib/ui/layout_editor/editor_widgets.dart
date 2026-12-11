import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/layout/layout.dart';

/// Shared icon representing a placeable widget across the layout editor.
const IconData editorWidgetIcon = LucideIcons.layoutGrid;

/// Whether the current primary focus belongs to an [EditableText] field.
bool isEditableTextFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx != null &&
      (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
}

/// Returns the icon representing a container of the given kind and [axis].
IconData editorContainerAxisIcon({required bool isSplit, required LayoutAxis axis}) {
  if (isSplit) {
    return axis == LayoutAxis.horizontal ? LucideIcons.columns2 : LucideIcons.rows2;
  }
  return axis == LayoutAxis.horizontal
      ? LucideIcons.rectangleHorizontal
      : LucideIcons.rectangleVertical;
}

extension LayoutNodeEditorIconX on LayoutNode {
  IconData get editorIcon => editorContainerAxisIcon(isSplit: this is SplitContainer, axis: axis);
}

// ====== Shared Widgets ===========================================================================

class const EditorPanelHeader({super.key, required final String title, final Widget? trailing})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'inter',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: trailing!),
            ),
          ],
        ],
      ),
    );
  }
}

class const EditorIconButton({
  super.key,
  required final IconData icon,
  required final String tooltip,
  required final VoidCallback? onPressed,
  final bool active = false,
  final double iconSize = 13.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(
            icon,
            size: iconSize,
            color: !enabled
                ? colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
                : active
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class const EditorWidgetDragFeedback({super.key, required final String label})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colorScheme.tertiary.withValues(alpha: 0.7)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(editorWidgetIcon, size: 14, color: colorScheme.tertiary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ====== Right Bar Inspector Primitives ===========================================================

class const InspectorSection({
  super.key,
  required final String title,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'inter',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.65,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    );
  }
}

class const InspectorPropertyRow({
  super.key,
  required final String label,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'inter',
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class const InspectorSegmentOption<T>({
  required final T value,
  final String? label,
  final IconData? icon,
  final String? tooltip,
});

class const InspectorSegmentedControl<T>({
  super.key,
  required final T value,
  required final List<InspectorSegmentOption<T>> options,
  required final ValueChanged<T> onChanged,
  final bool enabled = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: options.map((option) {
          final selected = option.value == value;
          final foreground = !enabled
              ? colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
              : selected
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant;

          Widget content = Material(
            color: selected
                ? colorScheme.primaryContainer.withValues(alpha: enabled ? 1.0 : 0.45)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(3.5),
            child: InkWell(
              onTap: enabled ? () => onChanged(option.value) : null,
              borderRadius: BorderRadius.circular(3.5),
              hoverColor: selected
                  ? Colors.transparent
                  : colorScheme.onSurface.withValues(alpha: 0.06),
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (option.icon != null) Icon(option.icon, size: 12.5, color: foreground),
                    if (option.icon != null && option.label != null) const SizedBox(width: 4),
                    if (option.label != null)
                      Text(
                        option.label!,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );

          if (option.tooltip != null) {
            content = Tooltip(
              message: option.tooltip!,
              waitDuration: const Duration(milliseconds: 400),
              child: content,
            );
          }

          return Expanded(child: content);
        }).toList(),
      ),
    );
  }
}

class const InspectorActionButton({
  super.key,
  required final IconData icon,
  final String? label,
  final String? tooltip,
  required final VoidCallback? onPressed,
  final bool destructive = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final baseColor = destructive ? colorScheme.error : colorScheme.onSurface;
    final foreground = enabled ? baseColor : colorScheme.onSurface.withValues(alpha: 0.35);

    Widget button = Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(5),
        hoverColor: baseColor.withValues(alpha: 0.08),
        splashColor: baseColor.withValues(alpha: 0.12),
        child: Container(
          height: 28,
          width: label == null ? 28 : null,
          padding: label == null ? null : const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: destructive && enabled
                  ? colorScheme.error.withValues(alpha: 0.35)
                  : colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: label == null
              ? Center(child: Icon(icon, size: 13, color: foreground))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 12.5, color: foreground),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );

    if (tooltip != null) {
      button = Tooltip(
        message: tooltip!,
        waitDuration: const Duration(milliseconds: 400),
        child: button,
      );
    }

    return button;
  }
}

class const InspectorNumberInput({
  super.key,
  required final String fieldKey,
  required final String label,
  final String? unit = 'px',
  final String? placeholder,
  required final double? value,
  final double min = 0.0,
  required final double max,
  final double step = 1.0,
  final bool decimal = false,
  final bool allowEmpty = false,
  required final bool enabled,
  required final void Function(double? value, Object? coalesceKey) onCommit,
}) extends StatelessWidget {
  String _format(double? v) {
    if (v == null) return '';
    if (!decimal) return v.round().toString();
    final rounded = (v * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) return rounded.toStringAsFixed(1);
    return rounded.toString().replaceAll(RegExp(r'0+$'), '');
  }

  double _normalize(double raw) {
    final clamped = raw.clamp(min, max).toDouble();
    return decimal ? (clamped * 100).round() / 100 : clamped.roundToDouble();
  }

  @override
  Widget build(BuildContext context) {
    return InspectorTextInput(
      fieldKey: fieldKey,
      value: _format(value),
      prefix: label,
      suffix: unit,
      placeholder: placeholder,
      enabled: enabled,
      textAlign: TextAlign.right,
      fontFamily: 'jetbrains_mono',
      fontSize: 11,
      placeholderFontSize: 10.5,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]')),
      ],
      onClear: (allowEmpty && value != null && enabled) ? () => onCommit(null, null) : null,
      onNudge: (direction, controller) {
        final delta = direction * step * (HardwareKeyboard.instance.isShiftPressed ? 10 : 1);
        final base = double.tryParse(controller.text.trim()) ?? value ?? min;
        final next = _normalize(base + delta);
        controller.text = _format(next);
        controller.selection = TextSelection.collapsed(offset: controller.text.length);
        if (next != value) onCommit(next, fieldKey);
      },
      onCommit: (text, controller) {
        final trimmed = text.trim();
        if (trimmed.isEmpty) {
          if (allowEmpty) {
            if (value != null) onCommit(null, null);
          } else {
            controller.text = _format(value);
          }
          return;
        }
        final parsed = double.tryParse(trimmed);
        if (parsed == null) {
          controller.text = _format(value);
          return;
        }
        final next = _normalize(parsed);
        controller.text = _format(next);
        if (next != value) onCommit(next, null);
      },
    );
  }
}

class const InspectorTextInput({
  super.key,
  required final String fieldKey,
  required final String value,
  final String? prefix,
  final String? suffix,
  final String? placeholder,
  required final bool enabled,
  final TextAlign textAlign = TextAlign.left,
  final String fontFamily = 'inter',
  final double fontSize = 11.5,
  final double placeholderFontSize = 11.5,
  final TextInputType? keyboardType,
  final List<TextInputFormatter>? inputFormatters,
  final VoidCallback? onClear,
  final void Function(int direction, TextEditingController controller)? onNudge,
  required final void Function(String text, TextEditingController controller) onCommit,
}) extends StatefulWidget {
  @override
  State<InspectorTextInput> createState() => _InspectorTextInputState();
}

class _InspectorTextInputState extends State<InspectorTextInput> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _skipBlurCommit = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _focusNode = FocusNode(
      debugLabel: 'inspector_field',
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;

        if (key == LogicalKeyboardKey.escape) {
          _skipBlurCommit = true;
          _controller.text = widget.value;
          _focusNode.unfocus();
          return KeyEventResult.handled;
        }

        if (widget.onNudge != null &&
            (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown)) {
          widget.onNudge!(key == LogicalKeyboardKey.arrowUp ? 1 : -1, _controller);
          return KeyEventResult.handled;
        }

        return KeyEventResult.ignored;
      },
    )..addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(InspectorTextInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final valueChanged = widget.value != oldWidget.value;
    if (widget.fieldKey != oldWidget.fieldKey ||
        (valueChanged && widget.value != _controller.text) ||
        (!_focusNode.hasFocus && widget.value != _controller.text)) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _skipBlurCommit = false;
      _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    } else {
      if (!_skipBlurCommit && _controller.text != widget.value) {
        widget.onCommit(_controller.text, _controller);
      }
      _skipBlurCommit = false;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final focused = _focusNode.hasFocus;

    return Listener(
      onPointerSignal: widget.onNudge == null
          ? null
          : (event) {
              if (!widget.enabled || !_focusNode.hasFocus || event is! PointerScrollEvent) return;
              final delta = event.scrollDelta.dy != 0 ? event.scrollDelta.dy : event.scrollDelta.dx;
              if (delta == 0) return;
              GestureBinding.instance.pointerSignalResolver.register(event, (_) {
                if (mounted && widget.enabled && _focusNode.hasFocus) {
                  widget.onNudge!(delta < 0 ? 1 : -1, _controller);
                }
              });
            },
      child: TapRegion(
        groupId: _focusNode,
        child: MouseRegion(
          cursor: widget.enabled ? SystemMouseCursors.text : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled
                ? () {
                    if (!_focusNode.hasFocus) _focusNode.requestFocus();
                  }
                : null,
            child: Container(
              height: 26,
              padding: widget.prefix == null ? const EdgeInsets.symmetric(horizontal: 8) : null,
              decoration: BoxDecoration(
                color: focused ? colorScheme.surface : colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: focused
                      ? colorScheme.primary
                      : colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                children: [
                  if (widget.prefix != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 7, right: 5),
                      child: Text(
                        widget.prefix!,
                        style: TextStyle(
                          fontFamily: 'inter',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: widget.enabled ? 0.8 : 0.4,
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      groupId: _focusNode,
                      enabled: widget.enabled,
                      textAlign: widget.textAlign,
                      keyboardType: widget.keyboardType,
                      inputFormatters: widget.inputFormatters,
                      onTapOutside: (_) => _focusNode.unfocus(),
                      onSubmitted: (text) {
                        _skipBlurCommit = true;
                        if (text != widget.value) widget.onCommit(text, _controller);
                        _focusNode.unfocus();
                      },
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
                        fontSize: widget.fontSize,
                        color: widget.enabled
                            ? colorScheme.onSurface
                            : colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                      cursorWidth: 1.2,
                      cursorColor: colorScheme.primary,
                      decoration: InputDecoration(
                        isDense: true,
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: widget.placeholder,
                        hintStyle: TextStyle(
                          fontFamily: 'inter',
                          fontSize: widget.placeholderFontSize,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                  if (widget.suffix != null)
                    Padding(
                      padding: EdgeInsets.only(left: 3, right: widget.onClear != null ? 2 : 7),
                      child: Text(
                        widget.suffix!,
                        style: TextStyle(
                          fontFamily: 'jetbrains_mono',
                          fontSize: 9.5,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                        ),
                      ),
                    )
                  else if (widget.prefix != null && widget.onClear == null)
                    const SizedBox(width: 7),
                  if (widget.onClear != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: widget.placeholder != null
                            ? 'Reset to ${widget.placeholder}'
                            : 'Clear',
                        waitDuration: const Duration(milliseconds: 400),
                        child: InkWell(
                          onTap: () {
                            if (_focusNode.hasFocus) {
                              _skipBlurCommit = true;
                              _focusNode.unfocus();
                            }
                            _controller.clear();
                            widget.onClear!();
                          },
                          borderRadius: BorderRadius.circular(3),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              LucideIcons.x,
                              size: 11,
                              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
