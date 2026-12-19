import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/widgets/cached_artwork.dart';
import '../../audio/data/audio_artwork_cache.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/data/spoken_directory.dart';
import '../../news/data/news_repository.dart';
import '../../news/presentation/news_controller.dart';
import 'reader_settings.dart';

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
  final _firstPage = Completer<void>();
  final _dashboard = Completer<void>();
  bool _closed = false;
  bool planned = false;
  bool newsDone = false;
  bool radioDone = false;
  bool spokenDone = false;
  bool finishing = false;
  bool ready = false;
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
    return (news +
            (radioDone ? 1 : 0) +
            (spokenDone ? 1 : 0) +
            (finishing ? .5 : 0)) /
        4;
  }

  void _update() {
    if (!_closed) notifyListeners();
  }

  @override
  void plan(List<NewsSource> sources) {
    if (_closed) return;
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
    if (!_closed) topics[category]?.total++;
  }

  @override
  void finished(String category, {required bool failed}) {
    if (_closed) return;
    final t = topics[category];
    if (t == null) return;
    if (t.active > 0) t.active--;
    if (cards >= 10 && !_firstPage.isCompleted) {
      _firstPage.complete();
    }
    if (failed) t.failed++;
    t.done++;
    _update();
  }

  void dashboardRendered() {
    if (!_dashboard.isCompleted) _dashboard.complete();
  }

  Future<void> _optional(Future<void> Function() work, int seconds) async {
    try {
      await work().timeout(Duration(seconds: seconds));
    } on Exception {
      // A slow or unavailable provider may finish after the dashboard opens.
    }
  }

  Future<void> _artwork(Iterable<Uri?> urls) async {
    await Future.wait(
      urls.whereType<Uri>().toSet().take(3).map((url) async {
        await AudioArtworkCache.instance.getOrFetchThumbnail(
          url,
          priority: () => _closed ? 0 : 1,
        );
      }),
    );
  }

  Future<void> run({
    required NewsController news,
    required ReaderSettings settings,
    required RadioDirectory radio,
    required SpokenDirectory spoken,
    required bool force,
  }) async {
    void countCards() {
      if (_closed) return;
      cards = news.section('My Feed').length;
      if (cards >= 10 && planned && !_firstPage.isCompleted) {
        _firstPage.complete();
      }
    }

    news.addListener(countCards);
    try {
      await Future.wait([
        () async {
          final sync = news.prepareFeed(this, force: force);
          countCards();
          await _optional(() => Future.any([sync, _firstPage.future]), 8);
          countCards();
          newsDone = true;
          _update();
        }(),
        () async {
          await _optional(() async {
            radio.localRevision = settings.rssRevision;
            final rows = await radio.prepareLocal(
              settings.country,
              settings.regionLabel,
              settings.city ?? settings.savedLocation?.city,
            );
            if (radioDone || _closed) return;
            stations = rows.length;
            await _artwork(rows.map((row) => row.item.artwork));
          }, 4);
          radioDone = true;
          _update();
        }(),
        () async {
          await _optional(() async {
            spoken.preferredCountry = settings.country;
            final pages = await Future.wait([
              for (final briefs in [false, true])
                spoken.searchPage(
                  '',
                  briefings: briefs,
                  country: briefs ? settings.country : '',
                  shouldFetchRemote: () => false,
                ),
            ]);
            if (spokenDone || _closed) return;
            shows = pages.fold(0, (n, p) => n + p.shows.take(10).length);
            await Future.wait([
              for (final page in pages)
                _artwork(page.shows.map((s) => s.artwork)),
            ]);
          }, 4);
          spokenDone = true;
          _update();
        }(),
      ]);
    } finally {
      news.removeListener(countCards);
    }
    if (_closed) return;
    finishing = true;
    _update();
    final images = news
        .section('My Feed')
        .take(2)
        .map((s) => s.lead.imageUrl)
        .whereType<Uri>();
    await _optional(() async {
      await Future.wait([
        _dashboard.future,
        for (final url in images) CachedArtwork.preload(url),
      ]);
    }, 2);
    ready = true;
    _update();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
