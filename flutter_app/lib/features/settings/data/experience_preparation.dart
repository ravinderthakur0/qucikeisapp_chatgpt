import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/models/catalogue.dart';
import '../../daily/data/daily_repository.dart';
import '../../audio/data/audio_artwork_cache.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/data/spoken_directory.dart';
import '../../news/data/news_repository.dart';
import '../../news/presentation/news_controller.dart';
import 'reader_settings.dart';
import 'setup_scan.dart';

class TopicProgress {
  int total = 0;
  int done = 0;
  int active = 0;
  int failed = 0;
  bool get complete => total > 0 && done == total;
}

class ExperiencePreparation extends ChangeNotifier implements FeedProgress {
  ExperiencePreparation(Iterable<String> interests)
    : topics = {for (final name in interests) name: TopicProgress()};

  final Map<String, TopicProgress> topics;
  bool _closed = false;
  bool _manual = false;
  bool planned = false;
  bool newsDone = false;
  bool partial = false;
  String get refreshResult => partial ? 'Some feeds could not update. Saved stories remain available.' : 'Feed synchronized.';
  bool radioDone = false;
  bool spokenDone = false;
  bool finishing = false;
  bool ready = false;
  bool failed = false;
  int stations = 0;
  int shows = 0;
  int cards = 0;
  int get completedTopics => topics.values.where((t) => t.complete).length;
  int get total => topics.values.fold(0, (n, t) => n + t.total);
  int get processed => topics.values.fold(0, (n, t) => n + t.done);
  double get fraction {
    if (ready) return 1;
    final news = newsDone
        ? 1.0
        : total == 0
        ? 0.0
        : processed / total;
    if (_manual) return news * .9 + (finishing ? .05 : 0);
    return (news +
            (radioDone ? 1 : 0) +
            (spokenDone ? 1 : 0) +
            (finishing ? .5 : 0)) /
        4;
  }

  void _update() {
    if (!_closed) notifyListeners();
  }

  bool _early = false;

  void seed(SetupScan scan) {
    if (_closed) return;
    _early = true;
    for (final topic in topics.values) {
      topic.total = topic.done = topic.active = 0;
    }
    for (final source in scan.progress) {
      final topic = topics[source.category];
      if (topic == null) continue;
      topic.total += source.total;
      topic.done += source.done;
      topic.active += source.active;
    }
    _update();
  }

  @override
  void plan(List<NewsSource> sources) {
    if (_closed) return;
    if (_early) {
      _early = false;
      for (final topic in topics.values) {
        topic.total = topic.done = topic.active = 0;
      }
    }
    for (final source in sources) {
      topics[source.category]?.total++;
    }
    planned = true;
    _update();
  }

  @override
  void started(String category) {
    if (_closed) return;
    topics[category]?.active++;
    _update();
  }

  @override
  void scheduledRetry(String category) {
    if (_closed) return;
    topics[category]?.total++;
    _update();
  }

  @override
  void finished(String category, {required bool failed}) {
    if (_closed) return;
    final t = topics[category];
    if (t == null) return;
    if (t.active > 0) t.active--;
    if (failed) t.failed++;
    t.done++;
    _update();
  }

  Future<void> _artwork(Iterable<Uri?> urls) async {
    final pending = urls.whereType<Uri>().toSet().iterator;
    await Future.wait(List.generate(4, (_) async {
      while (!_closed && pending.moveNext()) {
        await AudioArtworkCache.instance.getOrFetchThumbnail(
          pending.current,
          priority: () => _closed ? 0 : 1,
        );
      }
    }));
  }

  void fail() {
    failed = true;
    _update();
  }

