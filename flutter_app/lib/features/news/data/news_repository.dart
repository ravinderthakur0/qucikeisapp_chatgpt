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

  Future<List<NewsArticle>> cached() => _articles(Buckets.articles);
  Future<List<NewsArticle>> bookmarks() => _articles(Buckets.bookmarks);
  Future<List<NewsArticle>> _articles(String bucket) async =>
      (await store.read(bucket)).map((StoredDocument row) => NewsArticle.fromJson(row.payload)).toList();

  Future<void> save(NewsArticle article) =>
      store.put(Buckets.bookmarks, StoredDocument(article.id, article.toJson(), DateTime.now()));

  Future<void> unsave(NewsArticle article) => store.delete(Buckets.bookmarks, article.id);

  Future<RefreshReport> refresh(
    Iterable<String> regions, {
    bool force = false,
    void Function(int completed, int total)? onProgress,
  }) async {
    const String work = 'rss-refresh';
    final String owner = '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 31)}';
    if (!await store.beginWork(work, owner, const Duration(minutes: 20))) {
      return const RefreshReport(0, 0, 0);
    }
    try {
      return await _refresh(regions, force: force, onProgress: onProgress);
    } finally {
      await store.finishWork(work, owner);
    }
  }

  Future<RefreshReport> _refresh(
    Iterable<String> regions, {
    required bool force,
    void Function(int completed, int total)? onProgress,
  }) async {
    final List<NewsSource> entries = await sources.all(regions, force: force);
    final DateTime now = DateTime.now();
    final List<NewsArticle> previous = await cached();
    final Set<String> knownIds = previous.map((NewsArticle article) => article.id).toSet();
    final Set<Uri> knownImages = previous.map((NewsArticle article) => article.imageUrl).whereType<Uri>().toSet();
    int cursor = 0;
    int completed = 0;
    int failed = 0;
    int count = 0;
    Future<void> worker() async {
      while (cursor < entries.length) {
        final NewsSource source = entries[cursor++];
        try {
          final List<NewsArticle> articles = await _fetch(source, now, force, knownImages);
          await store.putMany(Buckets.articles, articles.map((NewsArticle article) =>
            StoredDocument(article.region == null ? article.id : '${article.region}:${article.id}',
              article.toJson(), article.publishedAt)));
          count += articles.where((NewsArticle item) => knownIds.add(item.id)).length;
        } on Exception {
          failed++;
        } finally {
          onProgress?.call(++completed, entries.length);
        }
      }
    }

    await Future.wait(List<Future<void>>.generate(8, (_) => worker()));
    await store.prune(Buckets.articles, maxEntries: 3500, before: now.subtract(const Duration(days: 7)));
    return RefreshReport(count, completed, failed);
  }

  Future<List<NewsArticle>> _fetch(NewsSource source, DateTime now, bool force, Set<Uri> known) async {
    final String key = 'rss:${source.id}';
    final StoredDocument? stamp = await store.get(Buckets.providerCache, key);
    if (!force && stamp != null && now.difference(stamp.updatedAt) < const Duration(minutes: 15)) {
      return <NewsArticle>[];
    }
    final HttpPayload response = await http.get(source.url, limit: 4 * 1024 * 1024, headers: <String, String>{
      'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml',
      if (stamp?.payload['etag'] case final String value) 'If-None-Match': value,
      if (stamp?.payload['modified'] case final String value) 'If-Modified-Since': value,
    });
    if (response.status == 304) {
      await store.put(Buckets.providerCache, StoredDocument(key, stamp?.payload ?? <String, Object?>{}, now));
      return <NewsArticle>[];
    }
    final List<NewsArticle> parsed = decoder.decode(utf8.decode(response.bytes, allowMalformed: true), source, now);
    final List<NewsArticle> valid = <NewsArticle>[];
    bool pending = false;
    final DateTime photoDeadline = DateTime.now().add(const Duration(seconds: 8));
    for (final NewsArticle article in parsed) {
      final Uri image = article.imageUrl!;
      if (known.contains(image)) {
        valid.add(article);
        continue;
      }
      if (DateTime.now().isAfter(photoDeadline)) {
        pending = true;
        continue;
      }
      try {
        if (await _imageOkay(image).timeout(const Duration(seconds: 3))) {
          valid.add(article);
          known.add(image);
        }
      } on Exception {
        pending = true;
      }
    }
    if (!pending) {
      await store.put(Buckets.providerCache, StoredDocument(key, <String, Object?>{
        'etag': response.headers['etag'], 'modified': response.headers['last-modified'],
      }, now));
    }
    return valid;
  }

  Future<bool> _imageOkay(Uri url) async {
    final HttpPayload response = await http.get(url, limit: 96 * 1024, prefixOnly: true, headers: <String, String>{
      'Range': 'bytes=0-98303', 'Accept': 'image/*',
    });
    if (!(response.headers['content-type'] ?? '').startsWith('image/')) return false;
    final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(response.bytes);
    try {
      final ui.ImageDescriptor image = await ui.ImageDescriptor.encoded(buffer);
      try {
        return image.width >= 120 && image.height >= 80;
      } finally {
        image.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
}
