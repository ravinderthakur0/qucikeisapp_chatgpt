import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';
import 'news_sources.dart';
import 'feed_scan_pool.dart';
import 'rss_decoder.dart';
import 'rss_health.dart';

enum NewsLoadStage { region, sources, articles, preparing }

abstract interface class FeedProgress {
  void plan(List<NewsSource> sources);
  void started(String category);
  void finished(String category, {required bool failed});
  void scheduledRetry(String category);
}

class RefreshReport {
  const RefreshReport(
    this.affected,
    this.completed,
    this.failures, {
    this.busy = false,
  });
  final int affected;
  final int completed;
  final int failures;
  final bool busy;
}

class NewsRepository {
  NewsRepository(this.store, this.http, this.sources);

  final DocumentStore store;
  final BoundedHttp http;
  final NewsSources sources;
  static Future<(List<NewsArticle>, Map<String, List<Uri>>, DecodeCounts)>
  _parse(Uint8List bytes, NewsSource source, DateTime now, DateTime cutoff) =>
      Isolate.run(() {
        final counts = DecodeCounts();
        final options = <String, List<Uri>>{};
        final rows =
            const RssDecoder()
                .decode(
                  utf8.decode(bytes, allowMalformed: true),
                  source,
                  now,
                  imageOptions: options,
                  counts: counts,
                )
                .where((article) => !article.publishedAt.isBefore(cutoff))
                .toList()
              ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
        return (rows, options, counts);
      });
  final Map<Uri, ({DateTime time, Future<HttpPayload> response})> _downloads =
      {};
  final Map<Uri, Future<bool>> _images = {};
  final _inFlight = <Uri, Future<HttpPayload>>{};
  FeedScanPool? _activePool;

  void memoryPressure() {
    _downloads.clear();
    _images.clear();
    _activePool?.pressure();
  }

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
      article.feedId?.startsWith('rss-') == true
      ? '${article.region}:${article.city}:${article.category}:${article.id}'
      : article.region == null
      ? article.id
      : '${article.region}:${article.id}';

