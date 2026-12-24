import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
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
