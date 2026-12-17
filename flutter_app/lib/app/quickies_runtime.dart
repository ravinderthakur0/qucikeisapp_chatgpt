import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../core/data/bounded_http.dart';
import '../core/data/quickies_store.dart';
import '../core/data/legacy_import.dart';
import '../core/models/news_article.dart';
import '../core/platform/mobile_services.dart';
import '../core/widgets/cached_artwork.dart';
import '../core/platform/platform_services.dart';
import '../features/audio/data/audio_catalogue_db.dart';
import '../features/audio/data/published_audio.dart';
import '../features/audio/data/quickies_audio_handler.dart';
import '../features/audio/data/radio_directory.dart';
import '../features/audio/data/spoken_directory.dart';
import '../features/audio/presentation/audio_shell.dart';
import '../features/audio/domain/audio_filter_options.dart';
import '../features/daily/data/daily_repository.dart';
import '../features/daily/presentation/daily_card.dart';
import '../features/news/data/news_repository.dart';
import '../features/news/data/news_sources.dart';
import '../features/news/data/published_reader.dart';
import '../features/news/domain/article_links.dart';
import '../features/news/presentation/news_controller.dart';
import '../features/news/presentation/news_screen.dart';
import '../features/research/data/research_prompt.dart';
import '../features/research/presentation/research_button.dart';
import '../features/settings/data/reader_settings.dart';
import '../features/settings/presentation/profile_screen.dart';
import 'quickies_app.dart';

class QuickiesRuntime extends StatefulWidget {
  const QuickiesRuntime({super.key});

  @override
  State<QuickiesRuntime> createState() => _QuickiesRuntimeState();
}

