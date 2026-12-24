import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
// ignore: experimental_member_use -- one build always ships both ends.
import 'package:drift/remote.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;
import 'package:stream_channel/stream_channel.dart';

import '../core/database/app_database.dart';
import '../features/search/domain/search_tokenizer.dart';
import 'sql_guard.dart';

/// The server-side library: one SQLite file shared by every browser.
///
/// Each browser gets its own SQLite connection. A single shared
/// [DriftServer] would block every client if one disconnected inside a
/// transaction; closing a private connection rolls that work back instead.
class HostedLibrary {
  HostedLibrary._(this._file, this._db);

  final File _file;
  final AppDatabase _db;
  final Set<DriftServer> _clients = {};

  /// Opens [file], creating and migrating it when needed.
  static Future<HostedLibrary> open(File file) async {
    await file.parent.create(recursive: true);
    final db = AppDatabase(
      NativeDatabase.createInBackground(file, setup: _configure),
    );
    await _disableDriveOutbox(db);
    return HostedLibrary._(file, db);
  }

  static void _configure(CommonDatabase db) {
    db
      ..execute('PRAGMA busy_timeout = 5000')
      ..execute('PRAGMA journal_mode = WAL');
  }

  /// Nothing drains `sync_queue` without Drive sync, so it would grow forever.
  static Future<void> _disableDriveOutbox(AppDatabase db) async {
    final triggers = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'trigger' "
          "AND sql LIKE '%INSERT INTO sync_queue%'",
        )
        .get();
    for (final row in triggers) {
      await db.customStatement('DROP TRIGGER "${row.read<String>('name')}"');
    }
    await db.delete(db.syncQueue).go();
  }

  /// Serves one browser until [channel] closes.
  Future<void> serve(StreamChannel<Object?> channel) async {
    final client = DriftServer(
      NativeDatabase.createInBackground(
        _file,
        setup: _configure,
        // Only the server migrates; clients must match its schema version.
        enableMigrations: false,
      ).interceptWith(SqlGuard(schemaVersion: _db.schemaVersion)),
    );
    client.tableUpdateNotifications.listen((update) {
      for (final other in _clients) {
        if (other != client) other.dispatchTableUpdateNotification(update);
      }
    });
    _clients.add(client);
    try {
      await client.serve(channel);
    } finally {
      _clients.remove(client);
      await client.shutdown();
    }
  }

  /// Best matches for [query], or the newest bookmarks when it is blank.
  ///
  /// NOTE: `alfred/src/bookmarks.js` runs the same query on the desktop
  /// library. Change both together.
  Future<List<Map<String, Object?>>> search(
    String query, {
    int limit = 30,
  }) async {
    // Quoted so that words such as NOT and OR are not FTS5 operators.
    final match = searchTokens(query).map((t) => '"$t"*').join(' ');
    if (match.isEmpty && query.trim().isNotEmpty) return const [];
    final searching = match.isNotEmpty;
    final rows = await _db.customSelect(
      'SELECT b.id, b.title, b.url, f.name AS folder, '
      "(SELECT group_concat(t.name, ', ') FROM bookmark_tags bt "
      'JOIN tags t ON t.id = bt.tag_id WHERE bt.bookmark_id = b.id) AS tags '
      'FROM bookmarks b '
      '${searching ? 'JOIN bookmarks_fts ON bookmarks_fts.rowid = b.rowid ' : ''}'
      'LEFT JOIN folders f ON f.id = b.folder_id '
      '${searching ? 'WHERE bookmarks_fts MATCH ? ' : ''}'
      'ORDER BY ${searching ? 'bm25(bookmarks_fts), ' : ''}b.created_at DESC '
      'LIMIT ?',
      variables: [
        if (searching) Variable<String>(match),
        Variable<int>(limit),
      ],
    ).get();
    return [for (final row in rows) row.data];
  }

  Future<void> close() async {
    await Future.wait([for (final c in _clients.toList()) c.shutdown()]);
    await _db.close();
  }
}
