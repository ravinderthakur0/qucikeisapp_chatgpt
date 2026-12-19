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
  final Map<String, int> _limits = {};
  final Map<String, List<String>> _readingOrder = {};
  final Map<String, NewsArticle> _articles = {};
  final Set<String> _checkedEditorial = {};
  final Map<String, DateTime> _lastRefresh = {};
  NewsSelection selection = const NewsSelection();
  String remoteResearch = '';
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
    final prompt = fields['masterPrompt'];
    if (prompt is String) remoteResearch = prompt;
    _notify();
  }

  List<ReaderAnnouncement> announcements = [];
  LoadState<List<NewsArticle>> state = const NotLoaded<List<NewsArticle>>();
  List<NewsArticle> saved = [];
  Set<String> hidden = {};
  String? regionLabel;
  Map<String, String> additionalRegions = {};
  String? get region => selection.region;
  String _active = 'My Feed';
  int _generation = 0;
  bool _pending = false;
  bool _readerVisible = true;
  bool refreshing = false;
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

  List<StoryCluster> section(String category) =>
      _sections.putIfAbsent(category, () => _computeSection(category));

  List<StoryCluster> _computeSection(String tab) {
    final List<StoryCluster> stories = clusterStories(
      _articles.values.where(
        (NewsArticle item) =>
            item.imageUrl != null &&
            !hidden.contains(item.id) &&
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
    final String? city = selection.city?.toLowerCase();
    final List<StoryCluster> ranked = tab == 'My Feed'
        ? ranking.rank(stories, DateTime.now())
        : tab == 'Local' && city != null
        ? <StoryCluster>[
            ...stories.where(
              (StoryCluster story) => story.lead.city?.toLowerCase() == city,
            ),
            ...stories.where(
              (StoryCluster story) => story.lead.city?.toLowerCase() != city,
            ),
          ]
        : stories;
    final List<String>? order = _readingOrder[tab];
    if (order == null) return ranked.take(_limits[tab] ?? 10).toList();
    final Map<String, StoryCluster> byId = {
      for (final StoryCluster story in ranked) story.id: story,
    };
    return <StoryCluster>[
      for (final String id in order)
        if (byId.remove(id) case final StoryCluster item) item,
      ...byId.values,
    ].take(_limits[tab] ?? 10).toList();
  }

  Future<void> load() async {
    final results = await (
      repository.cached(),
      repository.bookmarks(),
      ranking.load(),
    ).wait;
    saved = results.$2;
    _merge(results.$1);
  }

  void configure(
    NewsSelection value,
    String? label,
    Map<String, String> following,
  ) {
    final bool changed =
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
    _limits.clear();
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
    } else {
      _pending = false;
      _invalidate();
    }
  }

  void refreshIfStale() {
    if (!_readerVisible || identifyingRegion || _disposed || _preparing || _quiet) return;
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
    _readingOrder[category] = stories
        .map((StoryCluster story) => story.id)
        .toList();
    if (category != _active || index < stories.length - 3) return;
    if (index >= (_limits[category] ?? 10) - 3) {
      _limits[category] = (_limits[category] ?? 10) + 10;
      _sections.remove(category);
      _notify();
    }
    if (section(category).length < (_limits[category] ?? 10) && !refreshing) {
      unawaited(refresh());
    }
  }

  Completer<void>? _idle;
  bool _preparing = false;
  DateTime? _quietUntil;
  bool get _quiet => _quietUntil?.isAfter(DateTime.now()) ?? false;

  void holdPreparedFeed([DateTime? since]) {
    _quietUntil = (since ?? DateTime.now()).add(const Duration(minutes: 10));
  }

  Future<void> prepareFeed(FeedProgress progress, {required bool force}) async {
    _preparing = true;
    report = null;
    _pending = false;
    _readerVisible = true;
    _active = 'My Feed';
    _readingOrder.clear();
    _limits.clear();
    _sections.clear();
    _invalidate();
    final generation = _generation;
    try {
      await _idle?.future;
      for (var attempt = 0; !_disposed && generation == _generation; attempt++) {
        await refresh(force: force, progress: progress);
        if (report?.busy != true) break;
        if (attempt >= 60) throw StateError('News storage is busy');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      _publish?.cancel();
      _publish = null;
      _updateState();
    } finally {
      _preparing = false;
      holdPreparedFeed();
    }
  }

  Future<void> refresh({bool force = false, FeedProgress? progress}) async {
    if (_disposed ||
        progress == null && (_preparing || _quiet && !force) ||
        !_readerVisible && !force ||
        selection.scoped && selection.categories.length == 1) {
      return;
    }
    if (refreshing) {
      if (_runningGeneration != _generation) _pending = true;
      return;
    }
    if (force) _retryCount = 0;
    final int generation = _generation;
    _runningGeneration = generation;
    final String tab = _active;
    final NewsSelection plan = selection;
    bool current() => !_disposed && generation == _generation;
    refreshing = true;
    final idle = _idle = Completer<void>();
    stage = NewsLoadStage.sources;
    _retry?.cancel();
    _retry = null;
    if (section(tab).isEmpty) _notify();
    if (force) _configuration = null;
    final configuration = _configuration ??= _loadConfiguration();
    final editorial = !plan.scoped || plan.country == 'CA'
        ? _editorial(plan, tab, current)
        : Future<void>.value();
    if (progress == null) {
      unawaited(configuration);
      unawaited(editorial);
    }
    try {
      final int goal = (_limits[tab] ?? 10) - section(tab).length;
      report = await repository.refresh(
        plan,
        tab: tab,
        force: force,
        limit: force || goal <= 0 ? 10 : goal,
        existing: _articles.values,
        progress: progress,
        onArticles: (articles) => _merge(articles, incremental: true),
        isCurrent: current,
        onStage: (NewsLoadStage value) {
          if (current() && value.index > (stage?.index ?? -1)) {
            stage = value;
            if (plan.scoped && section(tab).isEmpty) _notify();
          }
        },
      );
      if (progress != null) await Future.wait([configuration, editorial]);
      if (current() && report?.busy == true) {
        final List<NewsArticle> cached = await repository.cached();
        if (current()) _merge(cached);
      } else if (current() &&
          (plan.scoped || (report?.failures ?? 0) == 0) &&
          section(tab).isNotEmpty) {
        _lastRefresh[tab] = DateTime.now();
      }
    } on Exception catch (error) {
      repository.sources.health?.failure('rss_sync', 'reader', error);
      if (current()) {
        state = LoadFailed<List<NewsArticle>>(
          'News is temporarily unavailable.',
          state.value,
        );
      }
    } finally {
      refreshing = false;
      _idle = null;
      idle.complete();
      stage = null;
      if (current() && canRetry(tab)) _notify();
      if (_pending && !_disposed && !_preparing) {
        _pending = false;
        unawaited(refresh());
      } else if (current() &&
          !_preparing &&
          (!plan.scoped || report?.busy == true) &&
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
        _merge(bundles.expand((bundle) => bundle.articles));
      }
    } on Exception {
      _checkedEditorial.remove(scope);
    }
  }

  void _merge(Iterable<NewsArticle> articles, {bool incremental = false}) {
    final hadVisibleStories = section(_active).isNotEmpty;
    final affected = <String>{};
    for (final NewsArticle article in articles) {
      final key = NewsRepository.cacheKey(article);
      if (_articles.containsKey(key)) continue;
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
      final existing = _sections.remove(tab);
      if (existing != null && existing.isNotEmpty) {
        _readingOrder.putIfAbsent(
          tab,
          () => existing.map((story) => story.id).toList(),
        );
      }
    }
    _updateState();
    if (!incremental || !hadVisibleStories) {
      _publish?.cancel();
      _publish = null;
      _notify();
    } else if (affected.isNotEmpty) {
      _publish ??= Timer(const Duration(milliseconds: 120), () {
        _publish = null;
        _notify();
      });
    }
  }

  void _updateState() {
    state = DataReady<List<NewsArticle>>(
      _articles.values
          .where(
            (a) =>
                !selection.scoped ||
                selection.includes('My Feed', a.category, a.region, a.city),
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

  Future<void> toggleBookmark(NewsArticle article) async {
    if (saved.any((NewsArticle item) => item.id == article.id)) {
      await repository.unsave(article);
    } else {
      await repository.save(article);
      await ranking.record(article, ReaderSignal.bookmark);
    }
    saved = await repository.bookmarks();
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
    _retry?.cancel();
    _publish?.cancel();
    super.dispose();
  }
}
