import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/core/config/app_config.dart';
import 'package:nordplayer/core/config/layout_config.dart';
import 'package:typed_config/typed_config.dart';

export 'app_config.dart';
export 'layout_config.dart';

/// Provides the root [AppConfig] instance (overridden in `main.dart`).
final appConfigProvider = Provider<AppConfig>((ref) {
  throw UnimplementedError('appConfigProvider must be initialized in main.dart');
});

/// Provides the root [LayoutConfig] instance (overridden in `main.dart`).
final layoutConfigProvider = Provider<LayoutConfig>((ref) {
  throw UnimplementedError('layoutConfigProvider must be initialized in main.dart');
});

final _entryProviderCache = Expando<Object>();

/// Extension to add a reactive [provider] getter to [ConfigEntry].
extension ConfigEntryRiverpodX<T> on ConfigEntry<T> {
  Provider<T> get provider {
    final cached = _entryProviderCache[this];
    if (cached != null) return cached as Provider<T>;

    final created = Provider<T>((ref) {
      final sub = changes.listen((_) => ref.invalidateSelf());
      ref.onDispose(sub.cancel);
      return value;
    });
    _entryProviderCache[this] = created;
    return created;
  }
}
