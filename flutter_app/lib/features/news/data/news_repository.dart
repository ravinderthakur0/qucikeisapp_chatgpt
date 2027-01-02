import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:http/http.dart' show ClientException;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';
import 'news_sources.dart';
import 'news_images.dart';
import 'feed_scan_pool.dart';
import 'feed_scan_checkpoint.dart';
import 'rss_decoder.dart';
import 'rss_health.dart';

enum NewsLoadStage { region, sources, articles, preparing }

abstract interface class FeedProgress {
  void plan(List<NewsSource> sources);
  void started(String category);
  void finished(String category, {required bool failed});
  void scheduledRetry(String category);
}

class BackgroundRefreshPending implements Exception {
  const BackgroundRefreshPending();
}

class RefreshReport {
  const RefreshReport(
    this.affected,
    this.completed,
    this.failures, {
    this.busy = false,
    this.networkInterrupted = false,
  });
  final int affected;
  final int completed;
  final int failures;
  final bool busy;
  final bool networkInterrupted;
}

class NewsRepository {
  NewsRepository(this.store, this.http, this.sources, {String? imageDatabasePath})
    : images = NewsImages(store, imageDatabasePath);

  final DocumentStore store;
  final BoundedHttp http;
  final NewsSources sources;
  final NewsImages images;
  static Future<(List<NewsArticle>, Map<String, List<Uri>>, DecodeCounts)>
  _parse(Uint8List bytes, NewsSource source, DateTime now, DateTime cutoff, {required bool repair}) =>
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
  final _rejectedImages = <Uri, DateTime>{};
  final _inFlight = <Uri, Future<HttpPayload>>{};
  final _activePools = <FeedScanPool, int>{};

  void memoryPressure() {
    _downloads.clear();
    _rejectedImages.clear();
    for (final pool in _activePools.keys) {
      pool.pressure();
    }
  }

  DateTime? _lastImagePrune;

  Future<List<NewsArticle>> cached({
    void Function(NewsArticle)? onMissing,
    void Function(List<NewsArticle>)? onFirstPage,
  }) async {
    images.open();
    final cache = <Uri?, bool>{};
    final ready = <NewsArticle>[];
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    final db = store;
    void receive(List<StoredDocument> rows) {
      for (final article in _articles(rows, feed: true)) {
        if (article.publishedAt.isBefore(cutoff)) continue;
        if (cache.putIfAbsent(article.imageUrl, () => images.has(article.imageUrl))) {
          ready.add(article);
        } else if (article.imageUrl != null) {
          onMissing?.call(article);
        }
      }
      if (ready.isNotEmpty && onFirstPage != null) {
        onFirstPage!(ready.toList());
        onFirstPage = null;
      }
    }
    if (db is QuickiesStore) {
      await db.readArticlePages(receive);
    } else {
      receive(await db.read(Buckets.articles).timeout(const Duration(seconds: 8)));
    }
    return ready;
  }

  Future<List<NewsArticle>> bookmarks() async =>
      _articles(await store.read(Buckets.bookmarks)).toList();

