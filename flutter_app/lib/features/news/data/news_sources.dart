import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';

const rssCountries = {
  'CA': 'Canada',
  'US': 'USA',
  'IN': 'India',
  'GB': 'United Kingdom',
  'AU': 'Australia',
  'NZ': 'New Zealand',
};
const rssInterests = [
  'Trending',
  'Local',
  'National',
  'World',
  'Politics',
  'Business',
  'Sports',
  'Tech',
  'Entertainment',
  'Lifestyle',
  'Health',
  'Science',
  'Environment',
  'Education',
  'Immigration',
  'Crime',
];

class NewsSelection {
  final String? province;
  final List<String> cities;
  const NewsSelection({
    this.country = 'CA',
    this.province,
    this.cities = const [],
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

  bool includes(
    String tab,
    String category,
    String? scope, [
    String? sourceCity,
  ]) {
    if (!rssCountries.containsKey(country) ||
        !rssInterests.contains(category) ||
        !categories.contains(category) ||
        !categories.contains(tab) ||
        tab != 'My Feed' && category != tab) {
      return false;
    }
    if (category != 'Local') return scope == country;
    return scope != null &&
        scope == region &&
        region != country &&
        (sourceCity == null ||
            sourceCity.isEmpty ||
            cities.contains(sourceCity));
  }

  Set<String> scopes(String tab) {
    return {
      if (rssCountries.containsKey(country) &&
          categories.contains(tab) &&
          categories.any(rssInterests.contains))
        country,
    };
  }
}

class NewsSources {
  NewsSources(this.http, this.bundle, this.store);

  final BoundedHttp http;
  final AssetBundle bundle;
  final DocumentStore store;

  static const String firestoreRoot =
      'https://firestore.googleapis.com/v1/projects/quickiesnewsapp/databases/'
      'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a/documents';

  Future<List<Map<String, Object?>>> priorityRows(
    String country, {
    bool force = false,
  }) async {
    if (!rssCountries.containsKey(country)) return [];
    final remote = await _remote('rss-$country', force: force);
    // Never activate the test workbook as a release permission grant.
    final rows = remote.isNotEmpty
        ? remote
        : (jsonDecode(
            await bundle.loadString('assets/news/rss-$country.json'),
          ) as List).whereType<Map<String, Object?>>();
    return rows
        .where(
          (row) =>
              row['country'] == country &&
              (!kReleaseMode ||
                  row['enabled'] == true &&
                      row['usagePermission'] == 'approved') &&
              rssInterests.contains(row['category']) &&
              row['enabled'] != false &&
              !const {
                'restricted',
                'denied',
                'pending',
                'unverified',
              }.contains(row['usagePermission']) &&
              !const {'restricted', 'retired'}.contains(row['healthStatus']) &&
              row['publisher'] is String &&
              row['city'] is String &&
              row['province'] is String &&
              row['low'] is bool &&
              const {'A', 'B', 'C'}.contains(row['grade']) &&
              parseWebUri(row['url']) != null,
        )
        .toList();
  }

  static bool matchesProvince(
    Map<String, Object?> row,
    String? region,
    String? label,
  ) =>
      row['province'] == label ||
      region == 'US-DC' && row['province'] == 'District of Columbia';

  Future<List<NewsSource>> selected(
    NewsSelection s,
    String tab, {
    required bool force,
  }) async {
    final rows = await priorityRows(s.country, force: force);
    final result = <NewsSource>[];
    for (final row in rows) {
      final category = row['category']! as String;
      final city = row['city']! as String;
      final local = category == 'Local';
      if (local
          ? !matchesProvince(row, s.region, s.province)
          : city.isNotEmpty || row['province'] != '') {
        continue;
      }
      final scope = local ? s.region : s.country;
      if (!s.includes(tab, category, scope, city)) continue;
      final url = parseWebUri(row['url'])!;
      if (url.scheme != 'https' || url.userInfo.isNotEmpty) continue;
      result.add(
        NewsSource(
          id: 'rss-${s.country}:$url',
          publisher: row['publisher']! as String,
          url: url,
          category: category,
          city: city.isEmpty ? null : city,
          region: scope,
          priority: row['low'] == true
              ? 3
              : 'ABC'.indexOf(row['grade']! as String),
        ),
      );
    }
    return result;
  }

  final _nextAttempt = <String, DateTime>{};
  Future<List<Map<String, Object?>>> _remote(
    String key, {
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
        (!(_nextAttempt[key]?.isAfter(now) ?? false) &&
            (cached == null ||
                now.difference(cached.updatedAt) >=
                    const Duration(minutes: 15)))) {
      try {
        final HttpPayload response = await http.get(
          Uri.parse('$firestoreRoot/public_config/$key'),
          limit: 1024 * 1024,
          deadline: const Duration(milliseconds: 2500),
        );
        final Object? body = jsonDecode(utf8.decode(response.bytes));
        final Object? fresh = firestoreFields(asMap(body)['fields'])['sources'];
        if (fresh is List<Object?> &&
            fresh.length <= 1000 &&
            fresh.every((Object? row) => row is Map<String, Object?>)) {
          entries = fresh;
          await store.put(
            Buckets.providerCache,
            StoredDocument(cacheKey, <String, Object?>{'sources': fresh}, now),
          );
        }
      } on Exception {
        _nextAttempt[key] = now.add(const Duration(minutes: 2));
        // A transient provider failure leaves the last valid configuration in use.
      }
    }
    return entries is List<Object?>
        ? entries.whereType<Map<String, Object?>>().toList()
        : const <Map<String, Object?>>[];
  }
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
