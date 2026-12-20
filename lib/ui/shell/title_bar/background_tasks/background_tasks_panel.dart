import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/tasks/background_tasks.dart';
import 'package:nordplayer/ui/shared/popover.dart';

/// Popover panel displaying active, recently completed, and failed background tasks.
class const BackgroundTasksPanel({super.key, required final PopoverController controller})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tasks = ref.watch(backgroundTasksProvider);

    if (tasks.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (controller.isShowing) controller.hide();
      });
      return const SizedBox.shrink();
    }

    return Container(
      width: 300,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'BACKGROUND TASKS',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < tasks.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _BackgroundTaskItem(task: tasks[i]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class const _BackgroundTaskItem({required final BackgroundTask task}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final isRunning = task.status == BackgroundTaskStatus.running;
    final isFailed = task.status == BackgroundTaskStatus.failed;
    final progress = task.progress;

    final statusIcon = switch (task.status) {
      BackgroundTaskStatus.running => SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.8, color: colorScheme.primary),
      ),
      BackgroundTaskStatus.completed => Icon(
        LucideIcons.check,
        size: 13,
        color: colorScheme.primary,
      ),
      BackgroundTaskStatus.failed => Icon(
        LucideIcons.circleAlert,
        size: 13,
        color: colorScheme.error,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            statusIcon,
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                task.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'inter',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            if (isRunning && progress != null)
              Text(
                '${(progress * 100).round()}%',
                style: TextStyle(
                  fontFamily: 'jetbrains_mono',
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            else if (!isRunning)
              IconButton(
                visualDensity: .compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                iconSize: 13,
                onPressed: () => ref.read(backgroundTasksProvider.notifier).dismissTask(task.id),
                icon: Icon(LucideIcons.x, color: colorScheme.onSurfaceVariant),
              ),
          ],
        ),
        if (task.message.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            task.message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'jetbrains_mono',
              fontSize: 11,
              color: isFailed ? colorScheme.error : colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (isRunning) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(value: progress, minHeight: 3),
          ),
        ],
      ],
    );
  }
}
