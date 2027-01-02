import 'source_fixtures.dart';
import 'dart:convert';
import 'package:quickies/features/settings/data/community_catalogue.dart' show CommunityCatalogue;
import 'package:quickies/features/news/data/rss_decoder.dart' show likelyEnglishArticle;
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/app/quickies_runtime.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/domain/reader_ranking.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/data/quickies_audio_handler.dart';
import 'package:quickies/features/audio/data/radio_directory.dart';
import 'package:quickies/features/audio/data/spoken_directory.dart';
import 'package:quickies/features/audio/domain/audio_filter_options.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/audio/presentation/player_panel.dart';
import 'package:quickies/features/audio/presentation/playback_wave.dart';
import 'package:quickies/features/audio/presentation/radio_screen.dart';
import 'package:quickies/features/audio/presentation/spoken_screen.dart';
import 'package:quickies/features/daily/data/daily_repository.dart';
import 'package:quickies/features/daily/presentation/daily_card.dart';
import 'package:quickies/features/news/data/news_repository.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/news/data/published_reader.dart';
import 'package:quickies/features/news/presentation/news_controller.dart';
import 'package:quickies/features/research/data/research_prompt.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:quickies/features/settings/data/experience_preparation.dart';
import 'package:quickies/features/settings/presentation/experience_screen.dart';
import 'package:quickies/features/settings/presentation/setup_radio_preview.dart';

class _Store extends Fake implements QuickiesStore {
  @override
  Future<void> readArticlePages(void Function(List<StoredDocument>) receive) async {
    receive(await read(Buckets.articles));
  }
  @override
  Future<void> prune(
    String bucket, {
    required int maxEntries,
    required DateTime before,
  }) async {}
  @override
  Future<void> delete(String bucket, String id) async {
    data.remove('$bucket/$id');
  }

  final data = <String, StoredDocument>{};
  @override
  Future<void> updateDocument(
    String bucket, String id,
    Map<String, Object?> Function(Map<String, Object?>?) change,
  ) async {
    final key = '$bucket/$id';
    data[key] = StoredDocument(id, change(data[key]?.payload), DateTime.now());
  }

  @override
  Future<StoredDocument?> get(String bucket, String id) async =>
      data['$bucket/$id'];
  @override
  Future<void> put(String bucket, StoredDocument document) async {
    data['$bucket/${document.id}'] = document;
  }

  @override
  Future<List<StoredDocument>> read(String bucket, {int? limit}) async =>
      data.entries.where((entry) => entry.key.startsWith('$bucket/'))
          .map((entry) => entry.value).toList();
  @override
  Future<bool> beginWork(
    String name,
    String owner,
    Duration expiresAfter,
  ) async => true;
  @override
  Future<void> finishWork(String name, String owner) async {}
  @override
  Future<bool> renewWork(String name, String owner) async => true;
}

class _Player extends Fake implements QuickiesAudioHandler {
  @override
  final audible = ValueNotifier(false);
  @override
  final store = _Store();
  @override
  final favoritesChanged = ValueNotifier<int>(0);
  @override
  final visibility = AudioVisibility(_Store());
  @override
  final transport = ValueNotifier(const AudioSnapshot());
  @override
  ValueNotifier<AudioSnapshot> get snapshot => transport;

  @override
  List<AudioItem> items = [];
  int opened = 0;

  @override
  Future<void> open(List<AudioItem> items, {int index = 0, bool singleBrief = false}) async {
    this.items = items;
    opened++;
    transport.value = AudioSnapshot(current: items[index], playing: true);
  }
}

class _Sources extends NewsSources {
  _Sources(super.http, super.bundle, super.store);
  @override
  Future<List<Map<String, Object?>>> priorityRows(
    String country, {
    bool force = false,
    bool localOnly = false,
  }) async => [
    {
      'publisher': 'Example',
      'grade': 'A',
      'country': 'CA',
      'province': 'Nova Scotia',
      'city': 'Halifax',
      'category': 'Local',
      'low': false,
      'url': 'https://example.org/rss',
    },
  ];
}

