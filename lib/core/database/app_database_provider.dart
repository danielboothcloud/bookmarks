import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// The open library. Each entry point (`main.dart`, `main_web.dart`)
/// overrides this so widgets can resolve it synchronously.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('AppDatabase must be provided by the entry point');
});
