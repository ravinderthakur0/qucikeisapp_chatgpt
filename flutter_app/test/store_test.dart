import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('overnight reopen recovers an interrupted writer and isolates bad cache rows', () async {
    sqfliteFfiInit();
    final folder = await Directory.systemTemp.createTemp('overnight-test');
    addTearDown(() => folder.delete(recursive: true));
    Future<QuickiesStore> open() => QuickiesStore.open(
        factory: databaseFactoryFfi, filename: '${folder.path}/reader.db');
    final initial = await open();
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await initial.put(Buckets.preferences, StoredDocument('reader', {
      'rssSetup': true, 'country': 'NZ', 'rssPreparing': true,
      'rssInterests': ['World', null, 'unknown', 'World'],
      'rssPreparedAt': yesterday.millisecondsSinceEpoch, 'rssRevision': 'invalid',
      'manualRefreshId': {}, 'locationChecked': 9000000000000000,
    }, yesterday));
    await initial.put(Buckets.bookmarks, StoredDocument('saved', {'title': 'Keep'}, yesterday));
    await initial.putMany(Buckets.articles, [
      for (var i = 0; i < 260; i++) StoredDocument('a$i', {'n': i}, yesterday),
    ]);
    await initial.database.rawUpdate(
        'UPDATE documents SET payload = ? WHERE id = ?', ['{', 'a127']);
    await initial.database.rawInsert('INSERT INTO documents VALUES (?, ?, ?, ?)',
        [Buckets.backgroundWork, 'rss-refresh', 'dead', yesterday.millisecondsSinceEpoch]);
    await expectLater(initial.database.transaction<void>((txn) async {
      await txn.delete('documents', where: 'bucket = ?', whereArgs: [Buckets.bookmarks]);
      throw StateError('interrupted');
    }), throwsStateError);
    await initial.database.close();
    for (var i = 0; i < 3; i++) {
      final reopened = await open();
      final prefs = ReaderSettings(reopened);
      await prefs.load();
      expect(prefs.needsPreparation, isTrue);
      expect(prefs.country, 'NZ');
      expect(prefs.categories, ['My Feed', 'World']);
      expect(prefs.rssRevision, 0);
      expect(prefs.manualRefreshId, isNull);
      expect(prefs.locationFresh, isFalse);
      expect(prefs.feedPreparedAt?.millisecondsSinceEpoch, yesterday.millisecondsSinceEpoch);
      expect((await reopened.read(Buckets.bookmarks)).single.id, 'saved');
      final pages = <List<StoredDocument>>[];
      await reopened.readArticlePages(pages.add);
      expect(pages.first, hasLength(127));
      expect(pages.expand((p) => p).map((r) => r.id).toSet(), hasLength(259));
      expect(await reopened.beginWork('rss-refresh', 'reader', const Duration(minutes: 1)), isTrue);
      await reopened.finishWork('rss-refresh', 'reader');
      prefs.dispose();
      await reopened.database.close();
    }
  });

  test('background close leaves the reader able to save a new country', () async {
    sqfliteFfiInit();
    final folder = await Directory.systemTemp.createTemp('reader-test');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/reader.db';
    final main = await QuickiesStore.open(factory: databaseFactoryFfi, filename: path);
    addTearDown(main.database.close);
    final task = await QuickiesStore.open(factory: databaseFactoryFfi, filename: path, background: true);
    await task.database.close();
    final reader = ReaderSettings(main);
    addTearDown(reader.dispose);
    await reader.saveSetup(const NewsRegion('AU-NSW', 'New South Wales', 'AU'), ['Local'], [], null);
    expect((await main.get(Buckets.preferences, 'reader'))?.payload['country'], 'AU');
  });

  test('replace and trim disposable entries without changing user data', () async {
    sqfliteFfiInit();
    final QuickiesStore store = await QuickiesStore.open(
      factory: databaseFactoryFfi, filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    final DateTime now = DateTime.utc(2026, 12, 16);
    await store.put(Buckets.bookmarks, StoredDocument('a', <String, Object?>{}, now));
    await store.putMany(Buckets.articles, <StoredDocument>[
      StoredDocument('a', <String, Object?>{'title': 'Old'}, now.subtract(const Duration(days: 1))),
      StoredDocument('a', <String, Object?>{'title': 'Updated'}, now),
      StoredDocument('b', <String, Object?>{'title': 'Earlier'}, now.subtract(const Duration(minutes: 1))),
    ]);
    await store.prune(Buckets.articles, maxEntries: 1, before: now.subtract(const Duration(days: 2)));
    expect((await store.read(Buckets.articles)).single.payload['title'], 'Updated');
    expect((await store.read(Buckets.bookmarks)).single.id, 'a');
  });

  test('a background task cannot overlap or release a foreground refresh', () async {
    sqfliteFfiInit();
    final QuickiesStore store = await QuickiesStore.open(factory: databaseFactoryFfi, filename: inMemoryDatabasePath);
    addTearDown(store.database.close);
    const Duration timeout = Duration(minutes: 5);
    expect(await store.beginWork('rss', 'foreground', timeout), isTrue);
    expect(await store.beginWork('rss', 'background', timeout), isFalse);
    await store.finishWork('rss', 'background');
    expect(await store.beginWork('rss', 'background', timeout), isFalse);
    await store.finishWork('rss', 'foreground');
    expect(await store.beginWork('rss', 'background', timeout), isTrue);
  });

  test('canonical links retain editorial parameters and discard tracking', () {
    final Uri first = Uri.parse('https://example.com/story?edition=us&utm_medium=share');
    final Uri second = Uri.parse('https://example.com/story?edition=us');
    expect(articleId(first), articleId(second));
    expect(articleId(first), isNot(articleId(Uri.parse('https://example.com/story?edition=ca'))));
  });
}