  Future<void> run({
    required NewsController news,
    required ReaderSettings settings,
    required RadioDirectory radio,
    required SpokenDirectory spoken,
    required DailyRepository daily,
    required bool force,
    SetupScan? earlyScan,
    int? manualRefreshId,
  }) async {
    final revision = settings.rssRevision;
    void countCards() {
      if (_closed) return;
      final count = news.section('My Feed').length;
      if (count != cards) {
        cards = count;
        _update();
      }
    }

    countCards();
    final manual = manualRefreshId != null;
    if (manual) {
      _manual = true;
      radioDone = true;
      spokenDone = true;
    }
    Future<void> optional(Future<void> Function() work) async {
      try {
        await work();
      } on Object catch (error) {
        // Optional caches must not invalidate an otherwise complete RSS scan.
        news.repository.sources.health?.failure('rss_sync', 'preparation', error);
      }
    }

    news.addListener(countCards);
    try {
      await Future.wait([
        () async {
          await news.prepareFeed(
            this,
            force: force,
            setupRevision: manualRefreshId ?? (settings.needsPreparation ? settings.rssRevision : null),
            background: manual || settings.enteredDuringPreparation,
            handOff: earlyScan == null ? null : () async {
              void update() => seed(earlyScan);
              earlyScan.addListener(update);
              try {
                await Future.wait([
                  earlyScan.handOff(news.selection, onArticles: news.acceptPreparedArticles),
                  news.load(),
                ]);
              } finally {
                earlyScan.removeListener(update);
              }
            },
          );
          countCards();
          partial = (news.report?.failures ?? 0) > 0 ||
              news.report?.networkInterrupted == true;
          newsDone = true;
          _update();
        }(),
        if (!manual) ...[
        optional(() async {
          radio.localRevision = settings.rssRevision;
          final physical = settings.savedLocation;
          final rows = await radio.prepareLocal(
            physical?.country ?? '',
            physical?.region,
            physical?.city,
          );
          stations = (await radio.loadBundled()).length;
          final cache = AudioArtworkCache.instance;
          await cache.ensureManifestLoaded(radio.assets);
          unawaited(_artwork(rows
              .where((row) => cache.bundledAssetFor(sourceId: row.item.id) == null)
              .map((row) => row.item.artwork ?? cache.fallbackArtworkUri(row.item.id))));
        }).whenComplete(() {
          radioDone = true;
          _update();
        }),
        optional(() async {

          spoken.resetPreparedDefaults();
          final pages = await Future.wait([
            for (final briefs in [false, true])
              spoken.prepareDefault(
                briefings: briefs,
                country: '',
              ),
          ]);
          shows = pages.fold(0, (n, p) => n + p.shows.length);
          final cache = AudioArtworkCache.instance;
          await cache.ensureManifestLoaded(radio.assets);
          unawaited(_artwork(pages.expand((page) => page.shows)
              .where((show) => cache.bundledAssetFor(sourceId: show.id) == null)
              .map((show) => show.artwork ?? cache.fallbackArtworkUri(show.id))));
        }).whenComplete(() {
          spokenDone = true;
          _update();
        }),
        optional(() async {
          var location = settings.savedLocation;
          if (location == null && settings.country == 'CA') {
            final cities = await daily.canadianCities();
            final local = cities.where(
              (city) => city.region?.toUpperCase() == settings.region?.split('-').last.toUpperCase(),
            );
            location = local.where(
              (city) => city.city?.toLowerCase() == settings.city?.toLowerCase(),
            ).firstOrNull ?? local.firstOrNull;
          }
          if (location == null && settings.dailyEnabled('Weather')) {
            location = await daily.resolveWeatherLocation(
              settings.country, settings.regionLabel, settings.city,
            );
          }
          if (!_closed && revision == settings.rssRevision && location != null && settings.savedLocation == null) {
            await settings.chooseRegion(null, location: location);
          }
          if (location != null && settings.dailyEnabled('Weather')) {
            await daily.prepareWeather(location);
          }
          await daily.read(DateTime.now());
        }),
        ],
      ]);
    } finally {
      news.removeListener(countCards);
    }
    if (_closed) return;
    finishing = true;
    _update();
    final available = settings.categories.where(
      (name) => name != 'My Feed' && news.section(name).isNotEmpty,
    ).toList();
    final images = [
      for (final name in ['My Feed', ...available])
        for (final story in news.section(name).take(1)) story.lead.imageUrl,
    ].whereType<Uri>().toSet().iterator;
    await Future.wait(List.generate(4, (_) async {
      while (!_closed && images.moveNext()) {
        await optional(() => news.repository.images.warm(images.current));
      }
    })).timeout(const Duration(seconds: 4), onTimeout: () => []);
    if (_closed) return;
    await settings.finishPreparation(available, revision: revision);
    if (_closed || revision != settings.rssRevision) return;
    news.holdPreparedFeed();
    ready = true;
    _update();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
