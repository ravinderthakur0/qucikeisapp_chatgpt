import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/app/quickies_app.dart';
import 'package:quickies/app/tab_shell.dart';
import 'package:quickies/features/audio/presentation/playback_wave.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/features/news/data/news_repository.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/news/data/published_reader.dart';
import 'package:quickies/features/news/domain/reader_ranking.dart';
import 'package:quickies/features/news/domain/story_cluster.dart';
import 'package:quickies/features/news/presentation/news_controller.dart';
import 'package:quickies/features/news/presentation/news_screen.dart';

import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/features/settings/data/experience_preparation.dart';

class _Store extends Fake implements QuickiesStore {}

class _Ranking extends ReaderRanking {
  _Ranking(super.store);

  @override
  Future<void> record(NewsArticle article, ReaderSignal signal) async {}
}

class _News extends NewsController {
  _News(super.repository, super.published);

  late final _ranking = _Ranking(repository.store);

  @override
  ReaderRanking get ranking => _ranking;

  @override
  List<StoryCluster> section(String category) => switch (category) {
    'Canada' => [_story('first'), _story('second')],
    _ => [],
  };

  @override
  void viewed(String category, int index) {}

  @override
  void refreshIfStale() {}

  static final image = Uri.parse('https://example.org/artwork');

  static StoryCluster _story(String id) => StoryCluster(
    id,
    NewsArticle(
      id: id,
      headline: 'Canadian article $id',
      summary: '',
      publisher: 'Publisher',
      category: 'Canada',
      url: Uri.parse('https://example.org/$id'),
      publishedAt: DateTime.utc(2026),
      imageUrl: image,
    ),
    [],
  );
}

void main() {
  testWidgets('audio panel stays in Audio while playback status follows every tab', (tester) async {
    final playing = ValueNotifier(false);
    addTearDown(playing.dispose);
    await tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: TabShell(
        audio: const SizedBox(), news: const SizedBox(), profile: const SizedBox(),
        audioPlaying: playing, playerBar: const Text('Player panel'),
      ),
    )));
    expect(find.text('Player panel'), findsNothing);
    playing.value = true;
    await tester.pump();
    expect(find.byType(PlaybackWave), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.tap(find.byType(PlaybackWave));
    await tester.pump();
    expect(find.text('Player panel'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pump();
    expect(find.text('Player panel'), findsNothing);
    expect(find.byType(PlaybackWave), findsOneWidget);
    playing.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackWave), findsNothing);
    expect(find.byIcon(Icons.radio_outlined), findsOneWidget);
  });

  testWidgets('opens the feed and moves between the three destinations', (WidgetTester tester) async {
    await tester.pumpWidget(const QuickiesApp(
      news: Text('Feed content'),
      audio: Text('Audio content'),
      profile: Text('Profile content'),
    ));
    expect(find.text('Feed content'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Audio'));
    await tester.pump();
    expect(find.text('Audio content'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pump();
    expect(find.text('Profile content'), findsOneWidget);
  });

  testWidgets('Android Back pops inner routes before confirming exit', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(QuickiesApp(navigatorKey: navigator));
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Details'))),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
    expect(find.text('Exit Quickies?'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Exit Quickies?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('Exit Quickies?'), findsNothing);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('Feed card updates live and offers retry only after a failure', (tester) async {
    final store = _Store();
    final client = MockClient((_) async => http.Response('', 503));
    addTearDown(client.close);
    final httpClient = BoundedHttp(client);
    final news = _News(
      NewsRepository(store, httpClient, NewsSources(httpClient, rootBundle, store)),
      PublishedReader(httpClient, store),
    );
    addTearDown(news.dispose);
    final progress = ExperiencePreparation(['Local']);
    addTearDown(progress.dispose);
    var retries = 0;
    Widget view(ExperiencePreparation? current) => MaterialApp(
      home: Scaffold(body: NewsScreen(
        controller: news,
        platform: const MethodChannelPlatformServices(),
        categories: const ['My Feed'],
        onChooseRegion: () {},
        preparation: current,
        onRetryPreparation: () => retries++,
      )),
    );
    await tester.pumpWidget(view(progress));
    expect(find.text('0% synchronized'), findsOneWidget);
    progress.plan([NewsSource(
      id: 'local', publisher: 'Example', url: Uri.parse('https://example.com/feed'), category: 'Local',
    )]);
    progress.finished('Local', failed: false);
    await tester.pump();
    expect(find.text('25% synchronized'), findsOneWidget);
    progress.fail();
    await tester.pumpAndSettle();
    expect(find.text('25% synchronized'), findsNothing);
    await tester.tap(find.text('Retry feed update'));
    expect(retries, 1);
    final resumed = ExperiencePreparation(['Local']);
    addTearDown(resumed.dispose);
    await tester.pumpWidget(view(resumed));
    expect(find.text('0% synchronized'), findsOneWidget);
    expect(find.text('Retry feed update'), findsNothing);
    await tester.pumpWidget(view(null));
    expect(find.text('Feed update interrupted'), findsNothing);
  });

  testWidgets('Home restores the last article then opens the dashboard', (
    tester,
  ) async {
    final store = _Store();
    final client = MockClient((_) async => http.Response('', 503));
    final network = BoundedHttp(client);
    final news = _News(
      NewsRepository(store, network, NewsSources(network, rootBundle, store)),
      PublishedReader(network, store),
    );
    addTearDown(client.close);
    addTearDown(news.dispose);
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const ui.Color(0xFFA71313), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final frame = await picture.toImage(160, 100);
      final bytes = (await frame.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      final images = news.repository.images;
      await images.save(_News.image, bytes);
      await images.warm(_News.image);
      frame.dispose();
      picture.dispose();
    });
    final reader = GlobalKey<NewsScreenState>();
    await tester.pumpWidget(
      QuickiesApp(
        news: NewsScreen(
          key: reader,
          controller: news,
          platform: const MethodChannelPlatformServices(),
          categories: const ['My Feed', 'Canada'],
          onChooseRegion: () {},
          dailyIntro: (_, _, _) => const Text('Dashboard content'),
        ),
        audio: const Text('Audio content'),
        profile: const Text('Profile content'),
        onHomePressed: (reselected) => reader.currentState?.openHome(reselected),
      ),
    );

    await tester.tap(find.text('Canada'));
    await tester.pumpAndSettle();
    final pager = tester.widget<PageView>(
      find.byKey(const PageStorageKey<String>('reader:Canada')),
    );
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    final article = find.text('Canadian article second');
    final home = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'My Feed',
    );
    final dashboard = find.text('Dashboard content');
    expect(article.hitTestable(), findsOneWidget);
    for (final tab in ['Audio', 'Profile']) {
      await tester.tap(find.bySemanticsLabel(tab));
      await tester.pumpAndSettle();
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect(article.hitTestable(), findsOneWidget);
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect(dashboard.hitTestable(), findsOneWidget);
    }
  });

}
