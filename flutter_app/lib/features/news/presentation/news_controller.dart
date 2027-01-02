import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/models/news_article.dart';
import '../../../core/state/load_state.dart';
import '../ads/demo_feed_ad.dart';
import '../data/news_repository.dart';
import '../data/news_sources.dart';
import '../data/published_reader.dart';
import '../domain/reader_categories.dart';
import '../domain/reader_ranking.dart';
import '../domain/story_cluster.dart';

class NewsController extends ChangeNotifier {
  NewsController(this.repository, this.published)
    : ranking = ReaderRanking(repository.store);

  final NewsRepository repository;
  final PublishedReader published;
  final ReaderRanking ranking;
  final Map<String, List<StoryCluster>> _sections = {};
  final Map<String, List<String>> _readingOrder = {};
  final Map<String, NewsArticle> _articles = {};
  final Set<String> _checkedEditorial = {};
  final Map<String, DateTime> _lastRefresh = {};
  NewsSelection selection = const NewsSelection();
  int? adFrequency;
  bool useAlternateAndroidAd = false;
  List<String>? externalProviders;
  int _refreshMinutes = 15;
  Future<void>? _configuration;
  Future<void> _loadConfiguration() async {
    final fields = await published.editorial();
    if (_disposed) return;
    final frequency = fields['adFrequency'];
    adFrequency = fields.isEmpty && DemoFeedAd.demo ? 6 : null;
    useAlternateAndroidAd = fields['androidNativeAdVariant'] == 'alternate';
    if (fields['adsEnabled'] == true &&
        frequency is int &&
        frequency >= 3 &&
        frequency <= 30) {
      adFrequency = frequency;
    }
    final minutes = fields['activeRefreshMinutes'];
    if (minutes is int && minutes >= 5 && minutes <= 120) {
      _refreshMinutes = minutes;
    }
    final providers = fields['externalAiProviders'];
    if (providers is List) {
      externalProviders = providers.whereType<String>().toList();
    }
    _notify();
  }

  List<ReaderAnnouncement> announcements = [];
  LoadState<List<NewsArticle>> state = const NotLoaded<List<NewsArticle>>();
  List<NewsArticle> saved = [];
  Set<String> get _savedIds => saved.map((article) => article.id).toSet();
  Set<String> hidden = {};
  String? regionLabel;
  Map<String, String> additionalRegions = {};
  String? get region => selection.region;
  String _active = 'My Feed';
  int _generation = 0;
  bool _pending = false;
  bool _readerVisible = true;
  bool refreshing = false;
  void Function()? afterRefresh;
  bool identifyingRegion = false;
  NewsLoadStage? stage;

  void setIdentifyingRegion(bool value) {
    identifyingRegion = value;
    _notify();
  }

  RefreshReport? report;
  bool _disposed = false;
  Timer? _retry;
  Timer? _publish;
  int _retryCount = 0;
  static const List<Duration> _retryDelays = <Duration>[
    Duration(seconds: 4),
    Duration(seconds: 12),
    Duration(seconds: 25),
  ];

  bool canRetry(String category) =>
      category == _active &&
      !refreshing &&
      !identifyingRegion &&
      (selection.scoped || _retryCount >= _retryDelays.length);

  List<String> displayCategories(List<String> configured) {
    if (!selection.scoped) return configured;
    final available = <String>{'My Feed'};
    final bookmarks = _savedIds;
    for (final item in _articles.values) {
      if (available.contains(item.category) || item.imageUrl == null ||
          hidden.contains(item.id) || ranking.previouslyViewed(item.id) && !bookmarks.contains(item.id)) {
        continue;
      }
      if (selection.accepts(item.feedId) &&
          selection.includes(item.category, item.category, item.region, item.city) &&
          repository.sources.allowsArticle(selection.country, item.feedId, selection.imports)) {
        available.add(item.category);
      }
    }
    return configured.where(available.contains).toList();
  }

  List<StoryCluster> section(String category) =>
      _sections.putIfAbsent(category, () => _computeSection(category));