  Future<RefreshReport> refresh(
    NewsSelection selection, {
    String tab = 'My Feed',
    bool force = false,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle> articles)? onArticles,
    bool Function()? isCurrent,
    Future<bool> Function()? checkSelection,
    void Function(NewsLoadStage)? onStage,
    FeedProgress? progress,
  }) async {
    const String work = 'rss-refresh';
    final String owner =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 31)}';
    if (!await store.beginWork(work, owner, const Duration(minutes: 1))) {
      return const RefreshReport(0, 0, 0, busy: true);
    }
    try {
      var lastLease = DateTime.now();
      Future<bool> allowed() async {
        if (checkSelection != null && !await checkSelection()) return false;
        if (store is QuickiesStore &&
            DateTime.now().difference(lastLease).inSeconds >= 15) {
          if (!await (store as QuickiesStore).renewWork(work, owner)) {
            return false;
          }
          lastLease = DateTime.now();
        }
        return isCurrent?.call() ?? true;
      }

      return await _refresh(
        selection,
        tab,
        force,
        existing,
        onArticles,
        isCurrent ?? () => true,
        allowed,
        onStage,
        progress,
      );
    } finally {
      _activePool = null;
      await store.finishWork(work, owner);
    }
  }

  Future<RefreshReport> _refresh(
    NewsSelection selection,
    String tab,
    bool force,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle>)? onArticles,
    bool Function() selected,
    Future<bool> Function() allowed,
    void Function(NewsLoadStage)? onStage,
    FeedProgress? progress,
  ) async {
    bool current() => selected();
    final pool = _activePool = FeedScanPool(
      maximum: progress == null ? 8 : 28,
      initial: progress == null ? 3 : 6,
    );
    onStage?.call(NewsLoadStage.sources);
    final DateTime now = DateTime.now();
    final DateTime cutoff = now.subtract(const Duration(days: 7));
    final List<NewsArticle> previous = existing?.toList() ?? await cached();
    final Set<String> knownKeys = previous.map(cacheKey).toSet();
    final Set<String> counted = previous
        .where(
          (NewsArticle a) =>
              selection.includes(tab, a.category, a.region, a.city),
        )
        .map((NewsArticle a) => a.id)
        .toSet();
    final Set<Uri> knownImages = previous
        .map((NewsArticle a) => a.imageUrl)
        .whereType<Uri>()
        .toSet();
    final List<String> scopes = selection.scopes(tab).toList();
    final Set<Uri> forced = {};
    final List<String> topics =
        selection.categories
            .where(CatalogueCategories.baseline.contains)
            .toList()
          ..sort();
    final String readScope = '$tab:${topics.join(',')}';
    final health = sources.health ?? RssHealth(store, http);
    final reports = <Map<String, Object?>>[];
    Future<void> saveReports() async {
      if (reports.isEmpty) return;
      final batch = reports.toList();
      reports.clear();
      try {
        await health.enqueue(selection.country, batch);
      } on Exception {
        /* Telemetry must never stop ingestion. */
      }
    }

    int completed = 0;
    int failed = 0;
    int added = 0;
    for (final String scope in scopes) {
      if (!current()) break;
      final List<NewsSource> candidates =
          selection.scoped
                ? await sources.selected(selection, tab, force: force || progress != null)
                : (await sources.forScope(scope, force: force)).where((
                    NewsSource source,
                  ) {
                    final bool sharedDomestic =
                        source.category == domesticCategory(scope) &&
                        (selection.categories.contains(source.category) ||
                            selection.categories.contains('National')) &&
                        !countryTabs.containsKey(tab) &&
                        (source.region ?? 'CA') == selection.country &&
                        tab != 'World' &&
                        tab != 'Local' &&
                        !tab.startsWith('Local:');
                    if (!sharedDomestic &&
                        !selection.includes(
                          tab,
                          source.category,
                          source.region,
                        )) {
                      return false;
                    }
                    final String? city = selection.city?.toLowerCase();
                    final String? sourceCity = source.city
                        ?.trim()
                        .toLowerCase();
                    return scope != selection.region ||
                        city == null ||
                        sourceCity == null ||
                        sourceCity.isEmpty ||
                        sourceCity == city;
                  }).toList()
            ..sort((NewsSource a, NewsSource b) {
              final String? city = selection.city?.toLowerCase();
              final int cityOrder =
                  (a.city?.toLowerCase() == city && city != null ? 0 : 1)
                      .compareTo(
                        b.city?.toLowerCase() == city && city != null ? 0 : 1,
                      );
              final bool topical =
                  tab != 'My Feed' && !countryTabs.containsKey(tab);
              if (topical && (a.category == tab) != (b.category == tab)) {
                return a.category == tab ? -1 : 1;
              }
              final int byPriority = a.priority.compareTo(b.priority);
              if (cityOrder != 0) return cityOrder;
              if (byPriority != 0) return byPriority;
              final int knownResponse = _firstPageOrder(a)
                  .compareTo(_firstPageOrder(b));
              return knownResponse != 0 ? knownResponse : a.id.compareTo(b.id);
            });
      progress?.plan(candidates);
      final retry = <NewsSource>[];
      final phases = selection.scoped
          ? [
              for (int rank = 0; rank < 3; rank++)
                candidates.where((s) => s.priority == rank).toList(),
              candidates.where((s) => s.priority == 3).toList(),
              retry,
            ]
          : [candidates, retry];
      for (final entries in phases) {
        final retrying = identical(entries, retry);
        if (entries.isNotEmpty && current()) {
          onStage?.call(NewsLoadStage.articles);
        }
        if (retrying && entries.isNotEmpty) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        Future<void> worker(NewsSource source) async {
          if (!current()) return;
            progress?.started(source.category);
            final cooldown = 'rss-backoff:${source.url.host}';
            final scoped = selection.scoped;
            if (scoped) {
              final time = (await store.get(
                Buckets.providerCache,
                cooldown,
              ))?.payload['until'];
              if (time is int && time > DateTime.now().millisecondsSinceEpoch) {
                if (current()) {
                  progress?.finished(source.category, failed: true);
                }
                return;
              }
            }
            int received = 0, accepted = 0, rejected = 0, status = 0;
            String reason = '';
            Stopwatch? clock;
            DateTime? retryAt;
            final String key = scoped
                ? 'rss-v5:$scope:${source.region}:${source.city}:${source.category}:${source.url}'
                : 'rss-v4:$scope:$readScope:${source.url}:${source.category}';
            try {
              final StoredDocument? stamp = await store.get(
                Buckets.providerCache,
                key,
              );
              if (!current() ||
                  !force &&
                      stamp != null &&
                      now.difference(stamp.updatedAt) <
                          const Duration(minutes: 15)) {
                return;
              }
              if (!await allowed() || !current()) return;
              clock = Stopwatch()..start();
              final HttpPayload response = await _download(
                source.url,
                stamp,
                retrying || force && forced.add(source.url),
              );
              if (!current()) return;
              status = response.status;
              bool exhausted = true;
              bool usable = response.status == 304;
              if (response.status != 304) {
                final (parsed, options, counts) = await _parse(
                  response.bytes,
                  source,
                  now,
                  cutoff,
                );
                if (!current()) return;
                received = counts.received;
                rejected = counts.missing;
                if (scoped && received == 0) reason = 'empty';
                final validRows = <NewsArticle>[];
                final stagedKeys = <String>{};
                for (final NewsArticle article in parsed) {
                  if (!current()) {
                    exhausted = false;
                    break;
                  }
                  if (!selection.includes(
                    tab,
                    article.category,
                    article.region,
                    article.city,
                  )) {
                    continue;
                  }
                  if (knownKeys.contains(cacheKey(article)) || stagedKeys.contains(cacheKey(article))) {
                    usable = true;
                    continue;
                  }
                  NewsArticle? valid;
                  if (options[article.id]?.isNotEmpty ?? false) {
                    onStage?.call(NewsLoadStage.preparing);
                  }
                  for (final Uri image in options[article.id] ?? <Uri>[]) {
                    if (!current()) break;
                    try {
                      if (scoped && !await allowed()) {
                        return;
                      }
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
                  if (!current()) {
                    exhausted = false;
                    break;
                  }
                  if (valid == null) {
                    rejected++;
                    continue;
                  }
                  usable = true;
                  if (stagedKeys.add(cacheKey(valid))) validRows.add(valid);
                }
                final stored = validRows.where((row) => knownKeys.add(cacheKey(row))).toList();
                if (stored.isNotEmpty) {
                  try {
                    await store.putMany(Buckets.articles, [
                      for (final row in stored)
                        StoredDocument(cacheKey(row), row.toJson(), row.publishedAt),
                    ]);
                  } on Exception {
                    knownKeys.removeAll(stored.map(cacheKey));
                    rethrow;
                  }
                  accepted = stored.length;
                  added += stored.where((article) => counted.add(article.id)).length;
                  if (current()) onArticles?.call(stored);
                }
              }
              if (scoped && status != 304 && !usable && reason.isEmpty) {
                reason = rejected > 0 ? 'invalid' : 'empty';
              }
              if (exhausted && usable && current()) {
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
            } on HttpFailure catch (error) {
              status = error.status;
              reason = switch (status) {
                429 => 'rate_limited',
                401 || 403 || 451 => 'blocked',
                _ => 'http',
              };
              if (scoped && (status == 429 || error.retryAfter != null)) {
                final value = error.retryAfter ?? '';
                DateTime until = DateTime.now().add(
                  Duration(
                    seconds: int.tryParse(value)?.clamp(1, 86400) ?? 900,
                  ),
                );
                try {
                  until = HttpDate.parse(value);
                } on Exception {
                  /* delay seconds or absent */
                }
                retryAt = until;
                if (until.difference(DateTime.now()) <= const Duration(seconds: 12)) {
                  pool.delayHost(source.url.host, until);
                }
                await store.put(
                  Buckets.providerCache,
                  StoredDocument(cooldown, {
                    'until': until.millisecondsSinceEpoch,
                  }, now),
                );
              }
            } on TimeoutException {
              reason = 'timeout';
            } on Exception {
              reason = status != 0
                  ? 'invalid'
                  : (clock?.elapsed.inSeconds ?? 0) >= 7
                  ? 'timeout'
                  : 'network';
            } finally {
              if (clock != null && current()) {
                clock.stop();
                final temporary = status == 408 || status == 425 || status >= 500 ||
                    reason == 'network' || reason == 'timeout';
                final shortBackoff = retryAt != null &&
                    retryAt.difference(DateTime.now()) <= const Duration(seconds: 12);
                pool.observe(clock.elapsed,
                  congested: temporary || status == 429,
                );
                completed++;
                if (reason.isNotEmpty) {
                  failed++;
                  if (!retrying && (temporary || (status == 429 && shortBackoff))) {
                    if (retryAt == null || shortBackoff) {
                      retry.add(source);
                      progress?.scheduledRetry(source.category);
                    }
                  }
                }
                if (scoped) {
                  reports.add({
                    'url': source.url.toString(),
                    'status': status,
                    'reason': reason,
                    'elapsedMs': clock.elapsedMilliseconds,
                    'received': received,
                    'accepted': accepted,
                    'imageRejected': rejected,
                  });
                  if (reports.length >= 25) await saveReports();
                }
              }
              if (current()) {
                progress?.finished(source.category, failed: reason.isNotEmpty);
              }
            }
        }

        await pool.run(
          entries,
          hostOf: (source) => source.url.host,
          work: worker,
          isCurrent: current,
        );
        await saveReports();
      }
    }
    if (selection.scoped) unawaited(health.flush());
    if (current() && added > 0) {
      await store.prune(Buckets.articles, maxEntries: 20000, before: cutoff);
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
    final running = _inFlight[url];
    if (running != null) {
      final result = await running;
      if (result.status != 304 || stamp != null) return result;
    }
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
    if (_downloads.length >= 8) _downloads.remove(_downloads.keys.first);
    final Future<HttpPayload> response = http.get(
      url,
      limit: 4 * 1024 * 1024,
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
    _inFlight[url] = response;
    try {
      return await response;
    } on Exception {
      if (identical(_downloads[url]?.response, response)) {
        _downloads.remove(url);
      }
      rethrow;
    } finally {
      if (identical(_inFlight[url], response)) _inFlight.remove(url);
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
    final bool? quick = await _imageDimensionsOkay(response);
    if (quick != null) return quick;
    if (response.status != 206 && response.bytes.length < 96 * 1024) {
      return false;
    }
    final HttpPayload larger = await http.get(
      url,
      limit: 512 * 1024,
      prefixOnly: true,
      deadline: const Duration(seconds: 3),
      headers: const <String, String>{'Accept': 'image/*'},
    );
    return await _imageDimensionsOkay(larger) ?? false;
  }

  Future<bool?> _imageDimensionsOkay(HttpPayload response) async {
    if (response.bytes.isEmpty ||
        (response.headers['content-type'] ?? '').startsWith('text/')) {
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
      return null;
    } finally {
      buffer.dispose();
    }
  }
}
