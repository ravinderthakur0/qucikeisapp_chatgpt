import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';


import 'package:app_links/app_links.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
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
import '../core/theme/quickies_theme.dart';
import '../features/audio/data/published_audio.dart';
import '../features/audio/data/quickies_audio_handler.dart';
import '../features/audio/data/radio_directory.dart';
import '../features/audio/data/spoken_directory.dart';
import '../features/audio/presentation/audio_shell.dart';
import '../features/audio/domain/audio_filter_options.dart';
import '../features/daily/data/daily_repository.dart';
import '../features/daily/presentation/daily_card.dart';
import '../features/news/data/news_repository.dart';
import '../features/news/ads/demo_feed_ad.dart';
import '../features/news/data/news_sources.dart';
import '../features/news/data/rss_health.dart';
import '../features/news/data/rss_revision_sync.dart';
import '../features/news/data/published_reader.dart';
import '../features/news/domain/article_links.dart';
import '../features/news/presentation/news_controller.dart';
import '../features/news/presentation/news_screen.dart';
import '../features/research/data/research_prompt.dart';
import '../features/research/presentation/research_button.dart';
import '../features/settings/data/reader_settings.dart';
import '../features/settings/data/community_catalogue.dart';
import '../features/settings/data/source_choices.dart';
import '../features/settings/presentation/profile_screen.dart';
import '../features/settings/presentation/rss_setup.dart';
import '../features/settings/presentation/experience_screen.dart';
import '../features/settings/presentation/setup_radio_preview.dart';
import '../features/settings/data/experience_preparation.dart';
import '../features/settings/data/support_store.dart';
import '../features/settings/data/setup_scan.dart';

import 'quickies_app.dart';
import 'tab_shell.dart';

class QuickiesRuntime extends StatefulWidget {
  const QuickiesRuntime({super.key, this.openStore = QuickiesStore.open});

  final Future<QuickiesStore> Function() openStore;

  @override
  State<QuickiesRuntime> createState() => _QuickiesRuntimeState();
}