  List<StoryCluster> _computeSection(String tab) {
    final bookmarks = _savedIds;
    List<StoryCluster> matching(bool allowRead) => clusterStories(
      _articles.values.where(
        (NewsArticle item) =>
            selection.accepts(item.feedId) && repository.sources.allowsArticle(selection.country, item.feedId,selection.imports) &&
            item.imageUrl != null &&
            !hidden.contains(item.id) &&
            (allowRead || !ranking.previouslyViewed(item.id) || bookmarks.contains(item.id)) &&
            selection.includes(
              tab,
              selection.scoped
                  ? item.category
                  : scopedCategory(item.category, item.region),
              item.region,
              item.city,
            ),
      ),
    );
    final unread = matching(false);
    // If every cached story has been read, keep the reader useful offline.
    final stories = unread.isEmpty && tab == 'My Feed' && _articles.isNotEmpty
        ? matching(true) : unread;
    // clusterStories is newest-first. Only pin the part already read.
    final ranked = selection.scoped || tab != 'My Feed'
        ? stories
        : ranking.rank(stories, DateTime.now());
    final List<String>? order = _readingOrder[tab];
    if (order == null) return ranked;
    final Map<String, StoryCluster> byId = {
      for (final StoryCluster story in ranked) story.id: story,
    };
    return <StoryCluster>[
      for (final String id in order)
        if (byId.remove(id) case final StoryCluster item) item,
      ...byId.values,
    ];
  }

  final _missingImages = <(String?, String?, String), List<NewsArticle>>{};

  Future<void>? _restoring;
  Future<void> load() => _restoring ??= _loadCache().whenComplete(() => _restoring = null);

  Future<void> _loadCache() async {
    final results = await (
      repository.cached(onFirstPage: (articles) {
        if (!_disposed) _merge(articles);
      }, onMissing: (article) {
        final group = _missingImages.putIfAbsent(
          (article.region, article.city, article.category), () => [],
        );
        if (group.length < 3 && !group.any((row) => row.id == article.id)) {
          group.add(article);
        }
      }).onError<Object>((error, stack) async {
        tech.event(Op.databaseRead, source: Origin.cache, error: error, stack: stack);
        return repository.cached().onError<Object>((_, _) => <NewsArticle>[]);
      }),
      repository.bookmarks().timeout(const Duration(seconds: 8))
          .onError<Object>((_, _) => saved),
      ranking.load().timeout(const Duration(seconds: 8)).onError<Object>((_, _) {}),
    ).wait;
    if (_disposed) return;
    saved = results.$2;
    _sections.clear();
    _merge(results.$1);
    if (selection.scoped && section('My Feed').isEmpty && !_preparing) {
      _quietUntil = null;
      _lastRefresh.clear();
    }
  }

  Future<void> recoverFirstImages() async {
    final plan = selection;
    final generation = _generation;
    final pending = _missingImages.values.where((group) {
      final article = group.first;
      return plan.includes('My Feed', article.category, article.region, article.city);
    }).iterator;
    await Future.wait(List.generate(3, (_) async {
      while (!_disposed && generation == _generation && pending.moveNext()) {
        for (final article in pending.current) {
          if (_disposed || generation != _generation) return;
          if (!plan.accepts(article.feedId) ||
              !repository.sources.allowsArticle(plan.country, article.feedId, plan.imports)) {
            continue;
          }
          final prepared = await repository.prepareImage(article, repair: true);
          if (prepared == null) continue;
          if (!_disposed && generation == _generation) _merge([prepared], incremental: true);
          break;
        }
      }
    }));
  }

  void configure(
    NewsSelection value,
    String? label,
    Map<String, String> following,
  ) {
    final bool changed =
        value.revision != selection.revision ||
        value.scoped != selection.scoped ||
        !listEquals(value.cities, selection.cities) ||
        value.country != selection.country ||
        value.region != selection.region ||
        value.city != selection.city ||
        !listEquals(value.categories, selection.categories) ||
        !setEquals(value.following.toSet(), selection.following.toSet());
    selection = value;
    regionLabel = label;
    additionalRegions = following;
    if (!changed) return;
    if (value.scoped) {
      announcements = [];
      _updateState();
    }
    _checkedEditorial.clear();
    _lastRefresh.clear();
    _readingOrder.clear();
    _sections.clear();
    if (value.scoped || !value.categories.contains(_active)) {
      _active = 'My Feed';
    }
    _invalidate();
  }

  void select(String category) {
    if (_active == category || !selection.categories.contains(category)) return;
    _active = category;
    if (_preparing || _quiet) return;
    _invalidate();
    if (!identifyingRegion) refreshIfStale();
  }

  void setReaderVisible(bool visible) {
    if (_readerVisible == visible) return;
    _readerVisible = visible;
    if (visible) {
      refreshIfStale();
    } else if (!_preparing && !(refreshing && _active == 'My Feed')) {
      _pending = false;
      _invalidate();
    }
  }