class _QuickiesRuntimeState extends State<QuickiesRuntime> with WidgetsBindingObserver {
  final http.Client _client = http.Client();
  final AppLinks _links = AppLinks();
  final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();
  final MobilePlatformServices _platform = MobilePlatformServices();
  late Future<QuickiesSession> _future = _open();
  StreamSubscription<Uri>? _linkSubscription;
  NewsArticle? _pendingLink;
  bool _announcementOpen = false;
  QuickiesSession? _loaded;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _linkSubscription = _links.uriLinkStream.listen(_receiveLink, onError: (Object _) {});
    unawaited(_links.getInitialLink().then((Uri? uri) {
      if (uri != null && _pendingLink == null) _receiveLink(uri);
    }, onError: (Object _) {}));
  }

  void _receiveLink(Uri uri) {
    final NewsArticle? article = readArticleUri(uri);
    if (!mounted || article == null) return;
    _pendingLink = article;
    _showPendingArticle();
  }

  void _showPendingArticle() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final NavigatorState? navigator = _navigator.currentState;
      final NewsArticle? link = _pendingLink;
      final QuickiesSession? session = _loaded;
      if (!mounted || navigator == null || link == null || session == null) return;
      _pendingLink = null;
      final NewsArticle article = (session.news.state.value ?? <NewsArticle>[])
          .where((NewsArticle item) => item.id == link.id).firstOrNull ?? link;
      unawaited(navigator.push<void>(MaterialPageRoute<void>(builder: (BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Shared article')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (article.imageUrl case final Uri image)
              CachedArtwork(url: image, fallback: const SizedBox.shrink()),
            Text(article.headline, style: Theme.of(context).textTheme.headlineSmall),
            if (article.summary.isNotEmpty) Text(article.summary),
            ListTile(
              title: Text(article.publisher),
              trailing: const Icon(Icons.open_in_new),
              onTap: () async {
                try {
                  await _platform.openLink(article.url);
                } on Exception {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Could not open the original article.')),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ))));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<QuickiesSession> _open() async {
    final QuickiesStore store = await QuickiesStore.open();
    final BoundedHttp network = BoundedHttp(_client);
    try {
      await LegacyImport(store, _platform).copyExistingData();
    } on Exception catch (error) {
      debugPrint('Legacy import deferred: ${error.runtimeType}');
    }
    final ReaderSettings settings = ReaderSettings(store);
    await settings.load();
    final NewsController news = NewsController(
      NewsRepository(store, network, NewsSources(network, rootBundle, store)),
      PublishedReader(network, store),
    );
    final List<NewsRegion> regions = await NewsRegion.all(rootBundle);
    news.region = settings.region;
    news.regionLabel = settings.regionLabel ??
        regions.where((NewsRegion place) => place.code == settings.region).firstOrNull?.label;
    news.additionalRegions = selectedRegionalLabels(settings, regions);
    news.hidden = settings.hiddenArticles.toSet();
    await news.load();
    final QuickiesAudioHandler player = await QuickiesAudioHandler.start(store, beforePlay: _platform.stopReading);
    final PublishedAudio audioConfig = PublishedAudio(network, store);
    final AudioFilterOptions audioFilters = await AudioFilterOptions.load(rootBundle);
    final AudioCatalogueDb? audioDb = await AudioCatalogueDb.openBundled(rootBundle);
    final QuickiesSession session = QuickiesSession(
      store, settings, news, player,
      RadioDirectory(network, store, rootBundle, audioConfig, catalogueDb: audioDb, filters: audioFilters),
      SpokenDirectory(network, store, rootBundle, audioConfig, catalogueDb: audioDb, filters: audioFilters),
      DailyRepository(network, store, rootBundle),
      await ResearchInstructions.load(rootBundle), regions, audioFilters,
    );
    _loaded = session;
    news.addListener(_maybeShowAnnouncement);
    _showPendingArticle();
    unawaited(news.refresh());
    _schedule();
    return session;
  }

  void _maybeShowAnnouncement() {
    final QuickiesSession? session = _loaded;
    final BuildContext? context = _navigator.currentContext;
    if (session == null || context == null || !mounted || _announcementOpen ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final ReaderAnnouncement? item = session.news.announcements.where(
      (ReaderAnnouncement value) => !session.settings.dismissedAnnouncements.contains(value.id),
    ).firstOrNull;
    if (item == null) return;
    _announcementOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || !context.mounted) return;
        await showDialog<void>(context: context, builder: (BuildContext dialog) => AlertDialog(
          title: Text(item.title),
          content: SingleChildScrollView(child: Text(item.summary)),
          actions: <Widget>[TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Dismiss'))],
        ));
        if (mounted) await session.settings.dismissAnnouncement(item.id);
      } finally {
        _announcementOpen = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _schedule() {
    _refresh?.cancel();
    _refresh = Timer.periodic(const Duration(minutes: 15), (_) {
      final QuickiesSession? session = _loaded;
      if (session != null) unawaited(session.news.refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
      _maybeShowAnnouncement();
    } else {
      _refresh?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    unawaited(_linkSubscription?.cancel());
    unawaited(_platform.stopReading().onError<Object>((_, _) {}));
    _client.close();
    final QuickiesSession? session = _loaded;
    if (session != null) {
      session.news.dispose();
      session.settings.dispose();
      unawaited(session.player.close().whenComplete(() async {
        await session.news.ranking.flush();
        await session.store.database.close();
      }));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<QuickiesSession>(
    future: _future,
    builder: (BuildContext context, AsyncSnapshot<QuickiesSession> snapshot) {
      final QuickiesSession? session = snapshot.data;
      if (session != null) return _Reader(session: session, platform: _platform, navigator: _navigator);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(
          child: snapshot.hasError
              ? Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  const Text('Quickies could not start.'),
                  TextButton(onPressed: () => setState(() => _future = _open()), child: const Text('Try again')),
                ])
              : const CircularProgressIndicator(),
        )),
      );
    },
  );
}

class QuickiesSession {
  const QuickiesSession(this.store, this.settings, this.news, this.player, this.radio, this.spoken, this.daily, this.research, this.regions, this.audioFilters);

  final QuickiesStore store;
  final ReaderSettings settings;
  final NewsController news;
  final QuickiesAudioHandler player;
  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final DailyRepository daily;
  final ResearchInstructions research;
  final List<NewsRegion> regions;
  final AudioFilterOptions audioFilters;
}

class _Reader extends StatelessWidget {
  const _Reader({required this.session, required this.platform, required this.navigator});

  final QuickiesSession session;
  final PlatformServices platform;
  final GlobalKey<NavigatorState> navigator;

  @override
  Widget build(BuildContext context) {
    final ReaderSettings settings = session.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (BuildContext context, Widget? _) => QuickiesApp(
        navigatorKey: navigator,
        news: Builder(builder: (BuildContext context) => NewsScreen(
          controller: session.news,
          platform: platform,
          readingDark: settings.darkReading,
          beforeNarration: session.player.pause,
          categories: settings.categories,
          onChooseRegion: () => showRegionPicker(context, session.regions, settings, session.news, platform),
          onHide: (article) => unawaited(settings.hideArticle(article.id)),
          dailyIntro: (_, next, read) => DailyCard(
            repository: session.daily, settings: settings, platform: platform,
            briefings: session.spoken, audio: session.player, localStories: session.news.section('Local'),
            onRead: read, onContinue: next,
          ),
          researchButton: (_, story, visible) => ResearchButton(
            story: story, instructions: session.research, platform: platform, visible: visible,
            custom: settings.research, remoteMaster: session.news.remoteResearch,
          ),
        )),
        audio: QuickiesAudioScreen(radio: session.radio, spoken: session.spoken, player: session.player, filters: session.audioFilters),
        profile: ProfileScreen(settings: settings, news: session.news, regions: session.regions, platform: platform),
        miniPlayer: QuickiesMiniPlayer(player: session.player),
      ),
    );
  }
}
