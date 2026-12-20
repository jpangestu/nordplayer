import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';

void main() {
  test('tracks lifecycle, computes progress, replaces duplicate ids, and auto-clears', () async {
    final container = ProviderContainer(
      overrides: [
        backgroundTasksProvider.overrideWith(
          () => BackgroundTasksNotifier(cleanupDelay: const Duration(milliseconds: 25)),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(backgroundTasksProvider.notifier);
    expect(container.read(backgroundTasksProvider), isEmpty);

    notifier.startTask(id: 'scan', name: 'Scanning Library', isIndeterminate: true);
    expect(container.read(backgroundTasksProvider).single.progress, isNull);

    notifier.updateProgress(
      'scan',
      processed: 2,
      total: 8,
      isIndeterminate: false,
      message: '2 / 8',
    );
    final active = container.read(backgroundTasksProvider).single;
    expect(active.progress, 0.25);
    expect(active.message, '2 / 8');

    // Starting the same ID replaces the previous entry without duplicating it.
    notifier.startTask(id: 'scan', name: 'Scanning Again', total: 4);
    expect(container.read(backgroundTasksProvider), hasLength(1));
    expect(container.read(backgroundTasksProvider).single.name, 'Scanning Again');

    notifier.completeTask('scan', message: '4 added');
    final completed = container.read(backgroundTasksProvider).single;
    expect(completed.status, BackgroundTaskStatus.completed);
    expect(completed.processed, 4);
    expect(completed.progress, isNull);

    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(container.read(backgroundTasksProvider), isEmpty);
  });

  test('defers cleanup while another task runs and keeps failed tasks until dismissed', () async {
    final container = ProviderContainer(
      overrides: [
        backgroundTasksProvider.overrideWith(
          () => BackgroundTasksNotifier(cleanupDelay: const Duration(milliseconds: 25)),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(backgroundTasksProvider.notifier);
    notifier.startTask(id: 'a', name: 'Task A');
    notifier.startTask(id: 'b', name: 'Task B');
    notifier.completeTask('a');

    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(container.read(backgroundTasksProvider).map((t) => t.id), ['b', 'a']);

    notifier.failTask('b', 'Disk error');
    await Future<void>.delayed(const Duration(milliseconds: 60));

    final remaining = container.read(backgroundTasksProvider);
    expect(remaining, hasLength(1));
    expect(remaining.single.id, 'b');
    expect(remaining.single.status, BackgroundTaskStatus.failed);
    expect(remaining.single.message, 'Disk error');

    notifier.dismissTask('b');
    expect(container.read(backgroundTasksProvider), isEmpty);
  });
}
