import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'app_commands.dart';
export 'command_models.dart';
export 'command_search.dart';

/// Tracks most recently executed root command IDs (most recent first).
final commandHistoryProvider = NotifierProvider<CommandHistoryNotifier, List<String>>(
  CommandHistoryNotifier.new,
);

class CommandHistoryNotifier extends Notifier<List<String>> {
  static const int _maxHistory = 20;

  @override
  List<String> build() => const [];

  void record(String commandId) {
    state = [
      commandId,
      for (final id in state)
        if (id != commandId) id,
    ].take(_maxHistory).toList(growable: false);
  }
}
