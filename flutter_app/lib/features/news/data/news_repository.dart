import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import 'news_sources.dart';
import 'rss_decoder.dart';

class RefreshReport {
  const RefreshReport(this.affected, this.completed, this.failures);
  final int affected;
  final int completed;
  final int failures;
}

class NewsRepository {
  NewsRepository(this.store, this.http, this.sources);

  final DocumentStore store;
  final BoundedHttp http;
  final NewsSources sources;
  final RssDecoder decoder = const RssDecoder();
  final Map<Uri, ({DateTime time, Future<HttpPayload> response})> _downloads =
      {};
  final Map<Uri, Future<bool>> _images = {};
  String? _nextMyFeedScope;

  Future<List<NewsArticle>> cached() => _articles(Buckets.articles);
  Future<List<NewsArticle>> bookmarks() => _articles(Buckets.bookmarks);
  Future<List<NewsArticle>> _articles(String bucket) async =>
      (await store.read(bucket))
          .map((StoredDocument row) => NewsArticle.fromJson(row.payload))
          .toList();

  Future<void> save(NewsArticle article) => store.put(
    Buckets.bookmarks,
    StoredDocument(article.id, article.toJson(), DateTime.now()),
  );

  Future<void> unsave(NewsArticle article) =>
      store.delete(Buckets.bookmarks, article.id);

  static String cacheKey(NewsArticle article) =>
      article.region == null ? article.id : '${article.region}:${article.id}';

