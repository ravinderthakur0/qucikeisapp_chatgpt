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
import 'news_sources.dart';
import 'rss_decoder.dart';
import 'rss_health.dart';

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
    int limit = 10,
    Iterable<NewsArticle>? existing,
    void Function(List<NewsArticle> articles)? onArticles,
    bool Function()? isCurrent,
    Future<bool> Function()? checkSelection,
    void Function(NewsLoadStage)? onStage,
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
        limit,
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
    int limit,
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
    for (final String scope in scopes) {
      if (!current()) break;
      final candidates = await sources.selected(selection, tab, force: force);
      final retry = <NewsSource>[];
      final phases = [
        for (int rank = 0; rank < 3; rank++)
          candidates.where((s) => s.priority == rank).toList(),
        retry,
        candidates.where((s) => s.priority == 3).toList(),
      ];
      for (final entries in phases) {
        final retrying = identical(entries, retry);
        if (entries.isNotEmpty && current()) {
          onStage?.call(NewsLoadStage.articles);
        }
        int next = 0;
        Future<void> worker() async {
          while (current() && next < entries.length) {
            final NewsSource source = entries[next++];
            if (!current()) return;
            final cooldown = 'rss-backoff:${source.url.host}';
            {
              final time = (await store.get(
                Buckets.providerCache,
                cooldown,
              ))?.payload['until'];
              if (time is int && time > DateTime.now().millisecondsSinceEpoch) {
                continue;
              }
            }
            int received = 0, accepted = 0, rejected = 0, status = 0;
            String reason = '';
            Stopwatch? clock;
            final key =
                'rss-v5:$scope:${source.region}:${source.city}:${source.category}:${source.url}';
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
                continue;
              }
              if (!await allowed() || !current()) return;
              clock = Stopwatch()..start();
              final HttpPayload response = await _download(
                source.url,
                stamp,
                force || retrying,
              );
              if (!current()) return;
              clock.stop();
              status = response.status;
              bool partial = false;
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
                if (received == 0) reason = 'empty';
                final DateTime validationDeadline = DateTime.now().add(
                  const Duration(seconds: 7),
                );
                for (final NewsArticle article in parsed) {
                  if (accepted >= 3 && added >= limit) {
                    partial = true;
                    break;
                  }
                  if (!current() ||
                      DateTime.now().isAfter(validationDeadline)) {
                    partial = true;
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
                  if (knownKeys.contains(cacheKey(article))) {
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
                      if (!await allowed()) {
                        return;
                      }
                      if (knownImages.contains(image) ||
                          await _validImage(image)) {
                        valid = article.withImage(image);
                        knownImages.add(image);
                        break;
                      }
                    } on Exception {
                      continue;
                    }
                  }
                  if (!current()) {
                    break;
                  }
                  if (valid == null) {
                    rejected++;
                    continue;
                  }
                  if (!knownKeys.add(cacheKey(valid))) {
                    continue;
                  }
                  usable = true;
                  accepted++;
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
              if (!usable && reason.isEmpty) reason = 'empty';
              if (usable && !partial && current()) {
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
              if ((status == 429 || error.retryAfter != null)) {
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
                completed++;
                if (reason.isNotEmpty) {
                  failed++;
                  if (!retrying &&
                      source.priority != 3 &&
                      reason != 'blocked' &&
                      reason != 'rate_limited') {
                    retry.add(source);
                  }
                }
                {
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
            }
          }
        }

        await Future.wait(
          List.generate(math.min(3, entries.length), (_) => worker()),
        );
        await saveReports();
      }
    }
    if (RssHealth.enabled) unawaited(health.flush());
    if (current() && added > 0) {
      await store.prune(Buckets.articles, maxEntries: 3500, before: cutoff);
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
