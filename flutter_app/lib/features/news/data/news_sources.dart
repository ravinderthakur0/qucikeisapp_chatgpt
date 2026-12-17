import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';

class NewsSelection {
  const NewsSelection({
    this.country = 'CA',
    this.region,
    this.city,
    this.categories = CatalogueCategories.baseline,
    this.following = const <String>[],
  });

  final String country;
  final String? region;
  final String? city;
  final List<String> categories;
  final Iterable<String> following;

  bool includes(String tab, String category, String? scope) {
    if (!categories.contains(tab)) return false;
    final String place = scope ?? 'CA';
    final bool local = place == region && region != country;
    final bool followed =
        following.contains(place) && categories.contains('Local:$place');
    final bool world =
        category == 'World' && (place == 'CA' || place == country);
    if (tab == 'My Feed') {
      return (local && categories.contains('Local')) ||
          (categories.contains(category) && (place == country || world)) ||
          (followed &&
              (place.contains('-') ||
                  !<String>{'CA', 'IN', 'US'}.contains(place) ||
                  categories.contains(category)));
    }
    if (tab == 'Local') return local;
    if (tab.startsWith('Local:')) {
      return place == tab.substring(6) &&
          followed &&
          (!<String>{'CA', 'IN', 'US'}.contains(place) ||
              categories.contains(category));
    }
    return category == tab && (place == country || tab == 'World' && world);
  }

  Set<String> scopes(String tab) {
    if (!categories.contains(tab)) return <String>{};
    if (tab == 'Local') {
      return <String>{if (region != country && region != null) region!};
    }
    if (tab.startsWith('Local:')) {
      final String place = tab.substring(6);
      return following.contains(place) ? <String>{place} : <String>{};
    }
    return <String>{
      country,
      if ((tab == 'World' ||
              tab == 'My Feed' && categories.contains('World')) &&
          country != 'CA')
        'CA',
      if (tab == 'My Feed') ...<String>[
        if (categories.contains('Local') && region != null && region != country)
          region!,
        ...following.where(
          (String place) => categories.contains('Local:$place'),
        ),
      ],
    };
  }
}

class NewsSources {
  NewsSources(this.http, this.bundle, this.store);

  final BoundedHttp http;
  final AssetBundle bundle;
  final DocumentStore store;
  Future<List<NewsSource>>? _bundledFeeds;

  static const String firestoreRoot =
      'https://firestore.googleapis.com/v1/projects/quickiesnewsapp/databases/'
      'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a/documents';

  Future<List<NewsSource>> forScope(String scope, {required bool force}) async {
    final List<NewsSource> bundled = await (_bundledFeeds ??= _bundled());
    final String? region = scope == 'CA' ? null : scope;
    final List<NewsSource>? published = await _remote(
      region == null ? 'rss' : 'local-$region',
      region,
      force: force,
    );
    return published ??
        bundled.where((NewsSource item) => item.region == region).toList();
  }

  Future<List<NewsSource>> _bundled() async {
    final Object? value = jsonDecode(
      await bundle.loadString('assets/news/default-feeds.json'),
    );
    if (value is! List<Object?>) return <NewsSource>[];
    return value
        .whereType<List<Object?>>()
        .where((List<Object?> row) => row.length >= 5)
        .map((List<Object?> row) {
          final Uri? uri = parseWebUri(row[2]);
          if (uri == null) return null;
          final String country = row[4] as String? ?? '';
          return NewsSource(
            id: row[0]! as String,
            publisher: row[1]! as String,
            url: uri,
            category: normalizeNewsCategory(row[3]! as String),
            region: country.isEmpty ? null : country,
            credit: row.length > 5 ? row[5] as String? : null,
          );
        })
        .whereType<NewsSource>()
        .toList(growable: false);
  }

  Future<List<NewsSource>?> _remote(
    String key,
    String? region, {
    required bool force,
  }) async {
    final String cacheKey = 'published-news:$key';
    final DateTime now = DateTime.now();
    final StoredDocument? cached = await store.get(
      Buckets.providerCache,
      cacheKey,
    );
    Object? entries = cached?.payload['sources'];
    if (force ||
        cached == null ||
        now.difference(cached.updatedAt) >= const Duration(minutes: 15)) {
      try {
        final Object? body = await http
            .json(
              Uri.parse('$firestoreRoot/public_config/$key'),
              limit: 1024 * 1024,
            )
            .timeout(const Duration(seconds: 3));
        final Object? fresh = firestoreFields(asMap(body)['fields'])['sources'];
        if (fresh is List<Object?> &&
            fresh.length <= 400 &&
            fresh.every((Object? row) => row is Map<String, Object?>)) {
          entries = fresh;
          await store.put(
            Buckets.providerCache,
            StoredDocument(cacheKey, <String, Object?>{'sources': fresh}, now),
          );
        }
      } on Exception {
        // A transient provider failure leaves the last valid configuration in use.
      }
    }
    if (entries is! List<Object?>) return null;
    final List<Map<String, Object?>> rows =
        entries.whereType<Map<String, Object?>>().toList()..sort(
          (Map<String, Object?> a, Map<String, Object?> b) =>
              _priority(a).compareTo(_priority(b)),
        );
    return rows
        .map((Map<String, Object?> row) {
          final Uri? uri = parseWebUri(row['url']);
          if (uri == null ||
              row['enabled'] == false ||
              <String>{
                'restricted',
                'denied',
                'pending',
                'unverified',
              }.contains(row['usagePermission']) ||
              <String>{'restricted', 'retired'}.contains(row['healthStatus'])) {
            return null;
          }
          final String id = row['id'] as String? ?? uri.toString();
          return NewsSource(
            id: region == null ? id : '$region:$id',
            publisher: row['publisher'] as String? ?? uri.host,
            url: uri,
            category: normalizeNewsCategory(
              row['category'] is String
                  ? row['category']! as String
                  : 'National',
            ),
            region: region,
            city: row['city'] is String ? row['city']! as String : null,
            language: row['language'] is String
                ? row['language']! as String
                : null,
            priority: _priority(row),
          );
        })
        .whereType<NewsSource>()
        .toList();
  }

  static int _priority(Map<String, Object?> row) =>
      row['priority'] is num ? (row['priority']! as num).toInt() : 50;
}

Map<String, Object?> asMap(Object? value) =>
    value is Map<String, Object?> ? value : <String, Object?>{};

Map<String, Object?> firestoreFields(Object? fields) => asMap(fields).map(
  (String key, Object? value) =>
      MapEntry<String, Object?>(key, _firestoreValue(value)),
);

Object? _firestoreValue(Object? wrapped) {
  final Map<String, Object?> value = asMap(wrapped);
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('booleanValue')) return value['booleanValue'];
  if (value.containsKey('doubleValue')) return value['doubleValue'];
  if (value case <String, Object?>{'integerValue': final String integer}) {
    return int.tryParse(integer);
  }
  if (value.containsKey('mapValue')) {
    return firestoreFields(asMap(value['mapValue'])['fields']);
  }
  final Object? items = asMap(value['arrayValue'])['values'];
  return items is List<Object?>
      ? items.map(_firestoreValue).toList(growable: false)
      : null;
}
