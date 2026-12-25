import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/database/app_database.dart';

export 'app_database.dart';
export 'database_models.dart';
export 'database_schema.dart';

/// Provides the initialized [AppDatabase] instance (overridden in `main.dart`).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('appDatabaseProvider must be initialized in main.dart');
});