class _QuickiesRuntimeState extends State<QuickiesRuntime>
    with WidgetsBindingObserver {
  final http.Client _client = http.Client();
  final AppLinks _links = AppLinks();
  final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();
  final MobilePlatformServices _platform = MobilePlatformServices();
  late Future<QuickiesSession> _future = _open();
  StreamSubscription<Uri>? _linkSubscription;
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool? _online;

  void _networkChanged(List<ConnectivityResult> links) {
    final online = links.any((link) => link != ConnectivityResult.none);
    final restored = online && _online == false;
    _online = online;
    if (!mounted) return;
    final session = _loaded;
    if (session == null) return;
    unawaited(session.player.networkChanged(online).onError<Object>((_, _) {}));
    if (!restored || !session.settings.setupComplete) return;
    unawaited(session.news.networkRestored().onError<Object>((_, _) {}));
    unawaited(_rssSync?.resume().onError<Object>((_, _) {}));
  }
  RssRevisionSync? _rssSync;
  NewsArticle? _pendingLink;
  bool _announcementOpen = false;
  QuickiesSession? _loaded;
  bool _detecting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      _networkChanged, onError: (Object _) {},
    );
    unawaited(_connectivity.checkConnectivity().then((links) {
      if (_online == null && mounted) _networkChanged(links);
    }, onError: (Object _) {}));
    _linkSubscription = _links.uriLinkStream.listen(
      _receiveLink,
      onError: (Object _) {},
    );
    unawaited(
      _links.getInitialLink().then((Uri? uri) {
        if (uri != null && _pendingLink == null) _receiveLink(uri);
      }, onError: (Object _) {}),
    );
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
      if (!mounted || navigator == null || link == null || session == null) {
        return;
      }
      _pendingLink = null;
      final NewsArticle article =
          (session.news.state.value ?? <NewsArticle>[])
              .where((NewsArticle item) => item.id == link.id)
              .firstOrNull ??
          link;
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext context) => Scaffold(
              appBar: AppBar(title: const Text('Shared article')),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  if (article.imageUrl case final Uri image)
                    CachedArtwork(
                      url: image,
                      fallback: const SizedBox.shrink(),
                    ),
                  Text(
                    article.headline,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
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
                            const SnackBar(
                              content: Text(
                                'Could not open the original article.',
                              ),
                            ),
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<QuickiesSession> _open() => tech.run(Op.startup, _initialize);

  Future<T> _readStartup<T>(Op op, Future<T> Function() read) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await read();
      } on Object catch (error, stack) {
        tech.event(op, source: Origin.cache, error: error, stack: stack, attempt: attempt);
        if (attempt >= 2 || !RegExp('busy|locked', caseSensitive: false)
            .hasMatch(error.toString())) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  }

  Future<QuickiesSession> _initialize() async {
    final store = await _readStartup(Op.databaseOpen, () =>
        widget.openStore().timeout(const Duration(seconds: 9)));
    final BoundedHttp network = BoundedHttp(_client);
    try {
      await LegacyImport(store, _platform).copyExistingData().timeout(const Duration(seconds: 10));
    } on Object catch (error) {
      debugPrint('Legacy import deferred: ${error.runtimeType}');
    }
    final ReaderSettings settings = ReaderSettings(store);
    await _readStartup(Op.databaseRead, () =>
        settings.load(newsOnly: true).timeout(const Duration(seconds: 12)));

    final health = RssHealth(store, network)..country = settings.country;
    final NewsController news = NewsController(
      NewsRepository(store, network, NewsSources(network, rootBundle, store, health: health), imageDatabasePath: store.database.path),
      PublishedReader(network, store),
    );
    final results = await (
      NewsRegion.all(rootBundle),
      AudioFilterOptions.load(rootBundle),
      ResearchInstructions.load(rootBundle),
    ).wait.timeout(const Duration(seconds: 8));
    final (
      List<NewsRegion> regions,
      AudioFilterOptions audioFilters,
      ResearchInstructions research,
    ) = results;
    void configureNews() {
      health.country = settings.country;
      final Map<String, String> following = selectedRegionalLabels(
        settings,
        regions,
      );
      news.configure(
        NewsSelection(
          chosenUrls: settings.chosenFor(settings.country),
          imports: settings.importsFor(settings.country),
          revision: settings.rssRevision,
          country: settings.country,
          scoped: settings.setupComplete,
          province: settings.regionLabel,
          cities: settings.cities,
          region: settings.region,
          city: settings.city,
          categories: settings.categories,
          following: following.keys,
        ),
        settings.regionLabel ??
            regions
                .where((item) => item.code == settings.region)
                .firstOrNull
                ?.label,
        following,
      );
    }

    final sources = news.repository.sources;
    sources.onCatalogue = settings.updateCatalogue;
    if (!mounted) throw StateError('Reader closed');
    if (settings.setupComplete) {
      final country = settings.country;
      final revision = settings.rssRevision;
      unawaited(sources.priorityRows(country, localOnly: true).then<void>((rows) {
        if (mounted && settings.country == country && settings.rssRevision == revision) {
          settings.updateCatalogue(country, rows);
        }
      }).onError<Object>((error, stack) {
        tech.event(Op.catalogue, source: Origin.cache, error: error, stack: stack);
      }));
    }
    configureNews();
    if (settings.feedPreparedAt case final DateTime prepared) {
      news.holdPreparedFeed(prepared);
    }
    news.hidden = settings.hiddenArticles.toSet();
    var revision = settings.rssRevision;
    NewsSelection previous = news.selection;
    settings.addListener(() {
      configureNews();
      final NewsSelection next = news.selection;
      final bool changed =
          previous.scoped != next.scoped ||
          !listEquals(previous.cities, next.cities) ||
          previous.country != next.country ||
          previous.region != next.region ||
          previous.city != next.city ||
          !listEquals(previous.categories, next.categories) ||
          !setEquals(previous.following.toSet(), next.following.toSet());
      previous = next;
      final setupChanged = revision != settings.rssRevision;
      revision = settings.rssRevision;
      if (changed && settings.setupComplete) {
        if (!setupChanged) unawaited(news.refresh());
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _showPendingArticle(),
        );
      }
    });
    final player = QuickiesAudioHandler(store, beforePlay: _platform.stopReading, health: health);
    unawaited(player.connect());
    if (_online == false) unawaited(player.networkChanged(false));
    final restored = news.load().onError<Object>((error, stack) {
      tech.event(Op.databaseRead, source: Origin.cache, error: error, stack: stack);
    });
    final audioReady = settings.restoreAudio();
    final PublishedAudio audioConfig = PublishedAudio(network, store);
    void syncAudio(){
      if (settings.audioPending) return;
      final before=audioConfig.loaded;
      audioConfig.setLocation(settings.audioChoices,settings.country,settings.audioCities,settings.regionLabel);
      if(!identical(before,audioConfig.loaded)) unawaited(audioConfig.loadRadioBlocks());
    }
    audioConfig.loaded = audioReady.then((_) async {
      if (!mounted) return;
      audioConfig.loaded = Future<void>.value();
      syncAudio();
      settings.addListener(syncAudio);
      await audioConfig.loaded;
      if (mounted && settings.audioPending) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (mounted) await _retryAudio(settings);
      }
    });
    final QuickiesSession session = QuickiesSession(
      store,
      settings,
      news,
      player,
      RadioDirectory(
        network,
        store,
        rootBundle,
        audioConfig,
        filters: audioFilters,
        health: health,
      ),
      SpokenDirectory(
        network,
        store,
        rootBundle,
        audioConfig,
        filters: audioFilters,
        health: health,
      ),
      DailyRepository(network, store, rootBundle),
      research,
      regions,
      audioFilters,
    );

    bool checking = false;
    DateTime? lastCheck;
    news.afterRefresh = () {
      if (!mounted || checking || _online == false || !settings.setupComplete ||
          settings.needsPreparation ||
          lastCheck != null && DateTime.now().difference(lastCheck!) < const Duration(hours: 1)) {
        return;
      }
      checking = true;
      lastCheck = DateTime.now();
      unawaited(CommunityCatalogue(network, store).synchronize(settings).then<void>((changed) {
        if (changed && mounted) news.catalogueChanged();
      }).onError<Object>((error, stack) {
        tech.event(Op.catalogue, error: error, stack: stack);
      }).whenComplete(() => checking = false));
    };
    _loaded = session;
    final rssSync = _rssSync = RssRevisionSync(settings, sources, news.catalogueChanged);
    unawaited(rssSync.start());
    if (RssHealth.enabled) unawaited(health.flush());
    news.addListener(_maybeShowAnnouncement);
    if (!settings.setupComplete || settings.needsPreparation) return session;
    _showPendingArticle();
    final bool needsInitialLocation =
        !settings.usesManualLocation && settings.savedLocation == null;
    if (needsInitialLocation) news.setIdentifyingRegion(true);
    // Start the default or saved feed even while Android asks about location.
    // A newly detected country invalidates this request through settings.
    if (settings.manualRefreshId == null) {
      unawaited(restored.then((_) {
        if (!mounted || settings.needsPreparation || settings.manualRefreshId != null) return;
        unawaited(news.refresh());
        unawaited(news.recoverFirstImages().onError<Object>((_, _) {}));
      }));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _detectLocation();
      } finally {
        if (mounted && needsInitialLocation) news.setIdentifyingRegion(false);
      }
    });
    return session;
  }

  Future<void> _retryAudio(ReaderSettings settings) async {
    if (!settings.audioPending) return;
    await settings.restoreAudio();
    if (mounted && !settings.audioPending) settings.publishAudioRecovery();
  }

  void _maybeShowAnnouncement() {
    final QuickiesSession? session = _loaded;
    final BuildContext? context = _navigator.currentContext;
    if (session == null ||
        context == null ||
        !mounted ||
        _announcementOpen ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final ReaderAnnouncement? item = session.news.announcements
        .where(
          (ReaderAnnouncement value) =>
              !session.settings.dismissedAnnouncements.contains(value.id),
        )
        .firstOrNull;
    if (item == null) return;
    _announcementOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || !context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (BuildContext dialog) => AlertDialog(
            title: Text(item.title),
            content: SingleChildScrollView(child: Text(item.summary)),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        );
        if (mounted) await session.settings.dismissAnnouncement(item.id);
      } finally {
        _announcementOpen = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _detectLocation() async {
    final QuickiesSession? session = _loaded;
    if (session == null ||
        !mounted ||
        _detecting ||
        session.settings.usesManualLocation ||
        session.settings.locationFresh &&
            session.settings.savedLocation != null) {
      return;
    }
    _detecting = true;
    try {
      final LocationReading? location = await _platform.foregroundLocation(
        requestPermission: false,
      );
      if (!mounted || location == null || session.settings.usesManualLocation) {
        return;
      }
      final NewsRegion? match = NewsRegion.detected(
        session.regions,
        location.country,
        location.region,
      );
      if (match != null) {
        await session.settings.chooseRegion(
          match,
          automatic: true,
          location: location,
        );
      }
    } on Exception {
      // Manual selection stays available when location cannot be read.
    } finally {
      _detecting = false;
    }
  }

  @override
  void didHaveMemoryPressure() {
    _loaded?.news.repository.memoryPressure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(tech.flush());
    if (state == AppLifecycleState.resumed) {
      unawaited(_connectivity.checkConnectivity().then(
        _networkChanged, onError: (Object _) {},
      ));
      _loaded?.player.visibility.revisit();
      _maybeShowAnnouncement();
      if (_loaded?.settings.setupComplete != true ||
          _loaded?.settings.needsPreparation == true) {
        return;
      }
      unawaited(_rssSync?.resume().onError<Object>((_, _) {}));
      if (RssHealth.enabled) unawaited(_loaded?.news.repository.sources.health?.flush());
      _loaded?.news.refreshIfStale();
      unawaited(_retryAudio(_loaded!.settings));
      unawaited(_detectLocation());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rssSync?.dispose();
    unawaited(_linkSubscription?.cancel());
    unawaited(_connectivitySubscription?.cancel());
    unawaited(_platform.stopReading().onError<Object>((_, _) {}));
    _client.close();
    final QuickiesSession? session = _loaded;
    if (session != null) {
      session.news.dispose();
      session.settings.dispose();
      unawaited(
        session.player.close().whenComplete(() async {
          await session.news.ranking.flush();
          await session.store.database.close();
        }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<QuickiesSession>(
    future: _future,
    builder: (BuildContext context, AsyncSnapshot<QuickiesSession> snapshot) {
      final QuickiesSession? session = snapshot.data;
      if (session != null) {
        return QuickiesReader(
          session: session,
          platform: _platform,
          navigator: _navigator,
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: quickiesTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Quickies', style: TextStyle(
                  fontFamily: 'Fraunces', fontSize: 32, fontWeight: FontWeight.bold,
                )),
                const SizedBox(height: 16),
                if (snapshot.connectionState == ConnectionState.done && snapshot.hasError) ...[
                  const Text('Could not open your saved data.'),
                  TextButton(
                    onPressed: () {
                      final retry = _open();
                      setState(() {
                        _future = retry;
                      });
                    },
                    child: const Text('Try again'),
                  ),
                ] else
                  const SizedBox.square(dimension: 24, child: CircularProgressIndicator(
                    color: QuickiesColors.active, strokeWidth: 2,
                  )),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class QuickiesSession {
  const QuickiesSession(
    this.store,
    this.settings,
    this.news,
    this.player,
    this.radio,
    this.spoken,
    this.daily,
    this.research,
    this.regions,
    this.audioFilters,
  );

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

class QuickiesReader extends StatefulWidget {
  const QuickiesReader({
    super.key,
    required this.session,
    required this.platform,
    required this.navigator,
  });

  final QuickiesSession session;
  final PlatformServices platform;
  final GlobalKey<NavigatorState> navigator;

  @override
  State<QuickiesReader> createState() => _ReaderState();
}

class _ReaderState extends State<QuickiesReader> {
  final _news = GlobalKey<NewsScreenState>();
  bool _editing = false;
  bool _manageSources = false;
  final _messages = GlobalKey<ScaffoldMessengerState>();
  bool _showPreparation = true;
  bool _startingRefresh = false;
  bool _manualIdle = false;
  bool _inAudio = false;
  late final SupportStore _billing;
  int? _manualRefreshId;
  bool _viewingSync = false;

  int _homeRevision = 0;
  ExperiencePreparation? _preparation;
  SetupScan? _scan;
  SetupScan _newScan() => SetupScan(widget.session.news.repository, widget.session.settings.rssRevision + 1);


  @override
  void initState() {
    super.initState();
    _billing = SupportStore(widget.session.news.repository.http)..start();
    final settings = widget.session.settings;
    _editing=settings.needsSourceReview;
    if (!settings.setupComplete || _editing) _scan = _newScan();
    if (settings.needsPreparation) {
      // A saved setup can open immediately. Resume its receipts in the reader,
      // even if the process was killed before early entry was available.
      _showPreparation = false;
      final progress = ExperiencePreparation(settings.categories.skip(1));
      _preparation = progress;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _preparation == progress) _runPreparation(progress, force: false);
      });
    } else if (settings.manualRefreshId case final int id) {
      _startManual(id, show: false);
    }
  }

  void _startManual(int id, {required bool show}) {
    final progress = ExperiencePreparation(widget.session.settings.categories.skip(1));
    _manualRefreshId = id;
    _preparation = progress;
    _showPreparation = show;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _preparation == progress) _runPreparation(progress, force: true);
    });
  }

  Future<void> _refreshFeed() async {
    if (_startingRefresh) return;
    if (_preparation != null) {
      if (_showPreparation && _viewingSync) return;
      tech.event(Op.sync, stage: Stage.joined);
      setState(() {
        _viewingSync = true;
        _showPreparation = true;
      });
      return;
    }
    setState(() {
      _manualIdle = true;
      _showPreparation = true;
      _preparation = ExperiencePreparation(widget.session.settings.categories.skip(1));
    });
  }

  Future<void> _toggleRefresh() async {
    if (_startingRefresh) return;
    final previous = _preparation;
    final running = _manualRefreshId;
    setState(() => _startingRefresh = true);
    try {
      if (running != null) {
        previous?.cancel();
        widget.session.news.stopManualRefresh();
        await widget.session.settings.stopManualRefresh(running);
        if (!mounted || _preparation != previous) return;
        setState(() {
          _manualRefreshId = null;
          _viewingSync = false;
          _manualIdle = true;
          _preparation = ExperiencePreparation(widget.session.settings.categories.skip(1));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
        return;
      }
      await widget.session.settings.beginManualRefresh();
      if (!mounted) return;
      final id = widget.session.settings.manualRefreshId;
      if (id != null) {
        setState(() {
          _manualIdle = false;
          _startManual(id, show: true);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
      }
    } on Object catch (error, stack) {
      tech.event(Op.sync, error: error, stack: stack);
      if (mounted) {
        _messages.currentState?.showSnackBar(const SnackBar(content: Text('Could not save refresh status. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _startingRefresh = false);
    }
  }

  Future<void> _enterEarly() async {
    final progress = _preparation;
    if (progress == null || progress.ready || progress.cards < 6) return;
    if (!_showPreparation) return;
    setState(() => _showPreparation = false);
    try {
      await widget.session.settings.enterDuringPreparation();
    } on Exception {
      if (mounted && _preparation == progress) setState(() => _showPreparation = true);
    }
  }

  void _closePreparation() {
    final progress = _preparation;
    if (_startingRefresh) return;
    if ((_manualRefreshId != null || _viewingSync) && progress?.ready != true) {
      setState(() => _showPreparation = false);
      return;
    }
    setState(() {
      _preparation = null;
      _manualIdle = false;
      _viewingSync = false;
      _manualRefreshId = null;
      _showPreparation = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => progress?.dispose());
  }

  void _edit({bool sources=false}) {
    tech.event(Op.menu);
    setState(() {
      _scan?.dispose();
      _scan = _newScan();
      _editing = true;
      _manageSources = sources;
    });
  }

  void _prepare({bool force = false}) {
    final previous = _preparation;
    _viewingSync = false;
    _manualRefreshId = null;
    previous?.dispose();
    final progress = ExperiencePreparation(widget.session.settings.categories.skip(1));
    setState(() {
      _editing = false;
      _showPreparation = true;
      _homeRevision++;
      _preparation = progress;
    });
    final early = _scan;
    _scan = null;
    if (early != null) progress.seed(early);
    _runPreparation(progress, force: force, earlyScan: early);
  }

  Future<void> _restoreSetup() async {
    final failed = _preparation;
    if (failed?.failed != true) return;
    try {
      await widget.session.settings.restoreSetup();
      if (mounted && _preparation == failed) {
        _closePreparation();
        unawaited(widget.session.news.refresh());
      }
    } on Object {
      _messages.currentState?.showSnackBar(const SnackBar(content: Text('Could not restore. Retry.')));
    }
  }

  void _retryPreparation({bool automatic = false}) {
    final failed = _preparation;
    if (failed?.failed != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => failed?.dispose());
    if (automatic) {
      final progress = ExperiencePreparation(widget.session.settings.categories.skip(1));
      setState(() => _preparation = progress);
      _runPreparation(progress, force: false, allowRetry: false);
    } else if (_manualRefreshId case final int id) {
      setState(() => _startManual(id, show: true));
    } else if (_showPreparation) {
      _preparation = null;
      _prepare(force: true);
    } else {
      final progress = ExperiencePreparation(widget.session.settings.categories.skip(1));
      setState(() => _preparation = progress);
      _runPreparation(progress, force: true);
    }
  }

  void _scheduleRetry(ExperiencePreparation failed) {
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _preparation == failed && !_editing) {
        _retryPreparation(automatic: true);
      }
    });
  }

  void _runPreparation(ExperiencePreparation progress, {required bool force, SetupScan? earlyScan, bool allowRetry = true}) {
    final session = widget.session;
    if (DemoFeedAd.enabled) {
      unawaited(session.news.prepareEditorial().then((_) {
        if (!mounted || session.news.adFrequency == null) return;
        DemoFeedAd.warm(
          quickiesTheme(session.settings.darkReading ? Brightness.dark : Brightness.light).colorScheme,
          session.news.useAlternateAndroidAd,
        );
      }).onError<Object>((_, _) {}));
    }
    unawaited(
      tech.run(Op.preparation, () => progress.run(
        news: session.news,
        settings: session.settings,
        radio: session.radio,
        spoken: session.spoken,
        daily: session.daily,
        force: force,
        earlyScan: earlyScan,
        manualRefreshId: _manualRefreshId,
      )).then((_) {
        if (mounted && _preparation == progress && progress.ready) session.news.afterRefresh?.call();
        if (mounted && _preparation == progress && !_showPreparation && progress.ready) {
          final manual = _manualRefreshId != null;
          _closePreparation();
          if (manual) {
            _messages.currentState?.showSnackBar(
              SnackBar(content: Text(progress.refreshResult), duration: const Duration(seconds: 2)),
            );
          }
        }
      }).onError<Object>((error, _) {
        session.news.repository.sources.health?.failure('rss_sync', 'reader', error);
        if (!mounted || _preparation != progress) return;
        progress.fail();
        if (allowRetry && _manualRefreshId == null && error is! BackgroundRefreshPending) {
          _scheduleRetry(progress);
        }
      }).whenComplete(() => earlyScan?.dispose()),
    );
  }

  @override
  void dispose() {
    _billing.dispose();
    _scan?.dispose();
    _preparation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final platform = widget.platform;
    final ReaderSettings settings = session.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (BuildContext context, Widget? _) => QuickiesApp(
        showReader: settings.setupComplete,
        homeRevision: _homeRevision,
        cover: !settings.setupComplete || _editing
            ? RssSetup(
                manageSources: _manageSources,
                audio: _manageSources?null:AudioChoices(settings,session.radio,session.spoken),
                settings: settings,
                regions: session.regions,
                sources: session.news.repository.sources,
                platform: platform,
                onSaved: _prepare,
                scan: _scan,
                onCancel: settings.setupComplete
                    ? () => setState(() {
                        _scan?.dispose();
                        _scan = null;
                        _editing = false;
                      })
                    : null,
              )
            : _preparation == null || !_showPreparation
            ? null
            : ExperienceScreen(
                progress: _preparation!,
                idle: _manualIdle,
                onToggle: _startingRefresh ? null : _toggleRefresh,
                canStop: _manualRefreshId != null,
                onBack: _manualRefreshId == null && !_viewingSync && !_manualIdle ? null : _closePreparation,
                onEnterEarly: _manualRefreshId == null ? _enterEarly : null,
                radioPreview: _manualRefreshId != null ? null : SetupRadioPreview(
                  player: session.player, radio: session.radio,
                  country: settings.savedLocation?.country ?? '',
                ),
                onRestore: settings.canRestoreSetup ? _restoreSetup : null,
                onRetry: _retryPreparation,
                onComplete: _closePreparation,
              ),
        navigatorKey: widget.navigator,
        scaffoldMessengerKey: _messages,
        onHomePressed: (reselected) => _news.currentState?.openHome(reselected),
        onTabChanged: (QuickiesTab tab) {
          tech.event(Op.navigation);
          if (tab == QuickiesTab.audio && !_inAudio) session.player.visibility.revisit();
          _inAudio = tab == QuickiesTab.audio;
          session.news.setReaderVisible(tab == QuickiesTab.news);
        },
        news: ListenableBuilder(
          listenable: session.news,
          builder: (context, _) => NewsScreen(
            key: _news,
            selectionRevision: _homeRevision,
            controller: session.news,
            platform: platform,
            readingDark: settings.darkReading,
            beforeNarration: session.player.pause,
            categories: session.news.displayCategories(settings.visibleCategories),
            preparation: settings.needsPreparation && !_showPreparation && _manualRefreshId == null
                ? _preparation : null,
            onRetryPreparation: _retryPreparation,
            onRequestLocal: () async {
              if (settings.region == null) _edit();
            },
            onChooseRegion: _edit,
            onHide: (article) => unawaited(settings.hideArticle(article.id)),
            dailyIntro: (_, next, read) => DailyCard(
              repository: session.daily,
              settings: settings,
              platform: platform,
              briefings: session.spoken,
              audio: session.player,
              localStories: session.news.section('Local'),
              onRead: read,
              onContinue: next,
            ),
            researchButton: (_, story, visible) => ResearchButton(
              story: story,
              providers: ResearchProvider.values
                  .where(
                    (item) =>
                        session.news.externalProviders?.contains(item.label) ??
                        true,
                  )
                  .toList(),
              instructions: session.research,
              platform: platform,
              visible: visible,
            ),
          ),
        ),
        audio: QuickiesAudioScreen(
          newsCountry: settings.country, cities: settings.audioCities, province: settings.regionLabel,
          key: ValueKey((settings.audioPending,settings.audioChoices['revision'],settings.country,settings.region,settings.audioCities.join('|'))),
          player: session.player,
          radio: session.radio,
          spoken: session.spoken,
          filters: session.audioFilters,
        ),
        profile: ProfileScreen(
          billing: _billing,
          settings: settings,
          news: session.news,
          onChangeRegion: _edit,
          onManageSources: ()=>_edit(sources:true),
          radio:session.radio, spoken:session.spoken,
          onRefresh: _refreshFeed,
          platform: platform,
        ),
        audioPlaying: session.player.audible,
        playerBar: QuickiesMiniPlayer(player: session.player),
      ),
    );
  }
}
