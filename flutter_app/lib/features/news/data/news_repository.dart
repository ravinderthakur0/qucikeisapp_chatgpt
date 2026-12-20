import 'dart:async';
import 'dart:collection';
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
import 'feed_scan_checkpoint.dart';
import 'feed_scan_pool.dart';
import 'news_sources.dart';
import 'rss_decoder.dart';
import 'rss_health.dart';

abstract interface class FeedProgress {
  void plan(List<NewsSource> sources);
  void started(String category);
  void finished(String category, {required bool failed});
  void scheduledRetry(String category);
}

enum NewsLoadStage { region, sources, articles, preparing }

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
  _parse(Uint8List bytes, NewsSource source, DateTime now, DateTime cutoff, bool repair) =>
      Isolate.run(() {
        final counts = DecodeCounts();
        final options = <String, List<Uri>>{};
        final rows =
            const RssDecoder()
                .decode(
                  repair
                      ? RssDecoder.repair(utf8.decode(bytes, allowMalformed: true))
                      : utf8.decode(bytes, allowMalformed: true),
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

  FeedScanPool? _pool;
  void memoryPressure() => _pool?.pressure();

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
    FeedProgress? progress,
    int? preparationRevision,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle> articles)? onArticles,
    bool Function()? isCurrent,
    Future<bool> Function()? checkSelection,
    void Function(NewsLoadStage)? onStage,
  }) async {
    const String work = 'rss-refresh';
    final lease = Duration(seconds: preparationRevision == null ? 60 : 9);
    final String owner =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 31)}';
    if (!await store.beginWork(work, owner, lease)) {
      return const RefreshReport(0, 0, 0, busy: true);
    }
    try {
      var lastLease = DateTime.now();
      Future<bool> allowed() async {
        if (checkSelection != null && !await checkSelection()) return false;
        if (store is QuickiesStore &&
            DateTime.now().difference(lastLease).inSeconds >= 3) {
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
        progress,
        preparationRevision,
        existing,
        onArticles,
        isCurrent ?? () => true,
        allowed,
        onStage,
      );
    } finally {
      await store.finishWork(work, owner);
    }
  }

  Future<RefreshReport> _refresh(
    NewsSelection selection,
    String tab,
    bool force,
    FeedProgress? progress,
    int? preparationRevision,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle>)? onArticles,
    bool Function() selected,
    Future<bool> Function() allowed,
    void Function(NewsLoadStage)? onStage,
  ) async {
    bool current() => selected();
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
    final health = RssHealth(store, http);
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
    if (scopes.isEmpty || !current()) return const RefreshReport(0, 0, 0);
    final selectedSources = await sources.selected(selection, tab, force: force);
    final candidates = [
      for (var rank = 0; rank <= 3; rank++)
        ...selectedSources.where((source) => source.priority == rank),
    ];
    progress?.plan(candidates);
    final journal = preparationRevision == null ? null : FeedScanCheckpoint(store, preparationRevision);
    final receipts = await journal?.load() ?? {};
    final attempts = <String, int>{};
    final pending = <NewsSource>[];
    String sourceKey(NewsSource source) => '${source.region}:${source.city}:${source.category}:${source.url}';
    for (final source in candidates) {
      final receipt = receipts[sourceKey(source)];
      if (receipt != null && (receipt.done || receipt.attempts >= 3)) {
        progress?.finished(source.category, failed: receipt.reason.isNotEmpty);
      } else {
        attempts[sourceKey(source)] = receipt?.attempts ?? 0;
        pending.add(source);
      }
    }
    final pool = _pool = FeedScanPool(maximum: progress == null ? 8 : 50);
    try {
      var entries = pending;
      for (var pass = 0; pass < 3 && entries.isNotEmpty && current(); pass++) {
        if (pass > 0) await Future<void>.delayed(Duration(milliseconds: 650 * pass));
        final retry = <NewsSource>[];
        onStage?.call(NewsLoadStage.articles);
        await pool.run(
          entries,
          hostOf: (source) => source.url.host,
          isCurrent: current,
          work: (source) async {
            if (!await allowed()) return;
            final id = sourceKey(source);
            final attempt = (attempts[id] ?? 0) + 1;
            if (attempt > 3) return;
            progress?.started(source.category);
            final time = Stopwatch()..start();
            var status = 0, received = 0, rejected = 0, accepted = 0;
            var reason = '';
            var repair = receipts[id]?.reason == 'invalid';
            var imageUnavailable = false;
            DateTime? retryAt;
            final cooldown = 'rss-backoff:${source.url.host}';
            final key = 'rss-v5:${scopes.first}:$id';
            try {
              final savedCooldown = (await store.get(Buckets.providerCache, cooldown))?.payload['until'];
              if (savedCooldown is int && savedCooldown > DateTime.now().millisecondsSinceEpoch) {
                reason = 'rate_limited';
                return;
              }
              final stamp = await store.get(Buckets.providerCache, key);
              if (!force && stamp != null &&
                  now.difference(stamp.updatedAt) < const Duration(minutes: 15)) {
                return;
              }
              attempts[id] = attempt;
              await journal?.save(id, attempt, done: false, reason: 'interrupted');
              final response = await _download(source.url, repair ? null : stamp, force || attempt > 1);
              status = response.status;
              if (status != 304) {
                final (parsed, options, counts) = await _parse(response.bytes, source, now, cutoff, repair);
                received = counts.received;
                rejected = counts.missing;
                final staged = <NewsArticle>[];
                Future<void> saveArticles() async {
                  final rows = staged.where((row) => knownKeys.add(cacheKey(row))).toList();
                  staged.clear();
                  if (rows.isEmpty) return;
                  try {
                    await store.putMany(Buckets.articles, [
                      for (final row in rows) StoredDocument(cacheKey(row), row.toJson(), row.publishedAt),
                    ]);
                  } on Exception {
                    knownKeys.removeAll(rows.map(cacheKey));
                    rethrow;
                  }
                  accepted += rows.length;
                  added += rows.where((row) => counted.add(row.id)).length;
                  if (current()) onArticles?.call(rows);
                }
                for (final article in parsed) {
                  if (!current()) break;
                  if (!selection.includes(tab, article.category, article.region, article.city) ||
                      knownKeys.contains(cacheKey(article))) {
                    continue;
                  }
                  NewsArticle? valid;
                  for (final image in options[article.id] ?? const <Uri>[]) {
                    if (!current()) break;
                    try {
                      onStage?.call(NewsLoadStage.preparing);
                      if (knownImages.contains(image) || await _validImage(image)) {
                        valid = article.withImage(image);
                        knownImages.add(image);
                        break;
                      }
                    } on Exception {
                      imageUnavailable = true;
                    }
                  }
                  if (!current()) break;
                  if (valid == null) {
                    rejected++;
                  } else {
                    staged.add(valid);
                    if (staged.length >= 8) await saveArticles();
                  }
                }
                await saveArticles();
                if (imageUnavailable) {
                  reason = 'image_unavailable';
                } else if (received == 0) {
                  reason = 'empty';
                }
              }
              if (reason.isEmpty && current()) {
                await store.put(Buckets.providerCache, StoredDocument(key, {
                  'etag': response.headers['etag'] ?? stamp?.payload['etag'],
                  'modified': response.headers['last-modified'] ?? stamp?.payload['modified'],
                }, now));
              }
            } on HttpFailure catch (error) {
              status = error.status;
              reason = switch (status) {
                429 => 'rate_limited',
                401 || 403 || 451 => 'blocked',
                _ => 'http',
              };
              if (status == 429 || error.retryAfter != null) {
                final value = error.retryAfter ?? '';
                var until = DateTime.now().add(Duration(seconds: int.tryParse(value)?.clamp(1, 86400) ?? 900));
                try {
                  until = HttpDate.parse(value);
                } on Exception {
                  // Retry-After may be given as a delay in seconds.
                }
                retryAt = until;
                if (until.difference(DateTime.now()) <= const Duration(seconds: 4)) {
                  pool.delayHost(source.url.host, until);
                }
                await store.put(Buckets.providerCache, StoredDocument(cooldown, {
                  'until': until.millisecondsSinceEpoch,
                }, now));
              }
            } on TimeoutException {
              reason = 'timeout';
            } on Exception {
              reason = status == 0 ? 'network' : 'invalid';
              repair = true;
            } finally {
              if (current()) {
                time.stop();
                final transient = status == 408 || status == 425 || status >= 500 ||
                    const {'network', 'timeout', 'image_unavailable'}.contains(reason);
                final shortBackoff = retryAt != null &&
                    retryAt.difference(DateTime.now()) <= const Duration(seconds: 4);
                final requeue = attempt < 3 &&
                    (retryAt == null || shortBackoff) &&
                    (transient || reason == 'invalid' || (status == 429 && shortBackoff));
                pool.observe(time.elapsed, congested: transient || status == 429);
                try {
                  await journal?.save(id, attempts[id] ?? 0, done: !requeue, reason: reason);
                } on Exception {
                  // A failed checkpoint never blocks ingestion of other sources.
                }
                if (requeue) {
                  receipts[id] = (attempts: attempt, done: false, reason: repair ? 'invalid' : reason);
                  retry.add(source);
                  progress?.scheduledRetry(source.category);
                }
                progress?.finished(source.category, failed: reason.isNotEmpty);
                completed++;
                if (reason.isNotEmpty) failed++;
                if (status != 0 || attempts[id] == attempt) {
                  reports.add({
                    'url': source.url.toString(), 'status': status,
                    'reason': reason, 'elapsedMs': time.elapsedMilliseconds,
                    'received': received, 'accepted': accepted, 'imageRejected': rejected,
                  });
                  if (reports.length >= 25) await saveReports();
                }
              }
            }
          },
        );
        await saveReports();
        entries = retry;
      }
    } finally {
      if (identical(_pool, pool)) _pool = null;
    }
    if (RssHealth.enabled) unawaited(health.flush());
    if (current() && added > 0) {
      await store.prune(Buckets.articles, maxEntries: 20000, before: cutoff);
    }
    return RefreshReport(added, completed, failed);
  }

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
    if (_downloads.length >= 8) _downloads.remove(_downloads.keys.first);
    final Future<HttpPayload> response = http.get(
      url,
      limit: 4 * 1024 * 1024,
      deadline: const Duration(seconds: 5),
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

  final _imageWaiters = Queue<Completer<void>>();
  int _activeImages = 0;

  Future<bool> _imageOkay(Uri url) async {
    if (_activeImages >= 8) {
      final turn = Completer<void>();
      _imageWaiters.addLast(turn);
      await turn.future;
    } else {
      _activeImages++;
    }
    try {
      return await _decodeImage(url);
    } finally {
      if (_imageWaiters.isEmpty) {
        _activeImages--;
      } else {
        _imageWaiters.removeFirst().complete();
      }
    }
  }

  Future<bool> _decodeImage(Uri url) async {
    final response = await http.get(
      url,
      limit: 3 * 1024 * 1024,
      deadline: const Duration(seconds: 3),
      headers: const {'Accept': 'image/*'},
    );
    if (response.bytes.isEmpty ||
        (response.headers['content-type'] ?? '').startsWith('text/')) {
      return false;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(response.bytes);
    try {
      final image = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (image.width < 120 || image.height < 80 ||
            image.width * image.height > 26000000) {
          return false;
        }
        final codec = await image.instantiateCodec(targetWidth: 120, targetHeight: 80);
        try {
          (await codec.getNextFrame()).image.dispose();
          return true;
        } finally {
          codec.dispose();
        }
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
