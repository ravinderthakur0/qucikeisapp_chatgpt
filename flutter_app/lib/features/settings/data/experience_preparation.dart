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
  bool _closed = false;
  bool planned = false;
  bool newsDone = false;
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
    if (failed) t.failed++;
    t.done++;
    _update();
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
    required bool force,
  }) async {
    await Future.wait([
      AudioArtworkCache.instance.ensureManifestLoaded(radio.assets),
      () async {
        await news.prepareFeed(this, revision: settings.rssRevision, force: force);
        if (!_closed) cards = news.section('My Feed').length;
        newsDone = true;
        _update();
      }(),
      () async {
        radio.localRevision = settings.rssRevision;
        final rows = await radio.prepareLocal(
          settings.country, settings.regionLabel, settings.city ?? settings.savedLocation?.city,
        );
        stations = rows.length;
        radioDone = true;
        _update();
      }(),
      () async {
        spoken.preferredCountry = settings.country;
        final pages = await Future.wait([
          spoken.prepareDefault(briefings: false, country: ''),
          spoken.prepareDefault(briefings: true, country: settings.country),
        ]);
        shows = pages.fold(0, (count, page) => count + page.shows.length);
        spokenDone = true;
        _update();
      }(),
    ]);
    if (_closed) return;
    finishing = true;
    _update();
    final available = settings.categories.where(
      (name) => name != 'My Feed' && news.section(name).isNotEmpty,
    ).toList();
    final images = [
      for (final name in ['My Feed', ...available])
        for (final story in news.section(name).take(3)) story.lead.imageUrl,
    ].whereType<Uri>().toSet().iterator;
    await Future.wait(List.generate(6, (_) async {
      while (!_closed && images.moveNext()) {
        await CachedArtwork.preload(images.current);
      }
    }));
    if (_closed) return;
    await settings.finishPreparation(available);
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