class _Assets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => throw UnimplementedError();
  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      key.endsWith('weather-geomet-sites.json') ? '[["Halifax","NS",44.65,-63.57,"fixture"]]'
      : '{}';
}

class _SlowParts extends _Store {
  final part = Completer<StoredDocument?>();
  @override
  Future<StoredDocument?> get(String bucket, String id) =>
      bucket == 'audio-selection-parts' ? part.future : super.get(bucket, id);
}

void main() {
  test('a blocked audio read cannot stall a refresh or replace newer choices', () async {
    final store = _SlowParts();
    final prefs = ReaderSettings(store);
    addTearDown(prefs.dispose);
    await store.put(Buckets.preferences, StoredDocument('reader', {
      'rssSetup': true, 'audioChoices': {'revision': 1, 'parts': 1},
    }, DateTime.now()));
    await prefs.load(newsOnly: true);
    final restore = prefs.restoreAudio();
    await prefs.beginManualRefresh().timeout(const Duration(seconds: 2));
    expect(prefs.manualRefreshId, isNotNull);
    await prefs.saveAudio({'revision': 2, 'imports': []});
    store.part.complete(null);
    await restore;
    expect(prefs.audioChoices['revision'], 2);
  });

  test('directory stamp is shared and unchanged revisions skip the manifest', () async {
    final store = _Store();
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.pathSegments.last);
      if (calls.last == 'version.txt') return http.Response('1', 200);
      return http.Response(jsonEncode({'version': 1, 'files': {
        'catalogue.json': 'a' * 64, 'audio/catalogue.json': 'b' * 64,
      }}), 200);
    });
    addTearDown(client.close);
    final api = CommunityCatalogue(BoundedHttp(client), store);
    await Future.wait([api.checkUpdates(), api.checkUpdates()]);
    await api.checkUpdates();
    expect(calls, ['version.txt', 'changes.json']);
    final state = store.data.values.single;
    await store.put(Buckets.providerCache, StoredDocument(state.id, state.payload,
        DateTime.now().subtract(const Duration(days: 2))));
    await api.checkUpdates();
    expect(calls, ['version.txt', 'changes.json', 'version.txt']);
  });

  test('script filter preserves English articles with local names', () {
    expect(likelyEnglishArticle('Heavy rain in കേരളം this evening'), isTrue);
    expect(likelyEnglishArticle('കേരളത്തിൽ കനത്ത മഴ തുടരുന്നു'), isFalse);
  });

  test('unavailable audio parts do not block reading or erase references', () async {
    final store = _Store();
    await store.put(Buckets.preferences, StoredDocument('reader', {
      'rssSetup': true, 'country': 'IN', 'rssAvailable': ['World'],
      'audioChoices': {'revision': 42, 'parts': 2},
    }, DateTime.now()));
    final prefs = ReaderSettings(store);
    await prefs.load(newsOnly: true);
    expect(prefs.setupComplete, isTrue);
    await prefs.restoreAudio();
    expect(prefs.country, 'IN');
    await prefs.setDarkReading(true);
    expect((await store.get(Buckets.preferences, 'reader'))!.payload['audioChoices'],
        {'revision': 42, 'parts': 2});
    prefs.dispose();
  });

  test('read markers take effect only in a new reader session', () async {
    final store = _Store();
    final article = NewsArticle(id: 'read', headline: 'Local highlights',
      summary: 'Updates', publisher: 'Example', url: Uri.parse('https://example.org/story'),
      category: 'Local', publishedAt: DateTime.now());
    final current = ReaderRanking(store);
    await current.load();
    await current.record(article, ReaderSignal.view);
    await current.load();
    expect(current.previouslyViewed(article.id), isFalse);
    final reopened = ReaderRanking(store);
    await reopened.load();
    expect(reopened.previouslyViewed(article.id), isTrue);
  });

  testWidgets('stalled database open offers branded retry and ignores late results', (tester) async {
    final first = Completer<QuickiesStore>();
    final second = Completer<QuickiesStore>();
    var opens = 0;
    await tester.pumpWidget(QuickiesRuntime(
      openStore: () => ++opens == 1 ? first.future : second.future,
    ));
    expect(find.text('Quickies'), findsOneWidget);
    expect(Theme.of(tester.element(find.text('Quickies'))).brightness, Brightness.dark);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(opens, 2);
    first.complete(_Store());
    await tester.pump();
    expect(find.text('Try again'), findsNothing);
    second.completeError(StateError('still unavailable'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Try again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('failed sources stay for this visit, hide on return and recover after retry', () async {
    final store = _Store();
    final visibility = AudioVisibility(store);
    addTearDown(visibility.dispose);
    const item = AudioItem(id: 'ep', title: 'Today', publisher: 'News',
        sourceId: 'show', briefing: true, streams: [], live: false);
    visibility.failed(item);
    expect(visibility.hidden, isEmpty);
    visibility.revisit();
    expect(visibility.hidden, containsAll(['show', 'ep']));
    final reopened = AudioVisibility(store);
    addTearDown(reopened.dispose);
    await reopened.restore();
    expect(reopened.hidden, contains('show'));
    reopened.recovered(item);
    expect(reopened.hidden, isEmpty);
  });

  testWidgets('player follows skips and collapses without stopping playback', (tester) async {
    // Keep shared artwork loading inside the test bundle and fake clock.
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final player = _Player();
    const station = AudioItem(id: 'station', title: 'Radio One', publisher: 'Halifax', streams: [], live: true);
    const second = AudioItem(id: 'second', title: 'Radio Two', publisher: 'Dartmouth', streams: [], live: true);
    player.items = [station, second];
    player.transport.value = const AudioSnapshot(current: station, playing: true, total: 2);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      bottomNavigationBar: QuickiesMiniPlayer(player: player),
    )));
    expect(find.text('Up Next'), findsNothing);
    expect(tester.getSize(find.byType(QuickiesMiniPlayer)).height, lessThan(110));
    await tester.drag(find.text('Radio One'), const Offset(0, -130));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PlaybackWave), findsNothing);
    await tester.tap(find.byTooltip('Favorite'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove favorite'), findsOneWidget);
    expect(await player.store.get(Buckets.stations, 'station'), isNotNull);
    player.transport.value = const AudioSnapshot(current: second, total: 2, index: 1,
        unavailable: {'station'});
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackWave), findsNothing);
    expect(find.text(streamRetry), findsOneWidget);
    expect(find.text('Up Next'), findsOneWidget);
    const episode = AudioItem(id: 'ep', title: 'Report', publisher: 'News', streams: [], live: false);
    player.items = [episode];
    player.transport.value = const AudioSnapshot(current: episode, total: 1, playing: true,
        position: Duration(seconds: 67), duration: Duration(minutes: 8));
    await tester.pumpAndSettle();
    expect(find.text('01:07'), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byType(PlaybackWave), findsNothing);
    await tester.drag(find.text('Up Next'), const Offset(0, 550));
    await tester.pumpAndSettle();
    expect(find.text('Up Next'), findsNothing);
    expect(player.transport.value.playing, isTrue);
    expect(find.text('Report'), findsOneWidget);
  });

  test('saved location and recent forecast survive reopening during an outage', () async {
    final store = _Store();
    final prefs = ReaderSettings(store);
    addTearDown(prefs.dispose);
    await prefs.load();
    await prefs.saveSetup(const NewsRegion('NS', 'Nova Scotia', 'CA'), ['Local'], ['Halifax'],
        const LocationReading(latitude: 44.65, longitude: -63.57,
            city: 'Halifax', country: 'CA', region: 'Nova Scotia'));
    final earlier = DateTime.now().subtract(const Duration(minutes: 25));
    await store.put(Buckets.weather, StoredDocument('ca:fixture', {
      'value': {
        'properties': {
          'currentConditions': {
            'timestamp': {'en': earlier.toUtc().toIso8601String()},
            'temperature': {'value': {'en': 8}},
            'condition': {'en': 'Cloudy'},
          },
        },
      },
    }, earlier));
    final reopened = ReaderSettings(store);
    addTearDown(reopened.dispose);
    await reopened.load();
    final client = MockClient((_) async => http.Response('', 503));
    addTearDown(client.close);
    final daily = DailyRepository(BoundedHttp(client), store, _Assets());
    final local = await daily.cachedWeather(reopened.savedLocation!);
    expect(local?.temperature, 8);
    final forecast = await daily.weather(reopened.savedLocation!);
    expect(forecast?.temperature, 8);
    expect(reopened.savedLocation?.city, 'Halifax');
    await reopened.saveSetup(const NewsRegion('AU-NSW', 'New South Wales', 'AU'), ['World'], [], null);
    expect(reopened.country, 'AU');
    expect(reopened.savedLocation, isNull);
  });


  testWidgets('radio preview waits for play and leaves playback running on exit', (tester) async {
    final store = _Store();
    final player = _Player();
    final client = MockClient((_) async => http.Response('', 404));
    addTearDown(client.close);
    final httpClient = BoundedHttp(client);
    final radio = RadioDirectory(httpClient, store, _Assets(), PublishedAudio(httpClient, store));
    radio.published.setChoices({'imports':audioImports});
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SetupRadioPreview(player: player, radio: radio, country: 'CA'),
    )));
    await tester.pumpAndSettle();
    expect(player.opened, 0);
    await tester.tap(find.byTooltip('Play'));
    await tester.pumpAndSettle();
    expect(player.opened, 1);
    final first = player.transport.value.current;
    player.transport.value = AudioSnapshot(current: first, error: 'Unavailable');
    await tester.pumpAndSettle();
    expect(player.opened, 2);
    expect(player.transport.value.current?.id, isNot(first?.id));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(player.transport.value.playing, isTrue);
    expect(player.opened, 2);
  });

  testWidgets('Optional entry is based on six ready articles', (tester) async {
    final progress = ExperiencePreparation(['World'])..cards = 5;
    addTearDown(progress.dispose);
    var entered = false;
    await tester.pumpWidget(MaterialApp(home: ExperienceScreen(
      progress: progress,
      onComplete: () {},
      onRetry: () {},
      onEnterEarly: () => entered = true,
    )));
    expect(find.text('Explore Quickies'), findsNothing);
    progress.cards = 6;
    progress.plan([]);
    await tester.pump();
    expect(find.text('Your first stories are ready. The remaining feeds will update in the background.'), findsOneWidget);
    await tester.ensureVisible(find.text('Explore Quickies'));
    await tester.tap(find.text('Explore Quickies'));
    expect(entered, isTrue);
  });

  test('Existing setup requires one preparation pass without losing interests', () async {
    final store = _Store();
    await store.put(
      Buckets.preferences,
      StoredDocument('reader', {
        'rssSetup': true,
        'rssRevision': 1,
        'rssInterests': ['World', 'Health'],
      }, DateTime.now()),
    );
    final prefs = ReaderSettings(store);
    addTearDown(prefs.dispose);
    await prefs.load();
    expect(prefs.needsPreparation, isTrue);
    await prefs.enterDuringPreparation();
    final reopened = ReaderSettings(store);
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.enteredDuringPreparation, isTrue);
    expect(reopened.visibleCategories, ['My Feed', 'World', 'Health']);
    await prefs.finishPreparation(['World']);
    expect(prefs.needsPreparation, isFalse);
    expect(prefs.enteredDuringPreparation, isFalse);
    expect(prefs.categories, ['My Feed', 'World', 'Health']);
    expect(prefs.visibleCategories, ['My Feed', 'World', 'Health']);
  });

  testWidgets(
    'First launch, offline recovery, preferences, refresh, swipes and reopening',
    (tester) async {
      tester.view.physicalSize = const Size(372, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _Store();
      final prefs = ReaderSettings(store);
      final assets = _Assets();
      var pending = Completer<void>();
      int attempts = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'example.org' && request.url.path == '/rss') {
          attempts++;
          await pending.future;
        }
        throw http.ClientException('Offline');
      });
      addTearDown(client.close);
      final net = DirectoryHttp(client);
      final published = PublishedAudio(net, store);
      final news = NewsController(
        NewsRepository(store, net, _Sources(net, assets, store)),
        PublishedReader(net, store),
      );
      addTearDown(news.dispose);
      final radio = RadioDirectory(net, store, assets, published);
      expect(await radio.selectedStations(),isEmpty);
      final session = QuickiesSession(
        store,
        prefs,
        news,
        _Player(),
        radio,
        SpokenDirectory(net, store, assets, published),
        DailyRepository(net, store, assets),
        const ResearchInstructions(''),
        const [
          NewsRegion('NS', 'Nova Scotia', 'CA'),
          NewsRegion('ON', 'Ontario', 'CA'),
        ],
        const AudioFilterOptions({}, {}),
      );
      prefs.addListener(
        () => news.configure(
          NewsSelection(
            scoped: true,
            imports:prefs.importsFor('CA'),chosenUrls:prefs.chosenFor('CA'),
            categories: prefs.categories,
            region: prefs.region,
            province: prefs.regionLabel,
            cities: prefs.cities,
          ),
          prefs.regionLabel,
          {},
        ),
      );
      Widget app() => QuickiesReader(
        session: session,
        platform: const MethodChannelPlatformServices(),
        navigator: GlobalKey<NavigatorState>(),
      );
      Future<void> tap(String label) async {
        await tester.tap(
          ['Audio', 'Profile'].contains(label)
              ? find.bySemanticsLabel(label)
              : find.text(label).first,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      Future<void> finish({String label = 'Get Started'}) async {
        for (
          int i = 0;
          i < 110 && (label == 'Back to Quickies'
              ? prefs.manualRefreshId != null
              : find.text(label).evaluate().isEmpty);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        await tester.pump(const Duration(seconds: 2));
        final enter = find.text(label);
        expect(enter, findsOneWidget);
        expect(
          tester.widgetList<FadeTransition>(
            find.ancestor(of: enter, matching: find.byType(FadeTransition)),
          ).every((transition) => transition.opacity.value > 0),
          isTrue,
        );
        await tap(label);
        await tester.pumpAndSettle();
        expect(find.byType(ExperienceScreen), findsNothing);
        if (label == 'Get Started') {
          expect(find.byType(DailyCard), findsOneWidget);
        } else {
          expect(find.text('Refresh Feed').hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }

      var agreedOnce = false;
      Future<void> confirmSources() async {
        if (agreedOnce) {
          expect(find.byType(CheckboxListTile), findsNothing);
          await tap('Download Selected Sources');
          return;
        }
        agreedOnce = true;
        final check = find.byType(CheckboxListTile);
        expect(tester.widget<CheckboxListTile>(check).value,isFalse);
        final button = find.widgetWithText(FilledButton, 'Download Selected Sources');
        expect(tester.widget<FilledButton>(button).onPressed,isNull);
        await tester.ensureVisible(check);
        await tester.pump();
        await tester.tap(check);
        await tester.pump();
        await tap('Download Selected Sources');
      }
      await tester.pumpWidget(app());
      await tap('Canada');
      await tap('Continue');
      await tap('Nova Scotia');
      expect(find.text('Halifax'), findsOneWidget);
      expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Halifax')).selected, isTrue);
      await tap('Continue');
      expect(attempts, 0);
      expect(find.text('Clear all'),findsOneWidget);
      await tap('Continue');
      expect(find.text('STEP 4 OF 5'), findsOneWidget);
      expect(find.text('News Briefs'), findsOneWidget);
      expect(find.text('Podcasts'), findsOneWidget);
      expect(find.text('Deselect All'), findsOneWidget);
      expect(find.text('Ready to explore. Enjoy Quikies!'), findsOneWidget);
      expect(prefs.importsFor('CA'),isEmpty);
      expect(prefs.audioChoices,isEmpty);
      await tap('News Sources');
      await tester.pump();
      expect(find.text('Deselect All'), findsOneWidget);
      await tap('News Sources');
      await tap('Deselect All');
      expect(find.text('0 selected'), findsOneWidget);
      await tap('Select All');
      await confirmSources();
      await tester.pump();
      expect(prefs.audioChoices['imports'], hasLength(audioImports.length));
      expect(find.text('Making it yours.'), findsOneWidget);
      final progress = tester.widget<ExperienceScreen>(find.byType(ExperienceScreen)).progress;
      expect(attempts, 1, reason: 'categories=${prefs.categories} cities=${prefs.cities} '
        'stage=${news.stage} failed=${progress.failed} plan=${progress.planned} '
        'total=${progress.total} stored=${store.data.keys}');
      expect(find.text('Bringing your neighbourhood closer.'), findsOneWidget);
      expect(find.byType(DailyCard), findsOneWidget);
      expect(Theme.of(tester.element(find.byType(DailyCard))).brightness, Brightness.dark);
      expect(find.text('Explore Quickies'), findsNothing);
      expect(prefs.needsPreparation, isTrue);
      pending.complete();
      await tester.pump();
      for (
        var i = 0;
        i < 48 && find.text('Welcome to Quickies.').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 130));
      }
      expect(find.text('Welcome to Quickies.'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      await finish();
      expect(attempts, 1, reason: 'Do not retry an offline connection in the same pass');
      expect(prefs.categories, ['My Feed', 'Local']);
      expect(prefs.visibleCategories, ['My Feed', 'Local']);
      expect(prefs.needsPreparation, isFalse);
    expect(prefs.enteredDuringPreparation, isFalse);
      expect(prefs.savedLocation?.city, 'Halifax');
      expect(find.text('World'), findsNothing);
      final completedAttempts = attempts;
      news.setReaderVisible(false);
      news.setReaderVisible(true);
      news.refreshIfStale();
      await tester.pump();
      expect(attempts, completedAttempts);
      final reopened = RadioDirectory(net, store, assets, published);
      final page = await reopened.search(
        const RadioFilter(),
        0,
        shouldFetchRemote: () => false,
      );
      expect(page.stations.map((row) => row.item.title), ['Toronto','Boston','Halifax']);
      final broader = await reopened.search(
        const RadioFilter(query: 'Halifax', language: 'English', languageCode: 'en'),
        0,
        shouldFetchRemote: () => false,
      );
      expect(broader.broadened, isTrue);
      expect(broader.stations.first.item.title, 'Halifax');
      await tap('Profile');
      for (final label in [
        prefs.darkReading ? 'Dark Theme' : 'Light Theme',
        'Saved Articles',
        'Change Region',
        'Dashboard',
        'Refresh Feed',
        'Support Quickies',
        'Support a Cause',
        'Share Quickies',
        'About Quickies',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (var i = 0; i < 4; i++) {
        final before = prefs.darkReading;
        await tap(before ? 'Dark Theme' : 'Light Theme');
        expect(prefs.darkReading, !before);
        final label = find.text(prefs.darkReading ? 'Dark Theme' : 'Light Theme');
        expect(Theme.of(tester.element(label)).brightness, Brightness.dark);
      }
      await tap('Support Quickies');
      await tester.pumpAndSettle();
      expect(find.text('Help keep Quickies independent.'),findsOneWidget);
      expect(find.text('Share Quickies'), findsOneWidget);
      expect(find.text('Tips unavailable.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('About Quickies'));
      await tester.pumpAndSettle();
      await tap('About Quickies');
      await tester.pumpAndSettle();
      expect(find.text('Data sources & credits'), findsOneWidget);
      expect(find.textContaining('Version '), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Support a Cause');
      await tester.pumpAndSettle();
      expect(find.text('Small acts. Big impact.'), findsOneWidget);
      expect(find.bySemanticsLabel('Audio').hitTestable(), findsOneWidget);
      expect(tester.widget<AppBar>(find.byType(AppBar)).scrolledUnderElevation, 0);
      await tap('Girls in Need');
      await tester.pumpAndSettle();
      expect(find.text('Plan International'), findsOneWidget);
      expect(find.text('Visit Official Website'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap('Profile');
      await tester.pumpAndSettle();
      await tap('Dashboard');
      await tap('Weather');
      expect(prefs.dailyEnabled('Weather'), isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Change Region');
      await tap('Continue');
      final city = find.widgetWithText(FilterChip, 'Halifax');
      expect(tester.widget<FilterChip>(city).selected, isTrue);
      await tester.tap(city);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(city).selected, isFalse);
      await tester.tap(city);
      await tester.pumpAndSettle();
      await tap('Continue');
      await tap('Continue');
      expect(find.text('Content Sources'), findsOneWidget);
      await confirmSources();
      expect(find.byType(ExperienceScreen), findsOneWidget);
      await finish();
      final revision = prefs.rssRevision;
      await tap('Profile');
      await tap('Refresh Feed');
      expect(find.byType(ExperienceScreen), findsOneWidget);
      expect(prefs.manualRefreshId, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Refresh Feed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await finish(label: 'Back to Quickies');
      expect(prefs.rssRevision, revision);
      expect(prefs.cities, ['Halifax']);
      expect(prefs.dailyEnabled('Weather'), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await prefs.load();
      await tester.pumpWidget(app());
      await tester.pump();
      expect(find.byType(ExperienceScreen), findsNothing);
      expect(find.byType(DailyCard), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await tester.dragFrom(const Offset(305, 380), const Offset(-290, 0));
        await tester.pumpAndSettle();
      }
      expect(find.text('World'), findsNothing);
      pending = Completer<void>();
      await tap('Profile');
      await tap('Refresh Feed');
      expect(find.byType(ExperienceScreen), findsOneWidget);
      expect(prefs.manualRefreshId, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Refresh Feed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(seconds: 3));
      final activeRequests = attempts;
      expect(find.text('Refreshing your feed'), findsOneWidget);
      expect(find.text('STEP 5 OF 5'), findsNothing);
      expect(find.byType(SetupRadioPreview), findsNothing);
      final refreshId = prefs.manualRefreshId;
      expect(refreshId, isNotNull);
      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump();
      expect(find.byType(ExperienceScreen), findsNothing);
      expect(prefs.manualRefreshId, refreshId);
      await tap('Refresh Feed');
      expect(prefs.manualRefreshId, refreshId);
      expect(attempts, activeRequests);
      await tap('Stop refresh');
      expect(prefs.manualRefreshId, isNull);
      expect(find.widgetWithText(FilledButton, 'Refresh Feed'), findsOneWidget);
      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump();
      expect(find.text('Refresh Feed').hitTestable(), findsOneWidget);
      pending.complete();
      await tester.pump();
      // An unfinished refresh previously intercepted Change Region and the
      // preparation guard could silently discard the save transition.
      pending = Completer<void>();
      await prefs.beginManualRefresh();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      await tester.pump();
      await tap('Profile');
      await tap('News Sources');
      await tester.pumpAndSettle();
      await tap('Continue');
      await confirmSources();
      expect(find.byType(ExperienceScreen), findsOneWidget);
      expect(prefs.manualRefreshId, isNull);
      expect(prefs.rssRevision, revision + 1);
      pending.complete();
      await finish();
      await tap('Audio');
      for (final (index, dx) in [
        (1, -290.0),
        (2, -290.0),
        (1, 290.0),
        (0, 290.0),
      ]) {
        await tester.dragFrom(const Offset(188, 360), Offset(dx, 0));
        await tester.pumpAndSettle();
        if (index == 0) {
          expect(find.byType(RadioScreen), findsOneWidget);
        } else {
          expect(
            tester.widget<SpokenScreen>(find.byType(SpokenScreen)).briefings,
            index == 1,
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
