import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/core/data/legacy_import.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _LegacyPlatform extends MethodChannelPlatformServices {
  const _LegacyPlatform();

  @override
  Future<Map<String, Object?>> legacySnapshot() async => <String, Object?>{
    'bookmarks': <Object?>[
      <String, Object?>{
        'originalUrl': 'https://example.com/story?utm_source=reader',
        'title': 'A saved story',
        'savedAtMs': 1700000000000,
      },
    ],
    'preferences': <String, Object?>{
      'local_region': 'NS',
      'additional_news_regions': <String>['NS', 'ON', 'QC'],
      'feed_category_order': 'Local:QC|Canada|Local:ON',
      'feed_category_hidden': <String>['Local:ON'],
      'manual_radio_stations': 'malformed optional data',
    },
    'spokenFavorites': <String, Object?>{
      'items': '[{"title":"Saved podcast","feed":"https://example.com/episodes.xml"}]',
    },
  };
}

void main() {
  test('legacy import keeps bookmarks, regional settings and podcast favorites on repeat starts', () async {
    sqfliteFfiInit();
    final QuickiesStore store = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    final LegacyImport importer = LegacyImport(store, const _LegacyPlatform());
    expect(await importer.copyExistingData(), 1);
    expect(await importer.copyExistingData(), 0);
    expect(
      (await store.read(Buckets.bookmarks)).single.payload['headline'],
      'A saved story',
    );
    expect(
      (await store.read(Buckets.showFavorites)).single.payload['title'],
      'Saved podcast',
    );

    final ReaderSettings preferences = ReaderSettings(store);
    addTearDown(preferences.dispose);
    await preferences.load();
    expect(preferences.region, 'NS');
    expect(preferences.additionalRegions, <String>['ON', 'QC']);
    expect(preferences.categories.take(4), <String>[
      'My Feed',
      'Local',
      'Local:QC',
      'National',
    ]);
    expect(preferences.categories, isNot(contains('Local:ON')));
    await preferences.removeRegion('QC');
    expect(preferences.region, 'NS');
    expect(preferences.categories, isNot(contains('Local:QC')));
  });
}
