import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/models/news_article.dart';
import '../../../core/state/load_state.dart';
import '../data/news_repository.dart';
import '../data/news_sources.dart';
import '../data/published_reader.dart';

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
  String remoteResearch = '';
  int? adFrequency;
  List<String>? externalProviders;
  int _refreshMinutes = 15;
  Future<void>? _configuration;
  Future<void> _loadConfiguration() async {
    final fields = await published.editorial();
    if (_disposed) return;
    // The admin kill switch takes precedence over the five-story cadence.
    adFrequency = fields['adsEnabled'] == true ? 5 : null;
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
      category == _active && !refreshing && !identifyingRegion;

  List<StoryCluster> section(String category) =>
      _sections.putIfAbsent(category, () => _computeSection(category));

  List<StoryCluster> _computeSection(String tab) {
    final List<StoryCluster> stories = clusterStories(
      _articles.values.where(
        (NewsArticle item) =>
            item.imageUrl != null &&
            !hidden.contains(item.id) &&
            selection.includes(tab, item.category, item.region, item.city),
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
    announcements = [];
    _updateState();
    _checkedEditorial.clear();
    _lastRefresh.clear();
    _readingOrder.clear();
    _sections.clear();
    _active = 'My Feed';
    _invalidate();
  }

  void select(String category) {
    if (_active == category || !selection.categories.contains(category)) return;
    _active = category;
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
    if (!_readerVisible || identifyingRegion || _disposed) return;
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
  }

  void holdPreparedFeed([DateTime? prepared]) {
    for (final tab in selection.categories) {
      _lastRefresh[tab] = prepared ?? DateTime.now();
    }
  }

  Future<void> prepareFeed(FeedProgress progress, {required int revision, required bool force}) async {
    final generation = _generation;
    bool current() => !_disposed && generation == _generation;
    unawaited(_configuration ??= _loadConfiguration());
    if (selection.country == 'CA') unawaited(_editorial(selection, 'My Feed', current));
    for (var retry = 0; retry < 6 && current(); retry++) {
      report = await repository.refresh(
        selection,
        force: force,
        progress: progress,
        preparationRevision: revision,
        existing: _articles.values,
        isCurrent: current,
      );
      if (report?.busy != true) {
        final prepared = await repository.cached();
        if (current()) _merge(prepared);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw StateError('Another news refresh is still active.');
  }

  Future<void> refresh({bool force = false}) async {
    if (_disposed ||
        !_readerVisible && !force ||
        selection.categories.length == 1) {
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
    stage = NewsLoadStage.sources;
    _retry?.cancel();
    _retry = null;
    if (section(tab).isEmpty) _notify();
    if (force) _configuration = null;
    unawaited(_configuration ??= _loadConfiguration());
    if (plan.country == 'CA') {
      unawaited(_editorial(plan, tab, current));
    }
    try {
      report = await repository.refresh(
        plan,
        tab: tab,
        force: force,
        existing: _articles.values,
        onArticles: (articles) => _merge(articles, incremental: true),
        isCurrent: current,
        onStage: (NewsLoadStage value) {
          if (current() && value.index > (stage?.index ?? -1)) {
            stage = value;
            if (section(tab).isEmpty) _notify();
          }
        },
      );
      if (current() && report?.busy == true) {
        final List<NewsArticle> cached = await repository.cached();
        if (current()) _merge(cached);
      } else if (current() && section(tab).isNotEmpty) {
        _lastRefresh[tab] = DateTime.now();
      }
    } on Exception {
      if (current()) {
        state = LoadFailed<List<NewsArticle>>(
          'News is temporarily unavailable.',
          state.value,
        );
      }
    } finally {
      refreshing = false;
      stage = null;
      if (current() && canRetry(tab)) _notify();
      if (_pending && !_disposed) {
        _pending = false;
        unawaited(refresh());
      } else if (current() &&
          report?.busy == true &&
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
      _ => plan.country,
    };
    if (scope == 'CA' &&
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
      if (announcements.isNotEmpty) _notify();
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
      final category = article.category;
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
            (a) => selection.includes('My Feed', a.category, a.region, a.city),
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