  void catalogueChanged() {
    if (_disposed) return;
    _sections.clear();
    _updateState();
    _notify();
    if (_preparing) return;
    _lastRefresh.clear();
    _quietUntil = null;
    if (refreshing) {
      _pending = true;
    } else {
      refreshIfStale();
    }
  }

  void refreshIfStale() {
    if (!_readerVisible || identifyingRegion || _disposed || _preparing || _quiet) return;
    if (_articles.isEmpty && _restoring == null && !refreshing) {
      unawaited(load().onError<Object>((error, stack) {
        tech.event(Op.databaseRead, source: Origin.cache, error: error, stack: stack);
      }));
    }
    final DateTime? last = _lastRefresh[_active];
    if (last == null ||
        DateTime.now().difference(last) >= Duration(minutes: _refreshMinutes)) {
      unawaited(refresh());
    }
  }

  void _invalidate() {
    _generation++;
    _retryCount = 0;
    _retry?.cancel();
    _notify();
  }

  void viewed(String category, int index) {
    final List<StoryCluster> stories = section(category);
    if (index < 0 || index >= stories.length) return;
    final prefix = _readingOrder.putIfAbsent(category, () => <String>[]);
    for (var i = prefix.length; i <= index; i++) {
      prefix.add(stories[i].id);
    }

  }

  Completer<void>? _idle;
  bool _preparing = false;
  bool _reconnecting = false;

  Future<void> networkRestored() async {
    if (_disposed || _reconnecting) return;
    _reconnecting = true;
    try {
      await _idle?.future;
      if (_disposed || _preparing || !_readerVisible ||
          (report?.networkInterrupted != true && section(_active).isNotEmpty)) {
        return;
      }
      _quietUntil = null;
      await refresh();
    } finally {
      _reconnecting = false;
    }
  }
  int _preparationId = 0;
  DateTime? _quietUntil;
  bool get _quiet => _quietUntil?.isAfter(DateTime.now()) ?? false;

  void holdPreparedFeed([DateTime? since]) {
    _quietUntil = (since ?? DateTime.now()).add(const Duration(minutes: 10));
  }

  Future<void> prepareEditorial() => _configuration ??= _loadConfiguration();

  Completer<void>? _feedAbort;
  void stopManualRefresh() {
    final abort = _feedAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _pending = false;
    _preparationId++;
    _preparing = false;
    _quietUntil = DateTime.now().add(const Duration(minutes: 1));
    _invalidate();
    _flushIncoming();
  }

  Future<void> prepareFeed(
    FeedProgress progress, {
    required bool force,
    int? setupRevision,
    bool background = false,
    Future<void> Function()? handOff,
  }) async {
    if (background && refreshing && _runningGeneration == _generation &&
        _active == 'My Feed' && _idle != null && !_preparing) {
      final generation = _generation;
      tech.event(Op.sync, stage: Stage.joined);
      await _idle!.future;
      if (generation != _generation || _disposed) throw StateError('Selection changed');
      if (report != null && !report!.busy) return;
    }
    final id = ++_preparationId;
    _preparing = true;
    report = null;
    _pending = false;
    _readerVisible = true;
    if (!background) {
      _active = 'My Feed';
      _readingOrder.clear();
    }
    _invalidate();
    final generation = _generation;
    try {
      await _idle?.future;
      if (id != _preparationId) return;
      await handOff?.call();
      for (var attempt = 0; !_disposed && generation == _generation; attempt++) {
        await refresh(force: force, progress: progress, setupRevision: setupRevision, preparingAll: true);
        if (report?.busy != true) break;
        if (background && await repository.joinBackground()) {
          if (generation == _generation) await load();
          break;
        }
        if (attempt >= 12) throw StateError('News storage is busy');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!_disposed && generation != _generation) {
        throw StateError('Feed selection changed during preparation');
      }
      _flushIncoming();
      _updateState();
    } finally {
      if (id == _preparationId) {
        _preparing = false;
        holdPreparedFeed();
      }
    }
  }

