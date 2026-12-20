import 'package:material_ui/material_ui.dart';
import 'package:quickies/features/news/data/published_reader.dart';
import 'package:quickies/features/news/data/rss_decoder.dart';
import 'package:quickies/features/news/presentation/news_controller.dart';
import 'package:quickies/features/settings/presentation/rss_setup.dart';
import 'package:quickies/core/platform/platform_services.dart';

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/data/feed_scan_checkpoint.dart';
import 'package:quickies/features/news/data/news_repository.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  for (final permitted in [true, false]) {
    testWidgets('compact setup location granted = $permitted', (tester) async {
      tester.view.physicalSize = const Size(360, 660);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _Store();
      final prefs = ReaderSettings(store);
      final net = BoundedHttp(MockClient((_) async => http.Response('', 404)));
      final sources = NewsSources(net, rootBundle, store);
      await tester.pumpWidget(
        MaterialApp(
          home: RssSetup(
            settings: prefs,
            regions: const [
              NewsRegion('NS', 'Nova Scotia', 'CA'),
              NewsRegion('ON', 'Ontario', 'CA'),
            ],
            platform: _Platform(permitted),
            sources: sources,
          ),
        ),
      );
      await tester.tap(find.text('Canada'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detect location'));
      await tester.pumpAndSettle();
      if (!permitted) {
        await tester.enterText(find.byType(TextField), 'nova');
        await tester.pumpAndSettle();
        expect(find.text('Ontario'), findsNothing);
        await tester.tap(find.text('Nova Scotia'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('16 selected'), findsOneWidget);
      await tester.tap(find.text('World'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Halifax'),
        find.byType(ListView),
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      expect(find.text('Halifax'), findsOneWidget);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(prefs.setupComplete, isTrue);
      expect(prefs.categories.contains('World'), isFalse);
      expect(prefs.cities, permitted ? ['Halifax'] : []);
    });
  }
  test('all six countries filter local and World before requests', () async {
    final store = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    final regions = await NewsRegion.all(rootBundle);
    final client = MockClient((request) async => http.Response('', 404));
    addTearDown(client.close);
    final sources = NewsSources(BoundedHttp(client), rootBundle, store);
    int primary = 0, low = 0;
    for (final country in rssCountries.keys) {
      final rows = await sources.priorityRows(country);
      primary += rows.where((r) => r['low'] == false).length;
      low += rows.where((r) => r['low'] == true).length;
      for (final r in rows.where((r) => r['category'] == 'Local')) {
        expect(
          regions.any(
            (p) =>
                p.country == country &&
                NewsSources.matchesProvince(r, p.code, p.label),
          ),
          isTrue,
          reason: r.toString(),
        );
      }
      final selected = NewsSelection(
        country: country,
        categories: ['My Feed', 'World'],
      );
      final feeds = await sources.selected(selected, 'My Feed', force: false);
      expect(
        feeds.every((f) => f.region == country && f.category == 'World'),
        isTrue,
      );
      expect(
        selected.includes('My Feed', 'World', country == 'CA' ? 'US' : 'CA'),
        isFalse,
      );
    }
    expect([primary, low], [774, 467]);
    for (final cities in [
      <String>[],
      ['Halifax'],
    ]) {
      final local = NewsSelection(
        region: 'NS',
        province: 'Nova Scotia',
        cities: cities,
        categories: const ['My Feed', 'Local'],
      );
      final feeds = await sources.selected(local, 'Local', force: false);
      expect(feeds.length, cities.isEmpty ? 3 : 5);
      expect(
        feeds.every(
          (s) =>
              s.region == 'NS' && (s.city == null || cities.contains(s.city)),
        ),
        isTrue,
      );
      expect(local.includes('My Feed', 'Local', 'ON'), isFalse);
    }
  });
  test('primary order, retry, image counts, cache survival and isolation', () async {
    final QuickiesStore store = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFFB80000), ui.BlendMode.src);
    final ui.Picture drawing = recorder.endRecording();
    final ui.Image image = await drawing.toImage(128, 96);
    final Uint8List png = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    drawing.dispose();
    final hits = <String>[];
    final url = 'https://news.example.org/';
    bool offline = false;
    final client = MockClient((r) async {
      if (r.url.path == '/image.png') {
        return http.Response.bytes(
          png,
          206,
          headers: {'content-type': 'image/png'},
        );
      }
      final path = r.url.path.substring(1);
      hits.add(path);
      if (path == 'limited') {
        return http.Response('', 429, headers: {'retry-after': '180'});
      }
      if (offline || path == 'a' && hits.length == 1) {
        return http.Response('', 503);
      }
      if (path == 'low') return http.Response('blocked', 403);
      return http.Response(
        '<rss><channel><item><title>Test</title><link>$url$path/read</link><pubDate>${DateTime.now().toUtc().toIso8601String()}</pubDate><enclosure url="${url}image.png" type="image/png"/></item><item><title>Missing</title><link>${url}blank</link></item></channel></rss>',
        200,
      );
    });
    addTearDown(client.close);
    await store.put(
      Buckets.providerCache,
      StoredDocument('published-news:rss-CA', {
        'sources': [
          for (final name in ['low', 'c', 'a', 'b', 'off', 'other', 'city'])
            {
              'grade': ['a', 'b', 'c'].contains(name)
                  ? name.toUpperCase()
                  : 'A',
              'publisher': name,
              'url': '$url$name',
              'country': name == 'other' ? 'US' : 'CA',
              'category': name == 'off'
                  ? 'Sports'
                  : name == 'city'
                  ? 'Local'
                  : 'National',
              'province': name == 'city' ? 'Nova Scotia' : '',
              'city': name == 'city' ? 'Halifax' : '',
              'low': name == 'low',
            },
        ],
      }, DateTime.now()),
    );
    final net = BoundedHttp(client);
    final repo = NewsRepository(
      store,
      net,
      NewsSources(net, rootBundle, store),
    );
    const plan = NewsSelection(
      region: 'NS',
      province: 'Nova Scotia',
      categories: ['My Feed', 'National', 'Local'],
    );
    final received = <NewsArticle>[];
    await repo.refresh(plan, onArticles: received.addAll);
    expect(hits, ['a', 'b', 'c', 'low', 'a']);
    expect(received.map((r) => r.category), everyElement('National'));
    expect(received.length, 3);
    final reports = (await store.read('rss-outbox'))
        .expand(
          (d) =>
              (d.payload['events'] as List).whereType<Map<String, Object?>>(),
        )
        .toList();
    expect(reports.length, 5);
    expect(reports.where((e) => e['imageRejected'] == 1).length, 3);
    final checkpoint = FeedScanCheckpoint(store, 19);
    await checkpoint.save('CA:null:National:${url}a', 1, done: true);
    await checkpoint.save('CA:null:National:${url}b', 3, done: false, reason: 'interrupted');
    await checkpoint.save('CA:null:National:${url}low', 1, done: true, reason: 'blocked');
    final beforeResume = hits.length;
    final reopened = NewsRepository(store, net, NewsSources(net, rootBundle, store));
    await reopened.refresh(plan, force: false, preparationRevision: 19);
    expect(hits.length, beforeResume);
    final receipts = await checkpoint.load();
    expect(receipts['CA:null:National:${url}c']?.done, isTrue);
    expect(receipts['CA:null:National:${url}b']?.attempts, 3);
    expect(await repo.cached(), hasLength(3));

    offline = true;
    await store.delete(Buckets.providerCache, 'published-news:rss-CA');
    await store.put(
      Buckets.providerCache,
      StoredDocument('published-news:rss-CA', {
        'sources': [
          {
            'grade': 'A',
            'publisher': 'offline',
            'url': '${url}offline',
            'country': 'CA',
            'category': 'National',
            'province': '',
            'city': '',
            'low': false,
          },
        ],
      }, DateTime.now()),
    );
    await repo.refresh(plan);
    expect(hits.where((v) => v == 'offline').length, 3);
    expect(await repo.cached(), hasLength(3));
    final reader = NewsController(repo, PublishedReader(net, store));
    addTearDown(reader.dispose);
    await reader.load();
    reader.configure(plan, 'Nova Scotia', {});
    expect(reader.section('National'), isNotEmpty);
    reader.configure(
      const NewsSelection(country: 'US', categories: ['My Feed', 'National']),
      'Maine',
      {},
    );
    expect(reader.section('My Feed'), isEmpty);
    expect(reader.state.value, isEmpty);
    reader.configure(
      const NewsSelection(categories: ['My Feed', 'Tech']),
      null,
      {},
    );
    expect(reader.section('My Feed'), isEmpty);
    expect(reader.state.value, isEmpty);
    expect(cleanFeedText('Hello &amp;amp; <b>news</b>'), 'Hello & news');
    final before = hits.length;
    await repo.refresh(const NewsSelection(categories: ['My Feed']));
    await repo.refresh(plan, checkSelection: () async => false);
    expect(hits.length, before);

    await store.put(
      Buckets.providerCache,
      StoredDocument('published-news:rss-CA', {
        'sources': [
          for (final path in ['limited', 'deferred'])
            {
              'grade': path == 'limited' ? 'A' : 'B',
              'publisher': path,
              'url': '$url$path',
              'country': 'CA',
              'category': 'National',
              'city': '',
              'province': '',
              'low': false,
            },
        ],
      }, DateTime.now()),
    );
    await repo.refresh(plan);
    await repo.refresh(plan);
    expect(hits.sublist(before), ['limited']);
    final settings = ReaderSettings(store);
    await settings.saveSetup(
      const NewsRegion('NS', 'Nova Scotia', 'CA'),
      ['National', 'Local'],
      ['Halifax'],
      null,
    );
    final restored = ReaderSettings(store);
    await restored.load();
    expect(restored.categories, ['My Feed', 'National', 'Local']);
    expect(restored.cities, ['Halifax']);
    await restored.saveSetup(
      const NewsRegion('US-ME', 'Maine', 'US'),
      [],
      [],
      null,
    );
    expect(restored.categories, ['My Feed']);
    expect(restored.cities, isEmpty);
  });
}

class _Platform extends Fake implements PlatformServices {
  _Platform(this.allowed);
  final bool allowed;
  @override
  Future<LocationReading?> foregroundLocation({
    bool requestPermission = true,
  }) async => allowed
      ? const LocationReading(
          latitude: 45,
          longitude: -63,
          country: 'CA',
          region: 'Nova Scotia',
          city: 'Halifax',
        )
      : null;
}

class _Store extends Fake implements DocumentStore {
  @override
  Future<void> put(String bucket, StoredDocument document) async {}
  @override
  Future<StoredDocument?> get(String bucket, String id) async =>
      StoredDocument(id, {
        'sources': [
          {
            'grade': 'A',
            'publisher': 'Local',
            'url': 'https://news.example.org/local',
            'country': 'CA',
            'category': 'Local',
            'province': 'Nova Scotia',
            'city': 'Halifax',
            'low': false,
          },
        ],
      }, DateTime.now());
}
