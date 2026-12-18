import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/features/audio/data/audio_artwork_cache.dart';
import 'package:quickies/features/audio/data/audio_catalogue_db.dart';
import 'package:quickies/features/audio/data/audio_preparation.dart';
import 'package:quickies/features/audio/domain/audio_filter_options.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';
import 'package:quickies/features/audio/presentation/audio_filter_menu.dart';
import 'package:quickies/features/audio/presentation/audio_preparation_screen.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'opens the bundled library on first use and reopens it without extraction',
    () async {
      final Directory temp = await Directory.systemTemp.createTemp(
        'quickies_catalogue_boot',
      );
      sqflite.databaseFactory = databaseFactoryFfi;
      await databaseFactoryFfi.setDatabasesPath(temp.path);
      addTearDown(() => temp.delete(recursive: true));

      final AudioCatalogueDb? first = await AudioCatalogueDb.openBundled(
        rootBundle,
      );
      expect(first, isNotNull);
      try {
        final AudioCatalogueStats? stats = await first!.verifyIntegrity();
        expect(stats?.radioCount, 68940);
        expect(stats?.podcastCount, 50000);
        expect(stats?.briefingCount, 1368);
        final filters = await AudioFilterOptions.load(rootBundle);
        expect(
          await first.searchRadio(filters: filters, query: 'BBC', limit: 10),
          hasLength(10),
        );
      } finally {
        await first?.close();
      }
      final List<double> progress = [];
      final AudioCatalogueDb? reopened = await AudioCatalogueDb.openBundled(
        rootBundle,
        onProgress: (double value, String _, String _) => progress.add(value),
      );
      try {
        expect(reopened, isNotNull);
        expect(progress, [0.9]);
      } finally {
        await reopened?.close();
      }
    },
  );

  test(
    'language filter options keep exact order and cover all required languages',
    () {
      expect(
        AudioFilterOptions.audioLanguages
            .map((AudioChoice c) => c.label)
            .toList(),
        const <String>[
          'All',
          'English',
          'French',
          'Arabic',
          'Bengali',
          'Cantonese',
          'Hindi',
          'Indonesian',
          'Italian',
          'Mandarin',
          'Portuguese',
          'Punjabi',
          'Spanish',
          'Tagalog',
        ],
      );
      expect(AudioFilterOptions.audioLanguages.first.code, isEmpty);
    },
  );

  testWidgets(
    'AudioFilterMenu opens anchored scrollable list and selects Cantonese',
    (WidgetTester tester) async {
      String selected = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) => Align(
                alignment: Alignment.topLeft,
                child: AudioFilterMenu(
                  selected: selected,
                  onChanged: (String value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Language: All'), findsOneWidget);
      expect(find.text('Country'), findsNothing);

      await tester.tap(find.text('Language: All'));
      await tester.pumpAndSettle();

      expect(find.text('Cantonese'), findsOneWidget);
      expect(find.text('Mandarin'), findsOneWidget);
      expect(find.text('Tagalog'), findsOneWidget);

      await tester.tap(find.text('Cantonese'));
      await tester.pumpAndSettle();

      expect(selected, 'yue');
      expect(find.text('Cantonese'), findsOneWidget);
    },
  );

  test('AudioCatalogueDb verifies integrity and distinguishes Cantonese, Mandarin, Tagalog, and All', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp(
      'quickies_audio_imp_',
    );
    addTearDown(() => tempDir.delete(recursive: true));
    final String dbPath = '${tempDir.path}/audio_imp.db';

    final Database raw = await databaseFactoryFfi.openDatabase(dbPath);
    await raw.execute('''
      CREATE TABLE radio(
        stationuuid TEXT, name TEXT, countrycode TEXT, languagecodes TEXT,
        language TEXT, state TEXT, url_resolved TEXT, url TEXT,
        favicon TEXT, tags TEXT, votes TEXT, geo_lat TEXT, geo_long TEXT
      )
    ''');
    await raw.execute('''
      CREATE TABLE podcasts(
        id TEXT, title TEXT, url TEXT, author TEXT, artwork TEXT,
        language TEXT, category1 TEXT, category2 TEXT, category3 TEXT,
        popularityScore TEXT, episodeCount TEXT, explicit TEXT,
        newestItemPubdate TEXT, description TEXT
      )
    ''');
    await raw.execute('''
      CREATE TABLE news_briefs(
        title TEXT, publisher TEXT, url TEXT, language TEXT, country TEXT,
        artwork TEXT, category TEXT, source TEXT, health TEXT,
        audio_url TEXT, published TEXT, age_days REAL, error TEXT
      )
    ''');
    for (final String sql in const <String>[
      'CREATE INDEX idx_radio_name ON radio(name COLLATE NOCASE)',
      'CREATE INDEX idx_radio_country ON radio(countrycode)',
      'CREATE INDEX idx_radio_language ON radio(languagecodes)',
      'CREATE INDEX idx_podcast_title ON podcasts(title COLLATE NOCASE)',
      'CREATE INDEX idx_podcast_language ON podcasts(language)',
      'CREATE INDEX idx_podcast_category ON podcasts(category1)',
      'CREATE INDEX idx_news_country ON news_briefs(country)',
      'CREATE INDEX idx_news_language ON news_briefs(language)',
      'CREATE INDEX idx_news_category ON news_briefs(category)',
      "CREATE VIEW catalogue_filters AS SELECT 'radio' AS section, 'country' AS filter, countrycode AS value, COUNT(*) AS count FROM radio GROUP BY countrycode",
    ]) {
      await raw.execute(sql);
    }

    await raw.insert('radio', <String, Object?>{
      'stationuuid': 'r_yue',
      'name': 'HK Cantonese FM',
      'countrycode': 'HK',
      'languagecodes': 'yue',
      'language': 'cantonese',
      'state': '',
      'url_resolved': 'https://stream.example.com/yue',
      'url': 'https://stream.example.com/yue',
      'favicon': 'https://img.example.com/yue.png',
      'tags': 'news',
      'votes': '200',
    });
    await raw.insert('radio', <String, Object?>{
      'stationuuid': 'r_cmn',
      'name': 'Mandarin Hit Radio',
      'countrycode': 'TW',
      'languagecodes': 'cmn',
      'language': 'mandarin',
      'state': '',
      'url_resolved': 'https://stream.example.com/cmn',
      'url': 'https://stream.example.com/cmn',
      'favicon': '',
      'tags': 'music',
      'votes': '150',
    });
    await raw.insert('radio', <String, Object?>{
      'stationuuid': 'r_unk',
      'name': 'Unlisted Language Station',
      'countrycode': '',
      'languagecodes': '',
      'language': 'klingon',
      'state': '',
      'url_resolved': 'https://stream.example.com/unk',
      'url': 'https://stream.example.com/unk',
      'favicon': '',
      'tags': 'music',
      'votes': '50',
    });
    await raw.insert('podcasts', <String, Object?>{
      'id': 'p_tl',
      'title': 'Manila Daily Pod',
      'url': 'https://feeds.example.com/tl.xml',
      'author': 'Host',
      'artwork': 'https://img.example.com/tl.jpg',
      'language': 'fil',
      'category1': 'News',
      'category2': '',
      'category3': '',
      'popularityScore': '10',
      'episodeCount': '100',
      'description': '',
    });
    await raw.insert('news_briefs', <String, Object?>{
      'title': 'Mandarin Headlines',
      'publisher': 'News',
      'url': 'https://feeds.example.com/zh.xml',
      'language': 'zh-hans',
      'country': 'SG',
      'artwork': '',
      'category': 'Headlines',
      'source': 'Curated',
      'health': 'Active',
      'age_days': 0.2,
    });
    await raw.close();

    final AudioCatalogueDb catDb = await AudioCatalogueDb.openFile(
      dbPath,
      factory: databaseFactoryFfi,
    );
    addTearDown(catDb.close);

    final AudioCatalogueStats? stats = await catDb.verifyIntegrity();
    expect(stats, isNotNull);
    expect(stats!.totalRecords, 5);

    final AudioFilterOptions filters = await AudioFilterOptions.load(
      rootBundle,
    );

    final List<RadioStation> yue = await catDb.searchRadio(
      filters: filters,
      language: 'yue',
    );
    expect(yue.map((RadioStation s) => s.item.title), <String>[
      'HK Cantonese FM',
    ]);

    final List<RadioStation> cmn = await catDb.searchRadio(
      filters: filters,
      language: 'cmn',
    );
    expect(cmn.map((RadioStation s) => s.item.title), <String>[
      'Mandarin Hit Radio',
    ]);

    final List<RadioStation> all = await catDb.searchRadio(
      filters: filters,
      language: '',
    );
    expect(all.length, 3);
    expect(
      all.any((RadioStation s) => s.item.title == 'Unlisted Language Station'),
      isTrue,
    );

    final List<SpokenShow> tlPods = await catDb.searchPodcasts(
      filters: filters,
      language: 'tl',
    );
    expect(tlPods.map((SpokenShow s) => s.title), <String>['Manila Daily Pod']);

    final List<SpokenShow> canadaPods = await catDb.searchPodcasts(
      filters: filters,
      query: 'Canada',
    );
    expect(canadaPods, isEmpty);

    final List<SpokenShow> zhBriefs = await catDb.searchNewsBriefs(
      filters: filters,
      language: 'cmn',
    );
    expect(zhBriefs.map((SpokenShow s) => s.title), <String>[
      'Mandarin Headlines',
    ]);

    final RadioStation punjabiStation = RadioStation(
      AudioItem(
        id: 'curated_ckyr',
        title: 'RED FM Calgary',
        publisher: 'RED FM',
        streams: <Uri>[Uri.parse('https://stream.example.com/ckyr')],
        live: true,
      ),
      country: 'CA',
      language: 'Punjabi',
    );
    expect(
      const RadioFilter(query: 'Punjabi Canada').matches(punjabiStation),
      isTrue,
    );
    expect(const RadioFilter(query: 'Canada').matches(punjabiStation), isTrue);
    expect(const RadioFilter(query: 'India').matches(punjabiStation), isFalse);
  });

  test(
    'AudioArtworkCache holds unapproved bundles and caches bounded downloads',
    () async {
      final AudioArtworkCache shared = AudioArtworkCache.instance;
      final bool verified = await shared.verifyBundledArtwork(rootBundle);
      expect(verified, isFalse);
      expect(shared.bundledCounts['radio'], 100);
      expect(shared.bundledCounts['news_briefs'], 100);
      expect(shared.bundledCounts['podcasts'], 100);

      expect(
        AudioArtworkCache.preferredArtworkUri(
          Uri.parse(
            'http://is1-ssl.mzstatic.com/image/thumb/Podcasts116/v4/cover/1400x1400bb.jpg',
          ),
        ).toString(),
        'https://is1-ssl.mzstatic.com/image/thumb/Podcasts116/v4/cover/100x100bb.jpg',
      );

      final Directory cacheDir = await Directory.systemTemp.createTemp(
        'quickies_art_cache_',
      );
      addTearDown(() => cacheDir.delete(recursive: true));

      int hits = 0;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src);
      final ui.Picture drawing = recorder.endRecording();
      final ui.Image image = await drawing.toImage(64, 64);
      final Uint8List fakeImage = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      image.dispose();
      drawing.dispose();
      final MockClient client = MockClient((http.Request req) async {
        hits++;
        if (req.url.path == '/show.xml') {
          return http.Response(
            '<rss xmlns:itunes="urn:itunes"><channel><itunes:image href="/logo.png"/><item><title>Episode</title></item></channel></rss>',
            200,
          );
        }
        if (req.url.path.contains('fail')) {
          return http.Response('Not found', 404);
        }
        return http.Response.bytes(
          fakeImage,
          200,
          headers: <String, String>{'content-type': 'image/webp'},
        );
      });

      final AudioArtworkCache cache = AudioArtworkCache.forTest(
        client: client,
        cacheDir: cacheDir,
      );
      addTearDown(cache.dispose);

      final Uri okUrl = Uri.parse('https://cdn.example.com/logo.png');
      final Uint8List? first = await cache.getOrFetchThumbnail(okUrl);
      final Uint8List? second = await cache.getOrFetchThumbnail(okUrl);
      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(hits, 1);

      final Uri badUrl = Uri.parse('https://cdn.example.com/fail.png');
      expect(await cache.getOrFetchThumbnail(badUrl), isNull);
      expect(await cache.getOrFetchThumbnail(badUrl), isNull);
      expect(hits, 2);

      final Uri feed = Uri.parse('https://cdn.example.com/show.xml');
      expect(await cache.getOrFetchThumbnail(feed, fromFeed: true), isNotNull);
      expect(hits, 3);
      final AudioArtworkCache reopened = AudioArtworkCache.forTest(
        client: client,
        cacheDir: cacheDir,
      );
      addTearDown(reopened.dispose);
      expect(
        await reopened.getOrFetchThumbnail(feed, fromFeed: true),
        isNotNull,
      );
      expect(await reopened.getOrFetchThumbnail(okUrl), first);
      expect(reopened.cachedMemoryThumbnail(feed, fromFeed: true), first);
      expect(hits, 3);
      expect(
        await reopened.getOrFetchThumbnail(
          Uri.parse('https://cdn.example.com/offscreen.png'),
          priority: () => 0,
        ),
        isNull,
      );
      expect(hits, 3);
    },
  );

  testWidgets('AudioPreparationScreen displays progress and audio wave', (
    WidgetTester tester,
  ) async {
    final AudioPreparationController controller = AudioPreparationController(
      assets: rootBundle,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AudioPreparationScreen(controller: controller)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Quickies Audio'), findsOneWidget);
    expect(find.text('Opening audio catalogue…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });
}
