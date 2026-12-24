import 'dart:async';
import 'dart:io';

import 'package:bookmarks/core/database/app_database.dart';
import 'package:bookmarks/core/remote_channel.dart';
import 'package:bookmarks/features/bookmarks/data/bookmark_repository.dart';
import 'package:bookmarks/features/bookmarks/domain/bookmark.dart';
import 'package:bookmarks/features/tags/data/tag_repository.dart';
import 'package:bookmarks/server/hosted_library.dart';
import 'package:drift/drift.dart';
// ignore: experimental_member_use -- one build always ships both ends.
import 'package:drift/remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';

class _Browser {
  _Browser(this.db, this.channel);
  final AppDatabase db;
  final StreamChannelController<dynamic> channel;

  Future<void> disconnect() => channel.foreign.sink.close();
}

Bookmark _bookmark(String id, {String? title, int createdAt = 1}) => Bookmark(
      id: id,
      url: 'https://$id.example/',
      title: title ?? id,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  late File file;
  late HostedLibrary library;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hosted_library_test');
    file = File('${dir.path}/nested/bookmarks.sqlite');
    library = await HostedLibrary.open(file);
  });

  tearDown(() async {
    await library.close();
    await dir.delete(recursive: true);
  });

  Future<_Browser> connect() async {
    final channel = StreamChannelController<dynamic>();
    unawaited(library.serve(driftJsonChannel(channel.local)));
    final db = AppDatabase(
      await connectToRemoteAndInitialize(driftJsonChannel(channel.foreign)),
    );
    return _Browser(db, channel);
  }

  test('the existing repositories work over the socket', () async {
    final browser = await connect();
    final bookmarks = BookmarkRepository(browser.db);
    await bookmarks.save(_bookmark('a', title: '日本 "quoted"; title'));
    await TagRepository(browser.db)
        .upsertAndLinkAll(bookmarkId: 'a', tagNames: ['rust', 'lang']);

    final saved = await bookmarks.watchAll().first;
    expect(saved.single.title, '日本 "quoted"; title');
    await bookmarks.delete('a');
    expect(await bookmarks.watchAll().first, isEmpty);
  });

  test('a change in one browser updates the others', () async {
    final first = await connect();
    final second = await connect();
    final seen = StreamIterator(BookmarkRepository(second.db).watchAll());
    addTearDown(seen.cancel);
    await seen.moveNext();
    expect(seen.current, isEmpty);

    await BookmarkRepository(first.db).save(_bookmark('a'));
    await seen.moveNext().timeout(const Duration(seconds: 10));
    expect(seen.current.single.id, 'a');
  });

  test('a disconnect inside a transaction rolls back and blocks nobody',
      () async {
    final leaving = await connect();
    final inTransaction = Completer<void>();
    unawaited(
      leaving.db.transaction(() async {
        await BookmarkRepository(leaving.db).save(_bookmark('lost'));
        inTransaction.complete();
        await Completer<void>().future;
      }).catchError((Object _) {}),
    );
    await inTransaction.future;
    await leaving.disconnect();

    final other = await connect();
    final repo = BookmarkRepository(other.db);
    await repo.save(_bookmark('kept')).timeout(const Duration(seconds: 5));
    expect((await repo.watchAll().first).map((b) => b.id), ['kept']);
  });

  test('clients cannot leave the library or change its schema', () async {
    final db = (await connect()).db;
    final target = '${dir.path}/escape.sqlite';
    for (final sql in [
      "ATTACH DATABASE '$target' AS x",
      "VACUUM INTO '$target'",
      'PRAGMA user_version = 1',
      'DROP TABLE bookmarks',
      "DELETE FROM tags; ATTACH DATABASE '$target' AS x",
    ]) {
      await expectLater(db.customStatement(sql), throwsA(anything));
      await expectLater(db.customUpdate(sql), throwsA(anything));
      await expectLater(db.customSelect(sql).get(), throwsA(anything));
    }
    expect(File(target).existsSync(), isFalse);
  });

  test('the Drive outbox stays empty', () async {
    final db = (await connect()).db;
    await BookmarkRepository(db).save(_bookmark('a'));
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('data survives a restart', () async {
    await BookmarkRepository((await connect()).db).save(_bookmark('a'));
    await library.close();
    library = await HostedLibrary.open(file);
    expect(await library.search('a'), hasLength(1));
  });

  group('search', () {
    setUp(() async {
      final db = (await connect()).db;
      final repo = BookmarkRepository(db);
      await repo.save(_bookmark('old', title: 'Rust café'));
      await repo.save(_bookmark('new', title: 'Not related', createdAt: 2));
      await TagRepository(db)
          .upsertAndLinkAll(bookmarkId: 'old', tagNames: ['systems']);
    });

    Future<List<Object?>> ids(String query, {int limit = 30}) async => [
          for (final row in await library.search(query, limit: limit))
            row['id'],
        ];

    test('matches prefixes, diacritics and tags', () async {
      expect(await ids('rus cafe'), ['old']);
      expect(await ids('syst'), ['old']);
    });

    test('treats FTS5 operators as words', () async {
      expect(await ids('NOT'), ['new']);
      expect(await ids('" OR *'), isEmpty);
    });

    test('lists the newest bookmarks for a blank query', () async {
      expect(await ids('  '), ['new', 'old']);
      expect(await ids('', limit: 1), ['new']);
      expect(await ids('--'), isEmpty);
    });
  });
}
