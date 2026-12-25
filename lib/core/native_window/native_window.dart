import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/native_window/native_window_controller.dart';
import 'package:nordplayer/core/native_window/taskbar_controls.dart';

export 'native_window_controller.dart';
export 'native_window_widgets.dart';
export 'taskbar_controls.dart';

/// Provider for the [NativeWindow] singleton instance.
final nativeWindowProvider = Provider((ref) => NativeWindow.instance);

/// Reactive provider for the window's maximized state.
final isWindowMaximizedProvider = Provider((ref) {
  final nativeWindow = ref.watch(nativeWindowProvider);
  void listener() => ref.invalidateSelf();
  nativeWindow.addListener(listener);
  ref.onDispose(() => nativeWindow.removeListener(listener));
  return nativeWindow.isMaximized;
});

/// Reactive provider for the window's focused state.
final isWindowFocusedProvider = Provider((ref) {
  final nativeWindow = ref.watch(nativeWindowProvider);
  void listener() => ref.invalidateSelf();
  nativeWindow.addListener(listener);
  ref.onDispose(() => nativeWindow.removeListener(listener));
  return nativeWindow.isFocused;
});

/// Riverpod provider managing the Windows taskbar hover playback controls lifecycle.
final windowsTaskbarControlsProvider = Provider((ref) {
  final controls = WindowsTaskbarControls(controller: ref.watch(playbackControllerProvider));
  ref.onDispose(controls.dispose);
  return controls;
});