  Future<void> refresh({bool force = false, FeedProgress? progress, int? setupRevision, bool preparingAll = false}) async {
    if (_disposed ||
        progress == null && (_preparing || _quiet && !force) ||
        !_readerVisible && !force && progress == null) {
      return;
    }
    if (refreshing) {
      if (_runningGeneration != _generation) _pending = true;
      return;
    }
    if (force) _retryCount = 0;
    final int generation = _generation;
    _runningGeneration = generation;
    final String tab = preparingAll ? 'My Feed' : _active;
    final NewsSelection plan = selection;
    bool current() => !_disposed && generation == _generation;
    refreshing = true;
    final idle = _idle = Completer<void>();
    final abort = _feedAbort = Completer<void>();
    stage = NewsLoadStage.sources;
    _retry?.cancel();
    _retry = null;
    if (section(tab).isEmpty) _notify();
    if (force) _configuration = null;
    final configuration = _configuration ??= _loadConfiguration();
    final editorial = !plan.scoped || plan.country == 'CA'
        ? _editorial(plan, tab, current)
        : Future<void>.value();
    unawaited(configuration.onError<Object>((_, _) {}));
    unawaited(editorial.onError<Object>((_, _) {}));
    try {
      await _restoring?.onError<Object>((_, _) {});
      if (!current()) return;
      if (plan.scoped && plan.categories.length == 1) {
        await repository.sources.priorityRows(plan.country, force: force);
        return;
      }
      report = null;
      report = await repository.refresh(
        plan,
        tab: tab,
        force: force,
        existing: _articles.values,
        cancelSource: (_) => abort.future,
        progress: progress,
        setupRevision: setupRevision,
        onArticles: (articles) {
          if (current()) _merge(articles, incremental: true);
        },
        isCurrent: current,
        onStage: (NewsLoadStage value) {
          if (current() && value.index > (stage?.index ?? -1)) {
            stage = value;
            if (plan.scoped && section(tab).isEmpty) _notify();
          }
        },
      );
      if (current() && report?.busy == true) {
        // The preparation loop waits for the lease. Do not rescan the entire
        // cache once per second while the other writer is still active.
        if (progress == null && _articles.isEmpty) {
          final cached = await repository.cached();
          if (current()) _merge(cached);
        }
      } else if (current() && plan.scoped && section(tab).isEmpty) {
        // Avoid starting another full scan on every tab visit while offline.
        _lastRefresh[tab] = DateTime.now().subtract(Duration(minutes: _refreshMinutes))
            .add(const Duration(minutes: 1));
      } else if (current() &&
          (plan.scoped || (report?.failures ?? 0) == 0) &&
          section(tab).isNotEmpty) {
        _lastRefresh[tab] = DateTime.now();
      }
    } on Exception catch (error) {
      repository.sources.health?.failure('rss_sync', 'reader', error);
      if (progress != null) rethrow;
      if (current()) {
        state = LoadFailed<List<NewsArticle>>(
          'News is temporarily unavailable.',
          state.value,
        );
      }
    } finally {
      _flushIncoming();
      refreshing = false;
      _feedAbort = null;
      _idle = null;
      idle.complete();
      if (current() && plan.scoped && !preparingAll) afterRefresh?.call();
      stage = null;
      if (current()) {
        if (plan.scoped) {
          _sections.clear();
          _updateState();
        }
        _notify();
      }
      if (_pending && !_disposed && !_preparing) {
        _pending = false;
        unawaited(refresh());
      } else if (current() &&
          !_preparing &&
          (!plan.scoped || report?.busy == true ||
              _articles.isEmpty && _retryCount == 0 && report?.networkInterrupted != true) &&
          _retryCount < _retryDelays.length &&
          (section(tab).isEmpty ||
              report?.busy == true ||
              ((report?.failures ?? 0) > 0 && (report?.affected ?? 0) == 0))) {
        _retry = Timer(_retryDelays[_retryCount++], () => unawaited(refresh()));
      }
    }
  }

  int _runningGeneration = 0;

  Future<void> _editorial(
    NewsSelection plan,
    String tab,
    bool Function() current,
  ) async {
    final String? scope = switch (tab) {
      'Local' => plan.region,
      _ when tab.startsWith('Local:') => tab.substring(6),
      _ => countryTabs[tab] ?? plan.country,
    };
    if (plan.scoped &&
        scope == 'CA' &&
        !plan.categories.any(
          (category) => category != 'My Feed' && category != 'Local',
        )) {
      return;
    }
    if (scope == null || !_checkedEditorial.add(scope)) return;
    final bool readerScope =
        scope != 'IN' && scope != 'US' && !scope.startsWith('IN-');
    try {
      final bundles = await published.active(<String>[
        if (readerScope) scope == 'CA' ? 'national' : scope,
      ]);
      if (!current()) {
        _checkedEditorial.remove(scope);
        return;
      }
      announcements = <String, ReaderAnnouncement>{
        for (final ReaderAnnouncement entry in announcements) entry.id: entry,
        for (final bundle in bundles)
          for (final ReaderAnnouncement entry in bundle.announcements)
            entry.id: entry,
      }.values.toList()..sort((a, b) => b.starts.compareTo(a.starts));
      if (plan.scoped) {
        if (announcements.isNotEmpty) _notify();
      } else {
        for (final article in bundles.expand((bundle) => bundle.articles)) {
          if (!current()) return;
          final ready = await repository.prepareImage(article);
          if (ready != null && current()) _merge([ready], incremental: true);
        }
      }
    } on Exception {
      _checkedEditorial.remove(scope);
    }
  }

