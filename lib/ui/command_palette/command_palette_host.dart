import 'dart:io';

import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/ui/command_palette/command_palette.dart';
import 'package:nordplayer/ui/shared/context_menu/context_menu.dart';

/// Root-level host that listens for `Ctrl+Shift+P` (`Cmd+Shift+P` on macOS) and presents
/// [CommandPalette] above the entire application.
class const CommandPaletteHost({super.key, required final Widget child}) extends StatefulWidget {
  @override
  State<CommandPaletteHost> createState() => _CommandPaletteHostState();
}

class _CommandPaletteHostState extends State<CommandPaletteHost> {
  bool _isOpen = false;
  FocusNode? _previousFocus;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_isOpen)
          Overlay.wrap(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 68, 24, 24),
                    child: CommandPalette(onClose: _close),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyP) return false;

    final keyboard = HardwareKeyboard.instance;
    final isPrimaryModifier = Platform.isMacOS
        ? keyboard.isMetaPressed && !keyboard.isControlPressed
        : keyboard.isControlPressed && !keyboard.isMetaPressed;
    if (!isPrimaryModifier || !keyboard.isShiftPressed || keyboard.isAltPressed) {
      return false;
    }

    if (_isOpen) {
      _close();
    } else {
      _open();
    }
    return true;
  }

  void _open() {
    if (_isOpen) return;
    dismissContextMenu(restoreFocus: false);
    _previousFocus = FocusManager.instance.primaryFocus;
    setState(() => _isOpen = true);
  }

  void _close() {
    if (!_isOpen) return;
    final previous = _previousFocus;
    _previousFocus = null;
    if (previous != null && previous.canRequestFocus && previous.context != null) {
      previous.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() => _isOpen = false);
  }
}