  Iterable<NewsArticle> _articles(List<StoredDocument> rows, {bool feed = false}) sync* {
    for (final row in rows) {
      try {
        var data = row.payload;
        if (feed) {
          final title = cleanFeedText(data['headline'] as String? ?? '');
          if (!validHeadline(title)) continue;
          final summary = newsSummary(data['summary'] as String? ?? '', title);
          if (summary == null || !likelyEnglishArticle(title) || !likelyEnglishArticle(summary)) continue;
          data = {...data, 'headline': title, 'summary': summary};
        }
        yield NewsArticle.fromJson(data);
      } on TypeError {
        continue;
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
    }
  }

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

  // Workmanager owns its own connection. Consume its completed pass instead
  // of starting a second forced pass for the same revision.
  Future<bool> joinBackground() async {
    final db = store;
    if (db is! QuickiesStore) return false;
    final prefs = await db.get(Buckets.preferences, 'reader');
    final revision = prefs?.payload['rssRevision'];
    final started = DateTime.now().subtract(const Duration(seconds: 2));
    for (var i = 0; i < 8; i++) {
      final active = await db.database.query('documents', columns: ['updated_at'],
          where: 'bucket = ? AND id = ?', whereArgs: [Buckets.backgroundWork, 'rss-refresh']);
      if (active.isEmpty) {
        final marker = await db.get(Buckets.providerCache, 'rss-background-complete');
        return marker != null && marker.updatedAt.isAfter(started) &&
            marker.payload['revision'] == revision;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw const BackgroundRefreshPending();
  }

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
    int? setupRevision,
    String? earlyScope,
    FeedScanPool? setupPool,
    bool Function(NewsSource)? keepSource,
    Future<void> Function(NewsSource)? cancelSource,
  }) async {
    final work = earlyScope == null ? 'rss-refresh' : 'rss-setup:$earlyScope';
    final lease = Duration(seconds: earlyScope == null ? 60 : 12);
    final String owner =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 31)}';
    if (!await store.beginWork(work, owner, lease)) {
      tech.event(Op.sync, stage: Stage.joined);
      return const RefreshReport(0, 0, 0, busy: true);
    }
    final watch = Stopwatch()..start();
    tech.event(Op.sync, stage: Stage.started, category: tab);
    try {
      var lastLease = DateTime.now();
      Future<bool> allowed() async {
        if (checkSelection != null && !await checkSelection()) return false;
        if (store is QuickiesStore &&
            DateTime.now().difference(lastLease).inSeconds >= (setupRevision == null ? 15 : 4)) {
          if (!await (store as QuickiesStore).renewWork(work, owner)) {
            return false;
          }
          lastLease = DateTime.now();
        }
        return isCurrent?.call() ?? true;
      }

      final result = await _refresh(
        selection,
        tab,
        force,
        existing,
        onArticles,
        isCurrent ?? () => true,
        allowed,
        onStage,
        progress,
        setupRevision,
        earlyScope,
        setupPool,
        keepSource,
        cancelSource,
      );
      tech.event(Op.sync, category: tab, ms: watch.elapsedMilliseconds,
          stage: isCurrent?.call() == false ? Stage.cancelled : Stage.completed,
          failed: result.completed > 0 && result.failures == result.completed, received: result.completed,
          accepted: result.affected, rejected: result.failures);
      return result;
    } on Object catch (error, stack) {
      tech.event(Op.sync, stage: Stage.failed, category: tab, ms: watch.elapsedMilliseconds,
          error: error, stack: stack);
      rethrow;
    } finally {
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
    int? setupRevision,
    String? earlyScope,
    FeedScanPool? setupPool,
    bool Function(NewsSource)? keepSource,
    Future<void> Function(NewsSource)? cancelSource,
  ) async {
    bool current() => selected();
    final pool = setupPool ?? FeedScanPool(
      maximum: earlyScope != null || progress == null ? 6 : 10,
      initial: progress == null ? 4 : 6,
    );
    _activePools.update(pool, (consumers) => consumers + 1, ifAbsent: () => 1);
    try {
      final journal = setupRevision == null ? null : FeedScanCheckpoint(store, setupRevision);
      final receipts = await journal?.load() ?? {};
      final attempts = <String, int>{};
      String receiptKey(NewsSource source) => '${selection.country}:${source.region}:${source.city}:${source.category}:${source.url}';
      onStage?.call(NewsLoadStage.sources);
      images.open();
      final DateTime now = DateTime.now();
      final DateTime cutoff = now.subtract(const Duration(days: 7));
      final List<NewsArticle> previous = existing?.toList() ?? await cached();
      final knownKeys = <String>{};
      for (var i = 0; i < previous.length; i++) {
        if (i > 0 && i % 64 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (!current()) return const RefreshReport(0, 0, 0);
        }
        final article = previous[i];
        if (selection.accepts(article.feedId) && images.has(article.imageUrl)) {
          knownKeys.add(cacheKey(article));
        }
      }
      final Set<String> counted = previous
          .where(
            (NewsArticle a) =>
                selection.accepts(a.feedId) && selection.includes(tab, a.category, a.region, a.city),
          )
          .map((NewsArticle a) => a.id)
          .toSet();
      final List<String> scopes = selection.scopes(tab).toList();
      final retainedImages = <Uri>{};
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
        } on Object {
          /* Telemetry must never stop ingestion. */
        }
      }

