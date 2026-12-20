import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_repository.dart';
import '../../news/data/feed_scan_pool.dart';
import '../../news/data/news_sources.dart';

/// Foreground work started before the reader selection is committed.
class SetupScan extends ChangeNotifier {
  SetupScan(this.repository, this.revision);

  final NewsRepository repository;
  final int revision;
  final _pool = FeedScanPool(maximum: 50);
  late final _cachedArticles = repository.cached();
  final _jobs = <String, _ScanJob>{};
  bool _closing = false;
  void Function(List<NewsArticle>)? _onArticles;

  Iterable<({String category, int total, int done, int active})> get progress sync* {
    for (final job in _jobs.values) {
      for (final entry in job.counts.entries) {
        yield (category: entry.key, total: entry.value[0], done: entry.value[1], active: entry.value[2]);
      }
    }
  }

  void start(String scope, NewsSelection selection, {bool Function(NewsSource)? filter}) {
    final old = _jobs.remove(scope);
    old?.cancel();
    final job = _jobs[scope] = _ScanJob(() {
      if (!_closing) notifyListeners();
    });
    if (filter != null) job.keep = filter;
    job.completion = () async {
      await old?.completion;
      if (!job.active || _closing) return;
      await repository.refresh(
        selection,
        setupRevision: revision,
        earlyScope: scope,
        setupPool: _pool,
        existing: await _cachedArticles,
        progress: job,
        onArticles: (rows) => _onArticles?.call(rows),
        isCurrent: () => job.active && !_closing,
        keepSource: (source) => job.keep(source),
        cancelSource: job.cancellation,
      );
    }().onError<Object>((_, _) {});
  }

  Future<void> handOff(
    NewsSelection selection, {
    void Function(List<NewsArticle>)? onArticles,
  }) async {
    _onArticles = onArticles;
    for (final job in _jobs.values) {
      final previous = job.keep;
      job.retain((source) => previous(source) &&
          selection.includes('My Feed', source.category, source.region, source.city));
    }
    await Future.wait(_jobs.values.map((job) => job.completion));
  }

  @override
  void dispose() {
    _closing = true;
    _onArticles = null;
    for (final job in _jobs.values) {
      job.cancel();
    }
    _jobs.clear();
    super.dispose();
  }
}

class _ScanJob implements FeedProgress {
  _ScanJob(this.changed);

  final VoidCallback changed;
  final counts = <String, List<int>>{};
  final _requests = <NewsSource, Completer<void>>{};
  late Future<void> completion;
  bool Function(NewsSource) keep = (_) => true;
  bool active = true;

  void retain(bool Function(NewsSource) filter) {
    keep = filter;
    for (final entry in _requests.entries) {
      if (!filter(entry.key) && !entry.value.isCompleted) entry.value.complete();
    }

  }

  void cancel() {
    active = false;
    retain((_) => false);
  }

  Future<void> cancellation(NewsSource source) =>
      _requests.putIfAbsent(source, Completer<void>.new).future;

  List<int> _value(String category) => counts.putIfAbsent(category, () => [0, 0, 0]);

  @override
  void plan(List<NewsSource> sources) {
    for (final source in sources) {
      _value(source.category)[0]++;
      _requests.putIfAbsent(source, Completer<void>.new);
    }
    changed();
  }

  @override
  void started(String category) {
    _value(category)[2]++;
    changed();
  }

  @override
  void finished(String category, {required bool failed}) {
    final value = _value(category);
    if (value[2] > 0) value[2]--;
    value[1]++;
    changed();
  }

  @override
  void scheduledRetry(String category) => _value(category)[0]++;
}
