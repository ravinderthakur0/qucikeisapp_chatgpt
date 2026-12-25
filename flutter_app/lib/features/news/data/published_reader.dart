import 'dart:convert';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import 'news_sources.dart';

class ReaderAnnouncement {
  const ReaderAnnouncement(this.id, this.title, this.summary, this.starts);

  final String id;
  final String title;
  final String summary;
  final DateTime starts;
}

class PublishedReader {
  PublishedReader(this.http, this.store);

  final BoundedHttp http;
  final DocumentStore store;

  Future<Map<String, Object?>>? _editorialRequest;
  DateTime? _editorialMissingUntil;

  Future<Map<String, Object?>> editorial() =>
      _editorialRequest ??= _readEditorial().whenComplete(() {
        _editorialRequest = null;
      });

  Future<Map<String, Object?>> _readEditorial() => _cached('editorial', () async {
    if (_editorialMissingUntil?.isAfter(DateTime.now()) ?? false) {
      throw const HttpFailure(404);
    }
    final Object? response;
    try {
      response = await http.json(
        Uri.parse('${NewsSources.firestoreRoot}/public_config/editorial'),
        deadline: const Duration(seconds: 3),
      );
    } on HttpFailure catch (error) {
      if (error.status == 404) {
        _editorialMissingUntil = DateTime.now().add(const Duration(minutes: 15));
      }
      rethrow;
    }
    final Object? fields = asMap(response)['fields'];
    if (fields is! Map<String, Object?>) {
      throw const FormatException('Invalid editorial content');
    }
    return firestoreFields(fields);
  });

  Future<
    List<({List<NewsArticle> articles, List<ReaderAnnouncement> announcements})>
  >
  active(Iterable<String> regions) => Future.wait(<
    Future<
      ({List<NewsArticle> articles, List<ReaderAnnouncement> announcements})
    >
  >[for (final String region in regions.toSet()) _scoped(region)]);

  Future<({List<NewsArticle> articles, List<ReaderAnnouncement> announcements})>
  _scoped(String region) async {
    final Map<String, Object?> page = await _cached(
      'reader-content:$region',
      () async {
        final HttpPayload response = await http.get(
          Uri.parse(
            '${NewsSources.firestoreRoot}/reader_content/$region:runQuery',
          ),
          limit: 800 * 1024,
          jsonQuery: <String, Object?>{
            'structuredQuery': <String, Object?>{
              'from': <Object?>[
                <String, Object?>{'collectionId': 'items'},
              ],
              'where': <String, Object?>{
                'fieldFilter': <String, Object?>{
                  'field': <String, String>{'fieldPath': 'status'},
                  'op': 'EQUAL',
                  'value': <String, String>{'stringValue': 'published'},
                },
              },
              'orderBy': <Object?>[
                <String, Object?>{
                  'field': <String, String>{'fieldPath': 'publishedAtMs'},
                  'direction': 'DESCENDING',
                },
              ],
              'limit': 100,
            },
          },
        );
        final Object? rows = jsonDecode(utf8.decode(response.bytes));
        if (rows is! List<Object?>) {
          throw const FormatException('Invalid published content page');
        }
        final List<Map<String, Object?>> records = <Map<String, Object?>>[];
        for (final Object? row in rows) {
          final Map<String, Object?> document = asMap(asMap(row)['document']);
          final Object? name = document['name'];
          if (name is String) {
            records.add(<String, Object?>{
              ...firestoreFields(document['fields']),
              'key': '$region/${name.split('/').last}',
            });
          }
        }
        return <String, Object?>{'content': records};
      },
    );

    final DateTime now = DateTime.now();
    final List<NewsArticle> articles = <NewsArticle>[];
    final List<ReaderAnnouncement> announcements = <ReaderAnnouncement>[];
    final Object? body = page['content'];
    if (body is List<Object?>) {
      for (final Map<String, Object?> item
          in body.whereType<Map<String, Object?>>()) {
        final Object? title = item['headline'];
        final Object? key = item['key'];
        final Object? start = item['publishedAtMs'];
        final Object? end = item['expiresAtMs'];
        if (title is! String ||
            title.isEmpty ||
            key is! String ||
            start is! int ||
            end is! int ||
            start > now.millisecondsSinceEpoch ||
            (end != 0 && end <= now.millisecondsSinceEpoch)) {
          continue;
        }
        final DateTime published = DateTime.fromMillisecondsSinceEpoch(
          start,
          isUtc: true,
        );
        final String summary = item['summary'] is String
            ? item['summary']! as String
            : '';
        if (item['kind'] == 'announcement') {
          announcements.add(ReaderAnnouncement(key, title, summary, published));
          continue;
        }
        if (item['kind'] != 'article') continue;
        final Uri? url = parseWebUri(item['originalUrl']);
        final Uri? image = parseWebUri(item['imageUrl']);
        if (url?.scheme != 'https' || image?.scheme != 'https') continue;
        articles.add(
          NewsArticle(
            id: articleId(url!),
            headline: title,
            summary: summary,
            publisher: item['publisher'] as String? ?? '',
            url: url,
            imageUrl: image,
            category: item['category'] as String? ?? 'Canada',
            publishedAt: published,
            region: region == 'national' ? null : region,
          ),
        );
      }
    }
    return (articles: articles, announcements: announcements);
  }

  Future<Map<String, Object?>> _cached(
    String id,
    Future<Map<String, Object?>> Function() fetch,
  ) async {
    final String key = 'published-reader:$id';
    final DateTime now = DateTime.now();
    final StoredDocument? prior = await store.get(Buckets.providerCache, key);
    if (prior != null &&
        now.difference(prior.updatedAt) < const Duration(minutes: 15)) {
      return prior.payload;
    }
    try {
      final Map<String, Object?> update = await fetch();
      await store.put(Buckets.providerCache, StoredDocument(key, update, now));
      return update;
    } on Exception {
      return prior?.payload ?? <String, Object?>{};
    }
  }
}