  void acceptPreparedArticles(List<NewsArticle> articles) {
    if (_disposed) return;
    _merge(articles.where((article) => selection.includes(
      'My Feed', article.category, article.region, article.city,
    )), incremental: true);
  }

  final _repairing = <Uri>{};

  Future<void> repairImage(NewsArticle article) async {
    final url = article.imageUrl;
    if (url == null || !_repairing.add(url)) return;
    final entries = _articles.entries.where((row) => row.value.imageUrl == url).toList();
    try {
      await repository.images.invalidate(url);
      final repaired = <String, NewsArticle>{};
      for (final row in entries) {
        final updated = await repository.prepareImage(row.value, repair: true);
        if (updated != null) repaired[row.key] = updated;
      }
      if (_disposed) return;
      for (final row in entries) {
        if (_articles[row.key] != row.value) continue;
        final updated = repaired[row.key];
        if (updated == null) {
          _articles.remove(row.key);
        } else {
          _articles[row.key] = updated;
        }
      }
      _sections.clear();
      _updateState();
      _notify();
    } on Exception {
      if (_disposed) return;
      _articles.removeWhere((_, value) => value.imageUrl == url);
      _sections.clear();
      _updateState();
      _notify();
    } finally {
      _repairing.remove(url);
    }
  }

  void _merge(Iterable<NewsArticle> articles, {bool incremental = false}) {
    if (incremental && (_incoming.isNotEmpty || _articles.isNotEmpty)) {
      _incoming.addAll(articles);
      _publish ??= Timer(const Duration(milliseconds: 450), _flushIncoming);
      return;
    }
    _applyArticles(articles);
  }

  final _incoming = <NewsArticle>[];
  void _flushIncoming() {
    _publish?.cancel();
    _publish = null;
    if (_disposed || _incoming.isEmpty) return;
    final batch = _incoming.toList();
    _incoming.clear();
    _applyArticles(batch);
  }

  void _applyArticles(Iterable<NewsArticle> articles) {
    final affected = <String>{};
    for (final NewsArticle article in articles) {
      final key = NewsRepository.cacheKey(article);
      final existing = _articles[key];
      if (existing != null &&
          (selection.accepts(existing.feedId) || !selection.accepts(article.feedId))) {
        continue;
      }
      _articles[key] = article;
      final category = selection.scoped
          ? article.category
          : scopedCategory(article.category, article.region);
      affected.addAll(
        selection.categories.where(
          (tab) =>
              selection.includes(tab, category, article.region, article.city),
        ),
      );
    }
    for (final tab in affected) {
      _sections.remove(tab);
    }
    _updateState();
    _notify();
  }

  void _updateState() {
    state = DataReady<List<NewsArticle>>(
      _articles.values
          .where(
            (a) =>
                selection.accepts(a.feedId) && repository.sources.allowsArticle(selection.country, a.feedId,selection.imports) &&
                (!selection.scoped ||
                selection.includes('My Feed', a.category, a.region, a.city)),
          )
          .toList(growable: false),
    );
  }

  String categoryLabel(String name) => switch (name) {
    'Local' when region != null && region != selection.country =>
      regionLabel ?? 'Local',
    _ when name.startsWith('Local:') =>
      additionalRegions[name.substring(6)] ?? name.substring(6),
    _ => name,
  };

  Future<void> toggleBookmark(NewsArticle article) => tech.run(Op.bookmark, () => _toggleBookmark(article));

  Future<void> _toggleBookmark(NewsArticle article) async {
    if (saved.any((NewsArticle item) => item.id == article.id)) {
      await repository.unsave(article);
    } else {
      await repository.save(article);
      await ranking.record(article, ReaderSignal.bookmark);
    }
    saved = await repository.bookmarks();
    _sections.clear();
    _notify();
  }

  void hide(NewsArticle article) {
    hidden = <String>{...hidden, article.id};
    _sections.clear();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final abort = _feedAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _retry?.cancel();
    _publish?.cancel();
    _incoming.clear();
    super.dispose();
  }
}
