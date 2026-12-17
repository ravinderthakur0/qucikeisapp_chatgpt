import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/features/audio/data/audio_catalogue_db.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/data/radio_directory.dart';
import 'package:quickies/features/audio/data/spoken_directory.dart';
import 'package:quickies/features/audio/domain/audio_filter_options.dart';
import 'package:quickies/features/audio/domain/audio_normalization.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('normalization handles regional language codes, multi-language stations, and categories', () {
    expect(normalizeLanguageCode('en-us'), 'en');
    expect(normalizeLanguageCode('zh-hant'), 'zh');
    expect(normalizeLanguageCode('Hindi'), 'hi');
    expect(splitLanguageCodes('de,en'), <String>['de', 'en']);
    expect(normalizePodcastCategory('society'), 'Culture');
    expect(normalizePodcastCategory('entrepreneurship'), 'Business');
    expect(normalizeNewsBriefCategory('news'), 'Headlines');
    expect(normalizeNewsBriefCategory('Weather'), 'Weather');
  });

  test('local-first DB search, pagination, dynamic filters, and online fallback work together', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('quickies_audio_test_');
    addTearDown(() => tempDir.delete(recursive: true));
    final String dbPath = '${tempDir.path}/test_audio.db';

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
    await raw.execute('''
      CREATE VIEW catalogue_filters AS
      SELECT 'radio' AS section, 'country' AS filter, countrycode AS value, COUNT(*) AS count
      FROM radio WHERE countrycode <> '' GROUP BY countrycode
      UNION ALL
      SELECT 'podcasts', 'language', language, COUNT(*) FROM podcasts WHERE language <> '' GROUP BY language
      UNION ALL
      SELECT 'news_briefs', 'country', country, COUNT(*) FROM news_briefs WHERE country <> '' GROUP BY country
      UNION ALL
      SELECT 'news_briefs', 'language', language, COUNT(*) FROM news_briefs WHERE language <> '' GROUP BY language
    ''');

    await raw.insert('radio', <String, Object?>{
      'stationuuid': 'r1',
      'name': 'RED FM Calgary',
      'countrycode': 'CA',
      'languagecodes': 'pa,en',
      'language': 'punjabi,english',
      'state': 'Alberta',
      'url_resolved': 'https://stream.example.com/redfm',
      'url': 'https://stream.example.com/redfm',
      'favicon': 'https://img.example.com/redfm.png',
      'tags': 'music,bollywood',
      'votes': '500',
    });
    await raw.insert('radio', <String, Object?>{
      'stationuuid': 'r2',
      'name': 'Unknown Country Station',
      'countrycode': '',
      'languagecodes': '',
      'language': '',
      'state': '',
      'url_resolved': 'https://stream.example.com/unknown',
      'url': 'https://stream.example.com/unknown',
      'favicon': '',
      'tags': 'music',
      'votes': '100',
    });
    await raw.insert('podcasts', <String, Object?>{
      'id': 'p1',
      'title': 'The Joe Rogan Experience',
      'url': 'https://feeds.megaphone.fm/GLT1412515089',
      'author': 'Joe Rogan',
      'artwork': 'https://img.example.com/jre.jpg',
      'language': 'en-us',
      'category1': 'comedy',
      'category2': '',
      'category3': '',
      'popularityScore': '9',
      'episodeCount': '2000',
      'description': 'Comedy podcast',
    });
    await raw.insert('news_briefs', <String, Object?>{
      'title': 'BBC Hindi Samachar',
      'publisher': 'BBC',
      'url': 'https://feeds.bbci.co.uk/hindi/rss.xml',
      'language': 'hi',
      'country': 'IN',
      'artwork': 'https://img.example.com/bbc.png',
      'category': 'Headlines',
      'source': 'Curated',
      'health': 'Active',
      'age_days': 0.1,
    });
    await raw.close();

    final AudioCatalogueDb catDb = await AudioCatalogueDb.openFile(dbPath, factory: databaseFactoryFfi);
    addTearDown(catDb.close);

    final AudioFilterOptions baseFilters = await AudioFilterOptions.load(rootBundle);
    final QuickiesStore store = await QuickiesStore.open(factory: databaseFactoryFfi, filename: inMemoryDatabasePath);
    addTearDown(store.database.close);

    int remoteHits = 0;
    final BoundedHttp httpClient = BoundedHttp(MockClient((http.Request req) async {
      remoteHits++;
      if (req.url.host == 'itunes.apple.com') {
        return http.Response(jsonEncode(<String, Object?>{
          'results': <Object?>[
            <String, Object?>{
              'feedUrl': 'https://feeds.example.com/remote-pod.xml',
              'collectionName': 'Remote Discovery Pod',
              'artistName': 'Remote Host',
              'artworkUrl100': 'https://img.example.com/remote.jpg',
              'primaryGenreName': 'Comedy',
              'country': 'US',
            },
          ],
        }), 200);
      }
      return http.Response('[]', 200);
    }));
    final PublishedAudio published = PublishedAudio(httpClient, store);
    final RadioDirectory radioDir = RadioDirectory(
      httpClient,
      store,
      rootBundle,
      published,
      catalogueDb: catDb,
      filters: baseFilters,
    );
    final SpokenDirectory spokenDir = SpokenDirectory(
      httpClient,
      store,
      rootBundle,
      published,
      catalogueDb: catDb,
      filters: baseFilters,
    );

    // Intelligent search examples
    final List<RadioStation> punjabiCa = await catDb.searchRadio(filters: baseFilters, query: 'Punjabi Canada');
    expect(punjabiCa.any((RadioStation s) => s.item.title == 'RED FM Calgary'), isTrue);

    final List<RadioStation> bollywood = await catDb.searchRadio(filters: baseFilters, query: 'Bollywood');
    expect(bollywood.any((RadioStation s) => s.item.title == 'RED FM Calgary'), isTrue);

    // Missing metadata remains discoverable under All Countries / All Languages
    final List<RadioStation> allRadio = await catDb.searchRadio(filters: baseFilters);
    expect(allRadio.any((RadioStation s) => s.item.title == 'Unknown Country Station'), isTrue);

    // Podcast search & regional language normalization
    final List<SpokenShow> jre = await catDb.searchPodcasts(filters: baseFilters, query: 'Joe Rogan', language: 'en');
    expect(jre.any((SpokenShow s) => s.title == 'The Joe Rogan Experience'), isTrue);

    // News Briefs search & category filtering
    final List<SpokenShow> hindiNews = await catDb.searchNewsBriefs(filters: baseFilters, query: 'Hindi news');
    expect(hindiNews.any((SpokenShow s) => s.title == 'BBC Hindi Samachar'), isTrue);

    // Dynamic filter options hide unavailable choices
    final AudioFilterOptions newsFilters = await spokenDir.filterOptions(briefings: true, base: baseFilters);
    expect(newsFilters.countryLabel('IN'), 'India');
    expect(newsFilters.languageLabel('hi'), 'Hindi');

    // Online fallback triggers when local results < 15 for a podcast query
    final SpokenPage fallbackPage = await spokenDir.searchPage('Discovery', briefings: false);
    expect(remoteHits, greaterThan(0));
    expect(fallbackPage.shows.any((SpokenShow s) => s.title == 'Remote Discovery Pod'), isTrue);

    // Radio page 0 returns bundled + DB stations immediately without hitting remote when >= 15
    final int beforeRadio = remoteHits;
    final StationPage page0 = await radioDir.search(const RadioFilter(), 0);
    expect(page0.stations.length, greaterThanOrEqualTo(15));
    expect(remoteHits, beforeRadio);
  });
}
