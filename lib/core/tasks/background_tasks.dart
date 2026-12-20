import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lifecycle status of a [BackgroundTask].
enum BackgroundTaskStatus { running, completed, failed }

/// Immutable snapshot of a background operation surfaced in the title bar tasks panel.
@immutable
final class const BackgroundTask({
  required final String id,
  required final String name,
  final int processed = 0,
  final int total = 0,
  final String message = '',
  final bool isIndeterminate = false,
  final BackgroundTaskStatus status = BackgroundTaskStatus.running,
}) {
  /// Completion ratio in `[0.0, 1.0]`, or `null` when indeterminate or not running.
  double? get progress => (status == BackgroundTaskStatus.running && !isIndeterminate && total > 0)
      ? (processed / total).clamp(0.0, 1.0)
      : null;

  BackgroundTask copyWith({
    int? processed,
    int? total,
    String? message,
    bool? isIndeterminate,
    BackgroundTaskStatus? status,
  }) {
    return BackgroundTask(
      id: id,
      name: name,
      processed: processed ?? this.processed,
      total: total ?? this.total,
      message: message ?? this.message,
      isIndeterminate: isIndeterminate ?? this.isIndeterminate,
      status: status ?? this.status,
    );
  }
}

/// Reactive list of active, recently completed, and failed background tasks.
final NotifierProvider<BackgroundTasksNotifier, List<BackgroundTask>> backgroundTasksProvider =
    NotifierProvider<BackgroundTasksNotifier, List<BackgroundTask>>(BackgroundTasksNotifier.new);

/// Tracks running, completed, and failed background tasks and auto-clears completed entries.
final class BackgroundTasksNotifier({final Duration _cleanupDelay = const Duration(seconds: 5)})
    extends Notifier<List<BackgroundTask>> {
  Timer? _cleanupTimer;

  @override
  List<BackgroundTask> build() {
    ref.onDispose(() => _cleanupTimer?.cancel());
    return const [];
  }

  /// Registers a running task with [id], replacing any existing entry with the same ID.
  void startTask({
    required String id,
    required String name,
    String message = '',
    int total = 0,
    bool isIndeterminate = false,
  }) {
    _cleanupTimer?.cancel();
    state = [
      BackgroundTask(
        id: id,
        name: name,
        message: message,
        total: total,
        isIndeterminate: isIndeterminate,
      ),
      for (final task in state)
        if (task.id != id) task,
    ];
  }

  /// Updates progress counters or status text for task [id].
  void updateProgress(
    String id, {
    int? processed,
    int? total,
    String? message,
    bool? isIndeterminate,
  }) {
    state = [
      for (final task in state)
        if (task.id == id)
          task.copyWith(
            processed: processed,
            total: total,
            message: message,
            isIndeterminate: isIndeterminate,
          )
        else
          task,
    ];
  }

  /// Marks task [id] as completed and schedules auto-cleanup once no tasks remain running.
  void completeTask(String id, {String message = 'Completed'}) {
    state = [
      for (final task in state)
        if (task.id == id)
          task.copyWith(
            status: BackgroundTaskStatus.completed,
            message: message,
            processed: task.total > 0 ? task.total : task.processed,
            isIndeterminate: false,
          )
        else
          task,
    ];
    _scheduleCleanupIfIdle();
  }

  /// Marks task [id] as failed, keeping it visible until dismissed.
  void failTask(String id, String error) {
    state = [
      for (final task in state)
        if (task.id == id)
          task.copyWith(status: BackgroundTaskStatus.failed, message: error, isIndeterminate: false)
        else
          task,
    ];
    _scheduleCleanupIfIdle();
  }

  /// Removes task [id] immediately.
  void dismissTask(String id) {
    state = [
      for (final task in state)
        if (task.id != id) task,
    ];
    _scheduleCleanupIfIdle();
  }

  /// Removes all completed tasks, leaving running and failed entries intact.
  void clearCompleted() {
    _cleanupTimer?.cancel();
    state = [
      for (final task in state)
        if (task.status != BackgroundTaskStatus.completed) task,
    ];
  }

  void _scheduleCleanupIfIdle() {
    _cleanupTimer?.cancel();
    final hasRunning = state.any((task) => task.status == BackgroundTaskStatus.running);
    final hasCompleted = state.any((task) => task.status == BackgroundTaskStatus.completed);
    if (!hasRunning && hasCompleted) {
      _cleanupTimer = Timer(_cleanupDelay, clearCompleted);
    }
  }
}
