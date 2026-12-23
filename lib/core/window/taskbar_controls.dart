import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/audio/audio.dart';

/// Platform channel bridging native Windows Taskbar Thumbnail Toolbar buttons (`ITaskbarList3`)
/// with [PlaybackController].
const String taskbarControlsChannelName = 'nordplayer/taskbar_controls';

/// Riverpod provider managing the Windows taskbar hover playback controls lifecycle.
final Provider<WindowsTaskbarControls> windowsTaskbarControlsProvider =
    Provider<WindowsTaskbarControls>((ref) {
      final controls = WindowsTaskbarControls(controller: ref.watch(playbackControllerProvider));
      ref.onDispose(controls.dispose);
      return controls;
    });

typedef _TaskbarStateSnapshot = ({bool hasTrack, bool isPlaying, bool canPrevious, bool canNext});

/// Synchronizes Windows taskbar thumbnail toolbar buttons (Previous, Play/Pause, Next) with
/// [PlaybackController].
final class WindowsTaskbarControls({
  required final PlaybackController controller,
  MethodChannel? channel,
}) {
  final MethodChannel _channel = channel ?? const MethodChannel(taskbarControlsChannelName);

  bool _started = false;
  bool _disposed = false;
  _TaskbarStateSnapshot? _lastState;

  /// Registers listeners and channel callbacks and pushes the initial playback state. Idempotent.
  void start() {
    if (_started || _disposed) return;
    _started = true;

    _channel.setMethodCallHandler(_handleMethodCall);
    controller.currentTrack.addListener(_syncState);
    controller.isPlaying.addListener(_syncState);
    controller.queue.addListener(_syncState);
    controller.repeatMode.addListener(_syncState);

    _syncState();
  }

  /// Detaches listeners and unregisters channel callbacks. Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    if (!_started) return;
    controller.currentTrack.removeListener(_syncState);
    controller.isPlaying.removeListener(_syncState);
    controller.queue.removeListener(_syncState);
    controller.repeatMode.removeListener(_syncState);
    _channel.setMethodCallHandler(null);
  }

  Future<Object?> _handleMethodCall(MethodCall call) async {
    if (_disposed || call.method != 'onAction') return null;

    switch (call.arguments) {
      case 'previous':
        unawaited(controller.skipPrevious());
      case 'playPause':
        unawaited(controller.togglePlayPause());
      case 'next':
        unawaited(controller.skipNext());
    }
    return null;
  }

  void _syncState() {
    if (_disposed) return;

    final hasTrack = controller.currentTrack.value != null;
    final isPlaying = hasTrack && controller.isPlaying.value;
    final queue = controller.queue.value;
    final repeatMode = controller.repeatMode.value;
    final canPrevious = hasTrack;
    final canNext =
        hasTrack && (queue.currentIndex < queue.length - 1 || repeatMode == PlaybackRepeatMode.all);

    final next = (
      hasTrack: hasTrack,
      isPlaying: isPlaying,
      canPrevious: canPrevious,
      canNext: canNext,
    );
    if (next == _lastState) return;
    _lastState = next;

    unawaited(_pushState(next));
  }

  Future<void> _pushState(_TaskbarStateSnapshot state) async {
    try {
      await _channel.invokeMethod<void>('updateState', <String, bool>{
        'hasTrack': state.hasTrack,
        'isPlaying': state.isPlaying,
        'canPrevious': state.canPrevious,
        'canNext': state.canNext,
      });
      // Don't throw error
    } on MissingPluginException {
      // No native handler registered (e.g. non-Windows, tests, or during shutdown).
    } on PlatformException {
      // Native call returned an error; safe to skip so taskbar updates never disrupt playback.
    }
  }
}
