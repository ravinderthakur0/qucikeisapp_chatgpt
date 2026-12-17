import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../core/data/bounded_http.dart';
import '../core/data/quickies_store.dart';
import '../core/platform/platform_services.dart';
import '../features/audio/data/quickies_audio_handler.dart';
import '../features/audio/data/radio_directory.dart';
import '../features/audio/data/spoken_directory.dart';
import '../features/audio/presentation/audio_shell.dart';
import '../features/daily/data/daily_repository.dart';
import '../features/daily/presentation/daily_card.dart';
import '../features/news/data/news_repository.dart';
import '../features/news/data/news_sources.dart';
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
  late Future<QuickiesSession> _future = _open();
  QuickiesSession? _loaded;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<QuickiesSession> _open() async {
    final QuickiesStore store = await QuickiesStore.open();
    final BoundedHttp network = BoundedHttp(_client);
    final ReaderSettings settings = ReaderSettings(store);
    await settings.load();
    final NewsController news = NewsController(NewsRepository(store, network, NewsSources(network, rootBundle)));
    news.region = settings.region;
    news.regionLabel = settings.regionLabel;
    news.hidden = settings.hiddenArticles.toSet();
    await news.load();
    final QuickiesAudioHandler player = await QuickiesAudioHandler.start(store);
    final QuickiesSession session = QuickiesSession(
      store, settings, news, player, RadioDirectory(network, store, rootBundle),
      SpokenDirectory(network, store, rootBundle), DailyRepository(network, store, rootBundle),
      await ResearchInstructions.load(rootBundle), await NewsRegion.all(rootBundle),
    );
    _loaded = session;
    unawaited(news.refresh());
    _schedule();
    return session;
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
    } else {
      _refresh?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _client.close();
    final QuickiesSession? session = _loaded;
    if (session != null) {
      session.news.dispose();
      session.settings.dispose();
      unawaited(session.player.close().whenComplete(session.store.database.close));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<QuickiesSession>(
    future: _future,
    builder: (BuildContext context, AsyncSnapshot<QuickiesSession> snapshot) {
      final QuickiesSession? session = snapshot.data;
      if (session != null) return _Reader(session: session);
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
  const QuickiesSession(this.store, this.settings, this.news, this.player, this.radio, this.spoken, this.daily, this.research, this.regions);

  final QuickiesStore store;
  final ReaderSettings settings;
  final NewsController news;
  final QuickiesAudioHandler player;
  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final DailyRepository daily;
  final ResearchInstructions research;
  final List<NewsRegion> regions;
}

class _Reader extends StatelessWidget {
  const _Reader({required this.session});

  final QuickiesSession session;

  @override
  Widget build(BuildContext context) {
    const PlatformServices platform = MethodChannelPlatformServices();
    final ReaderSettings settings = session.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (BuildContext context, Widget? _) => QuickiesApp(
        news: Builder(builder: (BuildContext context) => NewsScreen(
          controller: session.news,
          platform: platform,
          readingDark: settings.darkReading,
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
            custom: settings.research,
          ),
        )),
        audio: QuickiesAudioScreen(radio: session.radio, spoken: session.spoken, player: session.player),
        profile: ProfileScreen(settings: settings, news: session.news, regions: session.regions, platform: platform),
        miniPlayer: QuickiesMiniPlayer(player: session.player),
      ),
    );
  }
}
