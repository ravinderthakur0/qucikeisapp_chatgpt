import 'package:flutter/foundation.dart';

import '../../../core/models/news_article.dart';
import '../../../core/state/load_state.dart';
import '../data/news_repository.dart';
import '../domain/story_cluster.dart';

class NewsController extends ChangeNotifier {
  NewsController(this.repository);

  final NewsRepository repository;
  LoadState<List<NewsArticle>> state = const NotLoaded<List<NewsArticle>>();
  List<NewsArticle> saved = <NewsArticle>[];
  Set<String> hidden = <String>{};
  String? region;
  String? regionLabel;
  Map<String, String> additionalRegions = <String, String>{};
  bool _regionRefreshPending = false;
  bool refreshing = false;
  RefreshReport? report;
  int completed = 0;
  int total = 0;
  bool _disposed = false;

  List<StoryCluster> section(String category) {
    final Iterable<NewsArticle> all = (state.value ?? <NewsArticle>[]).where(
      (NewsArticle item) => !hidden.contains(item.id),
    );
    final String? additional = category.startsWith('Local:') ? category.substring(6) : null;
    return clusterStories(all.where((NewsArticle item) => switch (category) {
      _ when additional != null => item.region == additional,
      'Local' => region != null && item.region == region,
      'My Feed' => item.region == null || item.region == region,
      'US' => item.region == 'US' || item.category == 'US',
      _ => item.category == category && item.region == null,
    }));
  }

  Future<void> load() async {
    final List<NewsArticle> cached = await repository.cached();
    saved = await repository.bookmarks();
    state = DataReady<List<NewsArticle>>(cached);
    _notify();
  }

  Future<void> refresh({bool force = false}) async {
    if (refreshing || _disposed) return;
    refreshing = true;
    completed = 0;
    total = 0;
    final List<NewsArticle>? latest = state.value;
    state = Loading<List<NewsArticle>>(latest);
    _notify();
    try {
      report = await repository.refresh(<String>[?region, ...additionalRegions.keys], force: force, onProgress: (int current, int count) {
        completed = current;
        total = count;
        _notify();
      });
      final List<NewsArticle> articles = await repository.cached();
      state = articles.isEmpty && (report?.failures ?? 0) > 0
          ? const LoadFailed<List<NewsArticle>>('News is unavailable. Try refreshing again.')
          : DataReady<List<NewsArticle>>(articles);
    } on Exception {
      state = LoadFailed<List<NewsArticle>>('Could not refresh news.', latest);
    } finally {
      refreshing = false;
      _notify();
      if (_regionRefreshPending && !_disposed) {
        _regionRefreshPending = false;
        await refresh();
      }
    }
  }

  Future<void> chooseRegion(String? value, {String? label}) async {
    region = value;
    regionLabel = label;
    await updateAdditionalRegions(additionalRegions);
  }

  Future<void> updateAdditionalRegions(Map<String, String> value) async {
    additionalRegions = <String, String>{...value}..remove(region);
    _notify();
    if (refreshing) {
      _regionRefreshPending = true;
    } else {
      await refresh();
    }
  }

  String categoryLabel(String name) => switch (name) {
    'Local' => regionLabel ?? name,
    _ when name.startsWith('Local:') => additionalRegions[name.substring(6)] ?? name.substring(6),
    _ => name,
  };

  Future<void> toggleBookmark(NewsArticle article) async {
    if (saved.any((NewsArticle item) => item.id == article.id)) {
      await repository.unsave(article);
    } else {
      await repository.save(article);
    }
    saved = await repository.bookmarks();
    _notify();
  }

  void hide(NewsArticle article) {
    hidden = <String>{...hidden, article.id};
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