  Future<RefreshReport> refresh(
    NewsSelection selection, {
    String tab = 'My Feed',
    bool force = false,
    int limit = 10,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle> articles)? onArticles,
    bool Function()? isCurrent,
  }) async {
    const String work = 'rss-refresh';
    final String owner =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 31)}';
    if (!await store.beginWork(work, owner, const Duration(minutes: 5))) {
      return const RefreshReport(0, 0, 0);
    }
    try {
      return await _refresh(
        selection,
        tab,
        force,
        limit,
        existing,
        onArticles,
        isCurrent ?? () => true,
      );
    } finally {
      await store.finishWork(work, owner);
    }
  }

  Future<RefreshReport> _refresh(
    NewsSelection selection,
    String tab,
    bool force,
    int limit,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle>)? onArticles,
    bool Function() current,
  ) async {
    final DateTime now = DateTime.now();
    final DateTime cutoff = now.subtract(const Duration(days: 7));
    final List<NewsArticle> previous = existing?.toList() ?? await cached();
    final Set<String> knownKeys = previous.map(cacheKey).toSet();
    final Set<String> counted = previous
        .where((NewsArticle a) => selection.includes(tab, a.category, a.region))
        .map((NewsArticle a) => a.id)
        .toSet();
    final Set<Uri> knownImages = previous
        .map((NewsArticle a) => a.imageUrl)
        .whereType<Uri>()
        .toSet();
    final List<String> scopes = selection.scopes(tab).toList();
    final Set<Uri> forced = {};
    final int start = scopes.indexOf(_nextMyFeedScope ?? '');
    if (tab == 'My Feed' && !force && start > 0) {
      scopes.addAll(scopes.sublist(0, start));
      scopes.removeRange(0, start);
    }
    int completed = 0;
    int failed = 0;
    int added = 0;
    for (final String scope in scopes) {
      if (!current() || added >= limit) break;
      final List<NewsSource> entries =
          (await sources.forScope(scope, force: force)).where((
            NewsSource source,
          ) {
            if (!selection.includes(tab, source.category, source.region)) {
              return false;
            }
            final String? city = selection.city?.toLowerCase();
            final String? sourceCity = source.city?.trim().toLowerCase();
            return scope != selection.region ||
                city == null ||
                sourceCity == null ||
                sourceCity.isEmpty ||
                sourceCity == city;
          }).toList()..sort((NewsSource a, NewsSource b) {
            final String? city = selection.city?.toLowerCase();
            final int cityOrder =
                (a.city?.toLowerCase() == city && city != null ? 0 : 1)
                    .compareTo(
                      b.city?.toLowerCase() == city && city != null ? 0 : 1,
                    );
            final int byPriority = a.priority.compareTo(b.priority);
            if (cityOrder != 0) return cityOrder;
            if (byPriority != 0) return byPriority;
            final int knownResponse = _firstPageOrder(a)
                .compareTo(_firstPageOrder(b));
            return knownResponse != 0 ? knownResponse : a.id.compareTo(b.id);
          });
      for (
        int i = 0;
        current() && added < limit && i < entries.length;
        i += 3
      ) {
        await Future.wait(
          entries.skip(i).take(3).map((NewsSource source) async {
            if (!current() || added >= limit) return;
            final String key = 'rss-v2:$scope:${source.url}:${source.category}';
            try {
              final StoredDocument? stamp = await store.get(
                Buckets.providerCache,
                key,
              );
              if (!current() ||
                  added >= limit ||
                  !force &&
                      stamp != null &&
                      now.difference(stamp.updatedAt) <
                          const Duration(minutes: 15)) {
                return;
              }
              final HttpPayload response = await _download(
                source.url,
                stamp,
                force && forced.add(source.url),
              );
              if (!current()) return;
              bool exhausted = true;
              if (response.status != 304) {
                final String raw = utf8.decode(
                  response.bytes,
                  allowMalformed: true,
                );
                final Map<String, List<Uri>> options = {};
                final List<NewsArticle> parsed =
                    decoder
                        .decode(raw, source, now, imageOptions: options)
                        .where(
                          (NewsArticle article) =>
                              !article.publishedAt.isBefore(cutoff),
                        )
                        .toList()
                      ..sort(
                        (NewsArticle a, NewsArticle b) =>
                            b.publishedAt.compareTo(a.publishedAt),
                      );
                final DateTime validationDeadline = DateTime.now().add(
                  const Duration(seconds: 7),
                );
                for (final NewsArticle article in parsed) {
                  if (!current() ||
                      added >= limit ||
                      DateTime.now().isAfter(validationDeadline)) {
                    exhausted = false;
                    break;
                  }
                  if (!selection.includes(
                        tab,
                        article.category,
                        article.region,
                      ) ||
                      knownKeys.contains(cacheKey(article))) {
                    continue;
                  }
                  NewsArticle? valid;
                  for (final Uri image in options[article.id] ?? <Uri>[]) {
                    if (!current() || added >= limit) break;
                    try {
                      if (knownImages.contains(image) ||
                          await _validImage(image)) {
                        valid = article.withImage(image);
                        knownImages.add(image);
                        break;
                      }
                    } on Exception {
                      exhausted = false;
                    }
                  }
                  if (!current() || added >= limit) {
                    exhausted = false;
                    break;
                  }
                  if (valid == null || !knownKeys.add(cacheKey(valid))) {
                    continue;
                  }
                  if (counted.add(valid.id)) added++;
                  await store.put(
                    Buckets.articles,
                    StoredDocument(
                      cacheKey(valid),
                      valid.toJson(),
                      valid.publishedAt,
                    ),
                  );
                  if (current()) onArticles?.call(<NewsArticle>[valid]);
                }
              }
              if (exhausted && current()) {
                await store.put(
                  Buckets.providerCache,
                  StoredDocument(key, <String, Object?>{
                    'etag': response.headers['etag'] ?? stamp?.payload['etag'],
                    'modified':
                        response.headers['last-modified'] ??
                        stamp?.payload['modified'],
                  }, now),
                );
              }
            } on Exception {
              failed++;
            } finally {
              completed++;
            }
          }),
        );
      }
      if (tab == 'My Feed' && added >= limit) {
        _nextMyFeedScope = scopes[(scopes.indexOf(scope) + 1) % scopes.length];
      }
    }
    if (current() && added > 0) {
      await store.prune(Buckets.articles, maxEntries: 3500, before: cutoff);
    }
    return RefreshReport(added, completed, failed);
  }

  static int _firstPageOrder(NewsSource source) =>
      source.url.host == 'globalnews.ca' &&
          <String>{'/canada/feed/', '/world/feed/'}.contains(source.url.path)
      ? 0
      : 1;

  Future<HttpPayload> _download(
    Uri url,
    StoredDocument? stamp,
    bool force,
  ) async {
    final DateTime now = DateTime.now();
    final existing = _downloads[url];
    if (!force &&
        existing != null &&
        now.difference(existing.time) < const Duration(minutes: 5)) {
      final HttpPayload response = await existing.response;
      if (response.status != 304 || stamp != null) return response;
      final replacement = _downloads[url];
      if (replacement != null &&
          !identical(existing.response, replacement.response)) {
        return replacement.response;
      }
    }
    if (_downloads.length >= 16) _downloads.remove(_downloads.keys.first);
    final Future<HttpPayload> response = http.get(
      url,
      limit: 2 * 1024 * 1024,
      deadline: const Duration(seconds: 7),
      headers: <String, String>{
        'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml',
        if (stamp?.payload['etag'] case final String value)
          'If-None-Match': value,
        if (stamp?.payload['modified'] case final String value)
          'If-Modified-Since': value,
      },
    );
    _downloads[url] = (time: now, response: response);
    try {
      return await response;
    } on Exception {
      if (identical(_downloads[url]?.response, response)) {
        _downloads.remove(url);
      }
      rethrow;
    }
  }

  Future<bool> _validImage(Uri url) async {
    final Future<bool>? existing = _images[url];
    if (existing != null) return existing;
    if (_images.length >= 256) _images.remove(_images.keys.first);
    final Future<bool> check = _imageOkay(url)
        .onError<HttpFailure>((HttpFailure error, StackTrace stack) {
          if (error.status == 404 || error.status == 410) return false;
          Error.throwWithStackTrace(error, stack);
        });
    _images[url] = check;
    try {
      return await check;
    } on Exception {
      _images.remove(url);
      rethrow;
    }
  }

  Future<bool> _imageOkay(Uri url) async {
    final HttpPayload response = await http.get(
      url,
      limit: 96 * 1024,
      prefixOnly: true,
      deadline: const Duration(seconds: 3),
      headers: <String, String>{'Range': 'bytes=0-98303', 'Accept': 'image/*'},
    );
    if ((response.headers['content-type'] ?? '').startsWith('text/')) {
      return false;
    }
    final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(
      response.bytes,
    );
    try {
      final ui.ImageDescriptor image = await ui.ImageDescriptor.encoded(buffer);
      try {
        return image.width >= 120 && image.height >= 80;
      } finally {
        image.dispose();
      }
    } on Exception {
      return false;
    } finally {
      buffer.dispose();
    }
  }
}
