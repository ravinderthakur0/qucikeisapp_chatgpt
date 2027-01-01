import 'dart:math' as math;

import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import 'story_cluster.dart';

enum ReaderSignal {
  view(2), original(5), research(5), share(7), bookmark(8), hide(-15);

  const ReaderSignal(this.weight);

  final int weight;
}

class ReaderRanking {
  ReaderRanking(this.store);

  final DocumentStore store;
  final Map<String, (double, DateTime)> _interests = <String, (double, DateTime)>{};
  final Map<String, Set<String>> _signals = <String, Set<String>>{};
  Future<void> _writes = Future<void>.value();

  Future<void> flush() => _writes;

  final _priorViews = <String>{};
  bool _restored = false;
  bool previouslyViewed(String id) => _priorViews.contains(id);

  Future<void> load() async {
    if (_restored) return;
    final List<StoredDocument> entries = await store.read(Buckets.readerSignals, limit: 3000);
    for (final StoredDocument entry in entries) {
      final Object? values = entry.payload['signals'];
      if (values is List<Object?>) {
        final signals = _signals.putIfAbsent(entry.id, () => <String>{});
        if (values.contains(ReaderSignal.view.name) && !signals.contains(ReaderSignal.view.name)) {
          _priorViews.add(entry.id);
        }
        signals.addAll(values.whereType<String>());
      }
    }
    _restored = true;
    for (final StoredDocument entry in await store.read(Buckets.readerInterests)) {
      final Object? score = entry.payload['score'];
      if (score is num) _interests[entry.id] = (score.toDouble(), entry.updatedAt);
    }
  }

  List<StoryCluster> rank(List<StoryCluster> stories, DateTime now) {
    final List<(StoryCluster, double)> scored = <(StoryCluster, double)>[
      for (final StoryCluster story in stories) (story, _score(story, now)),
    ];
    scored.sort(((StoryCluster, double) a, (StoryCluster, double) b) {
      final int byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      return b.$1.lead.publishedAt.compareTo(a.$1.lead.publishedAt);
    });
    return scored.map(((StoryCluster, double) row) => row.$1).toList(growable: false);
  }

  double _score(StoryCluster story, DateTime now) {
    final NewsArticle article = story.lead;
    final double freshness = math.exp(-math.max(0, now.difference(article.publishedAt).inSeconds) / 64800);
    final double interest = (_decayed(article.category, now) / 30 + .5).clamp(0.0, 1.0);
    final double importance = <String>{'Canada', 'Politics', 'Finance'}.contains(article.category) ? .75 : .35;
    final double unread = _signals[article.id]?.contains(ReaderSignal.view.name) == true ? 0 : 1;
    return freshness * .35 + interest * .30 + importance * .20 + unread * .10 + (1 - interest) * .05;
  }

  double _decayed(String category, DateTime now) {
    final (double, DateTime)? interest = _interests[category];
    if (interest == null) return 0;
    return interest.$1 * math.exp(-math.max(0, now.difference(interest.$2).inSeconds) / 604800);
  }

  int _writesSincePrune = 0;

  Future<void> record(NewsArticle article, ReaderSignal signal) {
    final Set<String> events = _signals.putIfAbsent(article.id, () => <String>{});
    if (!events.add(signal.name)) return Future<void>.value();
    final DateTime now = DateTime.now();
    final double score = (_decayed(article.category, now) + signal.weight).clamp(-60.0, 60.0);
    _interests[article.category] = (score, now);
    while (_signals.length > 3000) {
      _signals.remove(_signals.keys.first);
    }
    final StoredDocument item = StoredDocument(article.id, <String, Object?>{'signals': events.toList()}, now);
    final StoredDocument category = StoredDocument(article.category, <String, Object?>{'score': score}, now);
    final Future<void> write = _writes.then((_) async {
      await store.put(Buckets.readerSignals, item);
      await store.put(Buckets.readerInterests, category);
      if (_writesSincePrune++ % 32 == 0) {
        await store.prune(Buckets.readerSignals, maxEntries: 3000, before: now.subtract(const Duration(days: 90)));
      }
    });
    _writes = write.onError<Object>((_, _) {});
    return _writes;
  }
}
