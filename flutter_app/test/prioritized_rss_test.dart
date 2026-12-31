import 'source_fixtures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/features/news/data/published_reader.dart';
import 'package:quickies/features/news/data/rss_decoder.dart';
import 'package:quickies/features/news/presentation/news_controller.dart';
import 'package:quickies/features/settings/presentation/rss_setup.dart';
import 'package:quickies/features/settings/data/experience_preparation.dart';
import 'package:quickies/core/platform/platform_services.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/data/news_repository.dart';
import 'package:quickies/features/news/data/feed_scan_checkpoint.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  testWidgets('out-of-country detection leaves manual region selection available', (tester) async {
    final store = _Store();
    final prefs = ReaderSettings(store);
    final client = MockClient((_) async => http.Response('', 503));
    addTearDown(client.close);
    await tester.pumpWidget(MaterialApp(home: RssSetup(
      settings: prefs,
      regions: const [NewsRegion('AU-NSW', 'New South Wales', 'AU')],
      platform: _Platform(true),
      sources: _PendingCountry(DirectoryHttp(client), rootBundle, store, Future.value([])),
    )));
    await tester.ensureVisible(find.text('Australia'));
    await tester.tap(find.text('Australia'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detect location'));
    await tester.pumpAndSettle();
    expect(find.text('Your current location is outside the selected country. Please choose your region manually.'), findsOneWidget);
    expect(find.text('Detecting location…'), findsNothing);
    await tester.tap(find.text('New South Wales'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('No catalogue available. Add a custom feed on the next screen.'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('News Sources'), findsOneWidget);
    await tester.tap(find.text('Continue without news'));
    await tester.pumpAndSettle();
    expect(prefs.country, 'AU');
    expect(prefs.region, 'AU-NSW');
  });

  for (final permitted in [true, false]) {
    testWidgets('compact setup location granted = $permitted', (tester) async {
      tester.view.physicalSize = const Size(360, 660);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _Store();
      final prefs = ReaderSettings(store);
      final pending=Completer<http.Response>();
      final client=MockClient((req)async=>http.Response('',404));
      addTearDown(client.close);
      final net = DirectoryHttp(client,index:pending.future);
      final sources=NewsSources(net,rootBundle,store);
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
      final halifax = find.widgetWithText(FilterChip, 'Halifax');
      expect(halifax, findsNothing);
      pending.complete(directoryResponse(Uri.parse('https://example.org/publishers.json'),world:true));
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(halifax).selected, isTrue);
      if (!permitted) {
        await tester.tap(halifax);
        await tester.pumpAndSettle();
        expect(tester.widget<FilterChip>(halifax).selected, isFalse);
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 3 OF 8'), findsOneWidget);
      final offered=['National','World','Local'];
      expect(find.text('Trending'), findsNothing);
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('${offered.length} selected'), findsOneWidget);
      await tester.tap(find.text('World'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 4 OF 8'), findsOneWidget);
      expect(find.text('0 selected'),findsOneWidget);
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(find.text(permitted ? '2 selected' : '1 selected'),findsOneWidget);
      final check=find.byType(CheckboxListTile);
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download Selected Sources'));
      await tester.pumpAndSettle();
      expect(prefs.setupComplete, isTrue);
      expect(prefs.categories.contains('World'), isFalse);
      expect(prefs.cities, permitted ? ['Halifax'] : []);
    });
  }
  test('empty database never activates a default and all countries scope explicit imports',()async{
    final store=await QuickiesStore.open(factory:databaseFactoryFfi,filename:inMemoryDatabasePath);
    addTearDown(store.database.close);
    final regions=await NewsRegion.all(rootBundle);
    final client=MockClient((_)async=>http.Response('',503));
    addTearDown(client.close);
    final sources=NewsSources(BoundedHttp(client),rootBundle,store);
    expect(await sources.selected(const NewsSelection(scoped:true),'My Feed',force:false),isEmpty);
    for(final code in rssCountries.keys){
      final place=regions.firstWhere((r)=>r.country==code && r.code!=code);
      final rows=[
        feed('https://example.org/world','World',country:code),
        feed('https://example.org/local','Local',province:place.label,country:code),
        feed('https://example.org/city','Local',province:place.label,city:'City',country:code),
        feed('https://example.org/other','Local',province:'Other',country:code),
      ];
      for(final city in [true,false]){
        final plan=NewsSelection(scoped:true,country:code,region:place.code,province:place.label,
          cities:city?['City']:[],categories:const ['My Feed','Local','World'],
          imports:rows,chosenUrls:{for(final row in rows)row['url']! as String});
        final selected=await sources.selected(plan,'My Feed',force:false);
        expect(selected.map((s)=>s.url.path),['/world','/local',if(city)'/city']);
        expect((await sources.selected(plan,'World',force:false)).single.region,code);
      }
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
    bool newStory = false;
    final client = MockClient((r) async {
      if (r.url.host == 'firestore.googleapis.com') return http.Response('', 503);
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
      final extra = path == 'a' && newStory
          ? '<item><title>Latest</title><description>Local residents celebrate the new museum opening as the city unveils its first permanent exhibition dedicated to the history of the harbour.</description><link>${url}latest</link><pubDate>${DateTime.now().toUtc().toIso8601String()}</pubDate><enclosure url="${url}image.png" type="image/png"/></item>'
          : '';
      return http.Response(
        '<rss><channel>$extra<item><title>Test</title><description>Local residents celebrate the new museum opening as the city unveils its first permanent exhibition dedicated to the history of the harbour.</description><link>$url$path/read</link><pubDate>${DateTime.now().toUtc().toIso8601String()}</pubDate><enclosure url="${url}image.png" type="image/png"/></item><item><title>Missing</title><link>${url}blank</link></item></channel></rss>',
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
    Future<NewsSelection> imported() async {
      final document=await store.get(Buckets.providerCache,'published-news:rss-CA');
      final rows=(document!.payload['sources']! as List).cast<Map<String,Object?>>();
      return NewsSelection(
      chosenUrls:{for(final row in rows)row['url']! as String},
      imports:rows,
      scoped: true,
      region: 'NS',
      province: 'Nova Scotia',
      categories: ['My Feed', 'National', 'Local'],
    );
    }
    var plan=await imported();
    final received = <NewsArticle>[];
    final progress = ExperiencePreparation(plan.categories.skip(1));
    addTearDown(progress.dispose);
    await repo.refresh(plan, onArticles: received.addAll, progress: progress);
    expect(progress.total, 5);
    expect(progress.processed, 5);
    expect(progress.topics['National']!.failed, 2);
    expect(progress.topics['Local']!.total, 0);
    expect(hits, ['a', 'b', 'c', 'low', 'a']);
    expect(received.map((r) => r.category), everyElement('National'));
    expect(received.length, 3);
    final day = (await store.read('client-health-daily')).single;
    final reports = (day.payload['entries']! as Map).values.cast<Map>();
    final quality = (day.payload['quality']! as Map).values.cast<Map>();
    expect(quality, hasLength(4));
    int sum(String field) => quality.fold<int>(0, (n, row) => n + (row[field] as int));
    expect(sum('accepted'), 3);
    expect(sum('imageRejected'), 3);
    expect(quality.where((row) => row['lastSuccessUtc'] is int), hasLength(3));
    expect(reports.any((row) => row.containsKey('quality')), isFalse);
    expect(reports.fold<int>(0, (count, row) => count + (row['count'] as int)), 4);
    expect(reports.where((row) => row['reason'] != '').length, 1);
    newStory = true;
    final delta = <NewsArticle>[];
    final changed = await repo.refresh(
      plan,
      force: true,
      onArticles: delta.addAll,
    );
    expect(changed.affected, 1);
    expect(delta.single.headline, 'Latest');
    expect(await repo.cached(), hasLength(4));
    final checkpoint = FeedScanCheckpoint(store, 19);
    final key = 'CA:CA:null:National:${url}a';
    await checkpoint.save(key, 2, done: true);
    final reopened = NewsRepository(store, net, NewsSources(net, rootBundle, store));
    final aBefore = hits.where((path) => path == 'a').length;
    await reopened.refresh(plan, setupRevision: 19, force: false);
    expect((await checkpoint.load())[key]?.attempts, 2);
    expect(hits.where((path) => path == 'a').length, aBefore);

    final failedKey = 'CA:CA:null:National:${url}b';
    await checkpoint.save(failedKey, 3, done: true, reason: 'timeout');
    final bBefore = hits.where((path) => path == 'b').length;
    final resumed = ExperiencePreparation(plan.categories.skip(1));
    addTearDown(resumed.dispose);
    await reopened.refresh(plan, setupRevision: 19, force: true, progress: resumed);
    expect(hits.where((path) => path == 'a').length, aBefore);
    expect(hits.where((path) => path == 'b').length, bBefore + 1);
    expect(resumed.processed, resumed.total);
    expect(await reopened.cached(), hasLength(4));

    await checkpoint.save(failedKey, 3, done: false, reason: 'interrupted');
    final afterStop = NewsRepository(store, net, NewsSources(net, rootBundle, store));
    await afterStop.refresh(plan, setupRevision: 19);
    expect(hits.where((path) => path == 'b').length, bBefore + 2);
    expect((await checkpoint.load())[failedKey]?.done, isTrue);

    offline = true;
    await store.delete(Buckets.providerCache, 'published-news:rss-CA');
    await store.put(
      Buckets.providerCache,
      StoredDocument('published-news:rss-CA', {
        'sources': [
          ...plan.imports,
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
    final offlineOnly=await imported();
    await repo.refresh(NewsSelection(scoped:true,region:'NS',province:'Nova Scotia',
      categories:plan.categories,chosenUrls:{'${url}offline'},imports:offlineOnly.imports));
    expect(hits.where((v) => v == 'offline').length, 2);
    expect(await repo.cached(), hasLength(4));
    final reader = NewsController(repo, PublishedReader(net, store));
    addTearDown(reader.dispose);
    await reader.load();
    reader.configure(plan, 'Nova Scotia', {});
    expect(reader.section('National'), isNotEmpty);
    expect(reader.displayCategories(plan.categories), ['My Feed', 'National']);
    reader.configure(
      const NewsSelection(
        scoped: true,
        country: 'US',
        categories: ['My Feed', 'National'],
      ),
      'Maine',
      {},
    );
    expect(reader.section('My Feed'), isEmpty);
    expect(reader.state.value, isEmpty);
    expect(reader.displayCategories(plan.categories), ['My Feed']);
    reader.configure(
      const NewsSelection(scoped: true, categories: ['My Feed', 'Tech']),
      null,
      {},
    );
    expect(reader.section('My Feed'), isEmpty);
    expect(reader.state.value, isEmpty);
    expect(reader.displayCategories(plan.categories), ['My Feed']);
    expect(cleanFeedText('Hello &amp;amp; <b>news</b>'), 'Hello & news');
    final before = hits.length;
    await repo.refresh(
      const NewsSelection(scoped: true, categories: ['My Feed']),
    );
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
    plan=await imported();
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

class _PendingCountry extends NewsSources {
  _PendingCountry(super.http, super.bundle, super.store, this.rows);

  final Future<List<Map<String, Object?>>> rows;

  @override
  Future<List<Map<String, Object?>>> priorityRows(
    String country, {
    bool force = false,
    bool localOnly = false,
  }) => rows;
}

class _Store extends Fake implements DocumentStore {
  @override
  Future<void> put(String bucket, StoredDocument document) async {}
  @override
  Future<StoredDocument?> get(String bucket, String id) async => null;
}
