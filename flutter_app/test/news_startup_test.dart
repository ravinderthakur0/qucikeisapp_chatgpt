import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/data/news_repository.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'matches all registered subdivisions and ignores stale followed scopes',
    () async {
      final List<NewsRegion> places = await NewsRegion.all(rootBundle);
      expect(
        places.where(
          (NewsRegion place) => place.country == 'CA' && place.code != 'CA',
        ),
        hasLength(13),
      );
      expect(
        places.where(
          (NewsRegion place) => place.country == 'IN' && place.code != 'IN',
        ),
        hasLength(36),
      );
      expect(
        places.where(
          (NewsRegion place) => place.country == 'US' && place.code != 'US',
        ),
        hasLength(51),
      );
      expect(NewsRegion.detected(places, 'CA', 'Québec')?.code, 'QC');
      expect(NewsRegion.detected(places, 'IN', 'Punjab')?.code, 'IN-PB');
      expect(
        NewsRegion.detected(places, 'US', 'District of Columbia')?.code,
        'US-DC',
      );

      const NewsSelection selection = NewsSelection(
        region: 'NS',
        following: <String>['IN', 'IN-PB', 'US-NY'],
        categories: <String>[
          'My Feed',
          'Local',
          'National',
          'Local:IN',
          'Local:IN-PB',
        ],
      );
      expect(selection.scopes('My Feed'), <String>{'CA'});
      expect(selection.includes('My Feed', 'National', 'IN'), isFalse);
      expect(selection.includes('National', 'National', 'IN'), isFalse);
      expect(selection.includes('My Feed', 'Sports', null), isFalse);
      expect(selection.includes('My Feed', 'National', 'US-NY'), isFalse);
      expect(selection.scopes('Sports'), isEmpty);
    },
  );

  test('uses the priority catalogue and respects disabled rows', () async {
    final QuickiesStore store = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    Map<String, Object?> row(String id, String url, {bool enabled = true}) => {
      'mapValue': {
        'fields': {
          'id': {'stringValue': id},
          'url': {'stringValue': url},
          'publisher': {'stringValue': 'From the admin'},
          'enabled': {'booleanValue': enabled},
          for (final pair in {
            'country': 'CA',
            'province': '',
            'city': '',
            'category': 'Sports',
            'grade': 'A',
            'usagePermission': 'approved',
          }.entries)
            pair.key: {'stringValue': pair.value},
          'low': {'booleanValue': false},
        },
      },
    };
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'fields': {
            'sources': {
              'arrayValue': {
                'values': [
                  row(
                    'old-fast',
                    'https://reader.example.com/fast/',
                    enabled: false,
                  ),
                  row('slow', 'https://reader.example.com/replacement'),
                ],
              },
            },
          },
        }),
        200,
      ),
    );
    addTearDown(client.close);
    final sources = NewsSources(BoundedHttp(client), _Feeds(), store);
    final published = await sources.selected(
      const NewsSelection(categories: ['My Feed', 'Sports']),
      'My Feed',
      force: false,
    );
    expect(published.map((source) => source.url.path), ['/replacement']);
    expect(published.first.publisher, 'From the admin');
    expect(published.last.category, 'Sports');
  });

  test(
    'publishes before slow RSS completes and requests only selected sources',
    () async {
      final QuickiesStore store = await QuickiesStore.open(
        factory: databaseFactoryFfi,
        filename: inMemoryDatabasePath,
      );
      addTearDown(store.database.close);
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xFFB80000), ui.BlendMode.src);
      final ui.Picture drawing = recorder.endRecording();
      final ui.Image image = await drawing.toImage(128, 96);
      final Uint8List png = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      image.dispose();
      drawing.dispose();
      final DateTime now = DateTime.now().toUtc();
      final String fast =
          '''
      <rss xmlns:media="urn:media"><channel>
        ${List<String>.generate(22, (int index) => '''
          <item><title>Headline $index</title>
            <link>https://reader.example.com/$index</link>
            <pubDate>${now.subtract(Duration(minutes: index)).toIso8601String()}</pubDate>
            ${index == 20
              ? '<category>Politics</category>'
              : index == 21
              ? '<category>Sports</category>'
              : ''}
            <media:thumbnail url="https://reader.example.com/broken.png"/>
            <enclosure url="https://reader.example.com/cover.png" type="image/png"/>
          </item>
        ''').join()}
      </channel></rss>
    ''';
      final Completer<http.Response> slow = Completer<http.Response>();
      final List<Uri> hits = [];
      final MockClient client = MockClient((http.Request request) async {
        hits.add(request.url);
        if (request.url.host == 'firestore.googleapis.com') {
          return http.Response('', 404);
        }
        return switch (request.url.path) {
          '/fast' => http.Response(fast, 200),
          '/slow' => slow.future,
          '/cover.png' => http.Response.bytes(
            png,
            206,
            headers: {'content-type': 'image/png'},
          ),
          _ => http.Response('', 404),
        };
      });
      addTearDown(client.close);
      final BoundedHttp network = BoundedHttp(client);
      final NewsRepository repository = NewsRepository(
        store,
        network,
        NewsSources(network, _Feeds(), store),
      );
      const NewsSelection selection = NewsSelection(
        categories: <String>['My Feed', 'Local', 'National'],
      );
      final Completer<void> first = Completer<void>();
      final List<NewsArticle> received = [];
      final Set<NewsLoadStage> stages = {};
      final Future<RefreshReport> refresh = repository.refresh(
        selection,
        onStage: stages.add,
        onArticles: (articles) {
          received.addAll(articles);
          if (!first.isCompleted) first.complete();
        },
      );
      await first.future.timeout(const Duration(seconds: 5));
      expect(slow.isCompleted, isFalse);
      expect(stages.toList(), [
        NewsLoadStage.sources,
        NewsLoadStage.articles,
        NewsLoadStage.preparing,
      ]);
      expect(received.first.imageUrl?.path, '/cover.png');
      slow.complete(http.Response('<rss><channel/></rss>', 200));
      expect((await refresh).affected, 10);
      expect((await repository.refresh(selection)).affected, 10);
      expect(await repository.cached(), hasLength(20));
      expect(hits.where((Uri url) => url.path == '/fast'), hasLength(1));
      expect(hits.where((Uri url) => url.path == '/cover.png'), hasLength(1));
      expect(
        hits.any(
          (Uri url) => url.path == '/off' || url.path.contains('local-US'),
        ),
        isFalse,
      );
      expect(received.map((row) => row.category), everyElement('National'));
    },
  );
}

class _Feeds extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    Uint8List.fromList(
      utf8.encode(
        jsonEncode([
          for (final path in ['fast', 'slow', 'off', 'us'])
            {
              'publisher': path,
              'url': 'https://reader.example.com/$path',
              'country': path == 'us' ? 'US' : 'CA',
              'province': '',
              'city': '',
              'low': false,
              'category': path == 'off' ? 'Sports' : 'National',
              'grade': 'A',
            },
        ]),
      ),
    ),
  );
}