      final unreachable = <String>{};
      int completed = 0;
      int failed = 0;
      int added = 0;
      for (final String scope in scopes) {
        if (!current()) break;
        final List<NewsSource> candidates =
            selection.scoped
                  ? await sources.selected(selection, tab, force: force)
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
        final retained = candidates.where((source) => keepSource?.call(source) ?? true).toList();
        progress?.plan(retained);
        final pending = <NewsSource>[];
        for (final source in retained) {
          final key = receiptKey(source);
          final receipt = receipts[key];
          // Explicit recovery reopens failures only. Keep successful work
          // and enforce publisher backoff in the worker below.
          if (receipt != null && receipt.reason == 'interrupted' && !receipt.done) {
            // A killed process did not finish this attempt. Resume that slot.
            attempts[key] = (receipt.attempts - 1).clamp(0, 2);
            pending.add(source);
          } else if (force && receipt != null && receipt.reason.isNotEmpty) {
            attempts[key] = 0;
            pending.add(source);
          } else if (receipt != null && (receipt.done || receipt.attempts >= 3)) {
            progress?.finished(source.category, failed: receipt.reason.isNotEmpty);
          } else {
            attempts[key] = receipt?.attempts ?? 0;
            pending.add(source);
          }
        }
        var entries = pending;
        for (var pass = 0; pass < 3 && entries.isNotEmpty && current(); pass++) {
          final retry = <NewsSource>[];
          final retrying = pass > 0;
          if (entries.isNotEmpty && current()) {
            onStage?.call(NewsLoadStage.articles);
          }
          if (retrying && entries.isNotEmpty) {
            await Future<void>.delayed(Duration(milliseconds: 650 * pass));
          }
          Future<void> worker(NewsSource source) async {
            bool active() => current() && (keepSource?.call(source) ?? true);
            if (!active()) return;
            final receipt = receiptKey(source);
            final attempt = (attempts[receipt] ?? 0) + 1;
            if (attempt > 3) return;
            if (unreachable.length >= 4) {
              progress?.finished(source.category, failed: false);
              return;
            }
            progress?.started(source.category);
              final cooldown = 'rss-backoff:${source.url.host}';
              final scoped = selection.scoped;
              if (scoped) {
                final time = (await store.get(
                  Buckets.providerCache,
                  cooldown,
                ))?.payload['until'];
                if (time is int && time > DateTime.now().millisecondsSinceEpoch) {
                  if (active()) {
                    await journal?.save(receipt, attempts[receipt] ?? 0, done: true, reason: 'rate_limited');
                    progress?.finished(source.category, failed: true);
                  }
                  return;
                }
              }
              int received = 0, accepted = 0, rejected = 0, status = 0;
              int duplicates = 0, headlines = 0, descriptions = 0;
              String reason = '';
              Object? failure;
              Stopwatch? clock;
              final repair = receipts[receipt]?.reason == 'invalid';
              DateTime? retryAt;
              final String key = scoped
                  ? 'rss-v6:$scope:${source.region}:${source.city}:${source.category}:${source.url}'
                  : 'rss-v6-legacy:$scope:$readScope:${source.url}:${source.category}';
              try {
                final StoredDocument? stamp = await store.get(
                  Buckets.providerCache,
                  key,
                );
                if (!active() ||
                    !force &&
                        !receipts.containsKey(receipt) &&
                        stamp != null &&
                        now.difference(stamp.updatedAt) <
                            const Duration(minutes: 15)) {
                  if (active()) {
                    tech.event(Op.feed, source: Origin.cache, stage: Stage.cached,
                        category: source.category, sourceKey: articleId(source.url).substring(0,12));
                  }
                  return;
                }
                if (!await allowed() || !active()) return;
                attempts[receipt] = attempt;
                await journal?.save(receipt, attempt, done: false, reason: 'interrupted');
                if (!active()) return;
                clock = Stopwatch()..start();
                final HttpPayload response = await _download(
                  source.url,
                  repair ? null : stamp,
                  retrying || force && forced.add(source.url),
                  attempt: attempt,
                  cancellation: cancelSource?.call(source),
                );
                if (!active()) return;
                unreachable.clear();
                status = response.status;
                bool exhausted = true;
                bool usable = response.status == 304;
                if (response.status != 304) {
                  final (parsed, options, counts) = await _parse(
                    response.bytes,
                    source,
                    now,
                    cutoff,
                    repair: repair,
                  );
                  if (!active()) return;
                  received = counts.received;
                  rejected = counts.missing;
                  duplicates = counts.duplicates;
                  headlines = counts.headlines;
                  descriptions = counts.descriptions;
                  if (scoped && received == 0) reason = 'empty';
                  final validRows = <NewsArticle>[];
                  final stagedKeys = <String>{};
                  Future<void> saveArticles() async {
                  if (!active()) return;
                  final stored = validRows.where((row) => knownKeys.add(cacheKey(row))).toList();
                  duplicates += validRows.length - stored.length;
                  validRows.clear();
                  stagedKeys.clear();
                  if (stored.isNotEmpty) {
                    try {
                      await store.putMany(Buckets.articles, [
                        for (final row in stored)
                          StoredDocument(cacheKey(row), {
                            ...row.toJson(),
                            'imageCandidates': options[row.id]?.map((url) => url.toString()).toList(),
                          }, row.publishedAt),
                      ]);
                    } on Exception {
                      knownKeys.removeAll(stored.map(cacheKey));
                      rethrow;
                    }
                    retainedImages.addAll(stored.map((a) => a.imageUrl).whereType<Uri>());
                    accepted += stored.length;
                    added += stored.where((article) => counted.add(article.id)).length;
                    if (active()) onArticles?.call(stored);
                  }
                  }
                  // Two independent lanes share the existing four-image budget.
                  // A slow lead image cannot hold back a later validated story.
                  final queue = parsed.iterator;
                  Future<void> validateNext() async {
                  while (queue.moveNext()) {
                    final article = queue.current;
                    if (!active()) {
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
                      duplicates++;
                      usable = true;
                      continue;
                    }
                    NewsArticle? valid;
                    if (options[article.id]?.isNotEmpty ?? false) {
                      onStage?.call(NewsLoadStage.preparing);
                    }
                    for (final Uri image in options[article.id] ?? <Uri>[]) {
                      if (!active()) break;
                      try {
                        if (scoped && !await allowed()) {
                          return;
                        }
                        if (await _validImage(image)) {
                          valid = article.withImage(image);
                          break;
                        }
                      } on Exception {
                        exhausted = false;
                      }
                    }
                    if (!active()) {
                      exhausted = false;
                      break;
                    }
                    if (valid == null) {
                      rejected++;
                      continue;
                    }
                    usable = true;
                    if (stagedKeys.add(cacheKey(valid))) validRows.add(valid);
                    if (accepted == 0 || validRows.length >= 8) await saveArticles();
                  }
                  }
                  await Future.wait([validateNext(), validateNext()]);
                  await saveArticles();
                }
                if (scoped && status != 304 && !usable && reason.isEmpty) {
                  reason = exhausted ? 'empty' : 'image_unavailable';
                }
                if (!exhausted && reason.isEmpty) reason = 'image_unavailable';
                if (exhausted && usable && active()) {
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
                unreachable.clear();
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
              } on TimeoutException catch (error) {
                failure = error;
                reason = 'timeout';
              } on Exception catch (error) {
                failure = error;
                if (status == 0) unreachable.add(source.url.host);
                reason = status != 0
                    ? 'invalid'
                    : error is! SocketException && error is! ClientException &&
                          (clock?.elapsed.inSeconds ?? 0) >= 7
                    ? 'timeout'
                    : 'network';
              } finally {
                if (clock != null && active()) {
                  clock.stop();
                  tech.event(Op.feed, ms: clock.elapsedMilliseconds, attempt: attempt, error: failure,
                      sourceKey: articleId(source.url).substring(0, 12), category: source.category,
                      received: received, accepted: accepted, rejected: rejected + headlines + descriptions,
                      stage: switch (reason) {
                        'invalid' => Stage.parse, 'image_unavailable' => Stage.validateImage,
                        'blocked' => Stage.blocked, 'rate_limited' => Stage.rateLimited,
                        'empty' => Stage.empty, 'network' || 'timeout' || 'http' => Stage.fetch,
                        _ => attempt > 1 ? Stage.recovered : status == 304 ? Stage.cached : Stage.completed,
                      },
                      status: status, failed: reason.isNotEmpty,
                      source: status == 304 ? Origin.cache : Origin.internet);
                  tech.event(Op.received, count: received);
                  tech.event(Op.accepted, count: accepted);
                  tech.event(Op.invalidHeadlines, count: headlines);
                  tech.event(Op.shortDescriptions, count: descriptions);
                  tech.event(Op.duplicates, count: duplicates);
                  tech.event(Op.imageRejected, count: rejected);
                  final temporary = status == 408 || status == 425 || status >= 500 ||
                      const {'network', 'timeout', 'image_unavailable'}.contains(reason);
                  final shortBackoff = retryAt != null &&
                      retryAt.difference(DateTime.now()) <= const Duration(seconds: 12);
                  pool.observe(clock.elapsed,
                    congested: temporary || status == 429,
                  );
                  completed++;
                  final retryFeed = attempt < 2 &&
                      (retryAt == null || shortBackoff) &&
                      (status >= 500 || status == 408 || status == 425 ||
                          (status == 429 && shortBackoff));
                  final sourceFailed = reason.isNotEmpty && status != 0 && !retryFeed;
                  if (sourceFailed) failed++;
                  if (retryFeed) {
                    receipts[receipt] = (attempts: attempt, done: false, reason: reason);
                    retry.add(source);
                    progress?.scheduledRetry(source.category);
                  }
                  await journal?.save(receipt, attempt, done: !retryFeed, reason: reason);
                  if (scoped && status != 0 && !retryFeed &&
                      !selection.imports.any((row) => row['custom']==true && row['url'] == source.url.toString())) {
                    reports.add({
                      'url': source.url.toString(),
                      'status': status,
                      'reason': reason,
                      'elapsedMs': clock.elapsedMilliseconds,
                      'received': received,
                      'accepted': accepted,
                      'imageRejected': rejected,
                      'invalidHeadlines': headlines,
                      'shortDescriptions': descriptions,
                      'duplicates': duplicates,
                    });
                    if (reports.length >= 25) await saveReports();
                  }
                }
                if (active()) {
                  progress?.finished(source.category, failed: reason.isNotEmpty && status != 0);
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
          entries = retry;
        }
      }
      if (selection.scoped) unawaited(health.flush());
      if (current() && earlyScope == null && added > 0) {
        await store.prune(Buckets.articles, maxEntries: 20000, before: cutoff);
        if (_lastImagePrune == null ||
            now.difference(_lastImagePrune!) >= const Duration(days: 1)) {
          _lastImagePrune = now;
          // Reuse the complete cache snapshot. Avoid a second DB scan and
          // thousands of synchronous file checks at the end of every cold run.
          retainedImages.addAll(previous.map((a) => a.imageUrl).whereType<Uri>());
          unawaited(images.prune(retainedImages).onError<Object>((_, _) {}));
        }
      }
      return RefreshReport(added, completed, failed,
          networkInterrupted: unreachable.isNotEmpty);
    } finally {
      final remaining = (_activePools[pool] ?? 1) - 1;
      if (remaining == 0) {
        _activePools.remove(pool);
      } else {
        _activePools[pool] = remaining;
      }
    }
  }

  static int _firstPageOrder(NewsSource source) =>
      source.url.host == 'globalnews.ca' &&
          <String>{'/canada/feed/', '/world/feed/'}.contains(source.url.path)
      ? 0
      : 1;

  Future<HttpPayload> _download(
    Uri url,
    StoredDocument? stamp,
    bool force, {
    required int attempt,
    Future<void>? cancellation,
  }) async {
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
      deadline: Duration(seconds: attempt == 1 ? 7 : 4),
      cancellation: cancellation,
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
    if (images.has(url)) return true;
    final rejected = _rejectedImages[url];
    if (rejected != null &&
        DateTime.now().difference(rejected) < const Duration(seconds: 30)) {
      return false;
    }
    _rejectedImages.remove(url);
    final Future<bool> check = _imageOkay(url)
        .onError<HttpFailure>((HttpFailure error, StackTrace stack) {
          if (error.status == 404 || error.status == 410) return false;
          Error.throwWithStackTrace(error, stack);
        });
    _images[url] = check;
    try {
      final valid = await check;
      if (!valid) {
        if (_rejectedImages.length >= 256) {
          _rejectedImages.remove(_rejectedImages.keys.first);
        }
        _rejectedImages[url] = DateTime.now();
      }
      return valid;
    } finally {
      _images.remove(url);
    }
  }

  Future<NewsArticle?> prepareImage(NewsArticle article, {bool repair = false}) async {
    final original = article.imageUrl;
    if (original == null) return null;
    images.open();
    final row = repair ? await store.get(Buckets.articles, cacheKey(article)) : null;
    final options = <Uri>{
      original,
      for (final value in (row?.payload['imageCandidates'] as List? ?? []))
        if (Uri.tryParse(value.toString()) case final Uri candidate) candidate,
    };
    for (final url in options) {
      if (repair) _rejectedImages.remove(url);
      try {
        if (!await _validImage(url)) continue;
        final prepared = article.withImage(url);
        if (row != null) {
          await store.put(Buckets.articles, StoredDocument(
            row.id, {...row.payload, ...prepared.toJson()}, row.updatedAt,
          ));
        }
        return prepared;
      } on Exception {
        // Try the next publisher image.
      }
    }
    return null;
  }

  final _imageWaiters = Queue<Completer<void>>();
  int _activeImages = 0;

  Future<bool> _imageOkay(Uri url) async {
    if (_activeImages >= 4) {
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
    if (response.bytes.isEmpty) return false;
    final buffer = await ui.ImmutableBuffer.fromUint8List(response.bytes);
    try {
      final image = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (image.width < 120 || image.height < 80 ||
            image.width * image.height > 26000000) {
          return false;
        }
        final scale = math.min(1.0, 960 / math.max(image.width, image.height));
        final codec = await image.instantiateCodec(
          targetWidth: (image.width * scale).round(),
          targetHeight: (image.height * scale).round(),
        );
        try {
          (await codec.getNextFrame()).image.dispose();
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
    await images.save(url, response.bytes);
    return true;
  }
}
