import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Desktop library file. Kept out of `app_database.dart` so the server
/// can compile that file without Flutter.
QueryExecutor openLocalConnection() => driftDatabase(name: 'bookmarks_db');
