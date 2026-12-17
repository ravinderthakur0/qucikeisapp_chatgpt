import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';

class NewsSources {
  NewsSources(this.http, this.bundle);

  final BoundedHttp http;
  final AssetBundle bundle;

  static const String firestoreRoot =
      'https://firestore.googleapis.com/v1/projects/quickiesnewsapp/databases/'
      'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a/documents/public_config';

  Future<List<NewsSource>> all(Iterable<String> regions) async {
    final Set<String> active = <String>{...regions, 'US'};
    final List<NewsSource> bundled = await _bundled();
    final List<List<NewsSource>> remote = await Future.wait(<Future<List<NewsSource>>>[
      _remote('rss', null),
      for (final String region in active) _remote('local-$region', region),
    ]);
    final Map<Uri, NewsSource> merged = <Uri, NewsSource>{
      for (final List<NewsSource> group in remote)
        for (final NewsSource item in group) item.url: item,
    };
    for (final NewsSource item in bundled) {
      if (item.region == null || active.contains(item.region)) {
        merged.putIfAbsent(item.url, () => item);
      }
    }
    return merged.values.toList(growable: false);
  }

  Future<List<NewsSource>> _bundled() async {
    final Object? value = jsonDecode(await bundle.loadString('assets/news/default-feeds.json'));
    if (value is! List<Object?>) return <NewsSource>[];
    return value.whereType<List<Object?>>().where((List<Object?> row) => row.length >= 5)
        .map((List<Object?> row) {
          final Uri? uri = parseWebUri(row[2]);
          if (uri == null) return null;
          final String country = row[4] as String? ?? '';
          return NewsSource(
            id: row[0]! as String, publisher: row[1]! as String, url: uri,
            category: row[3]! as String, region: country.isEmpty ? null : country,
          );
        }).whereType<NewsSource>().toList(growable: false);
  }

  Future<List<NewsSource>> _remote(String key, String? region) async {
    try {
      final Object? body = await http.json(Uri.parse('$firestoreRoot/$key'));
      final Map<String, Object?> fields = firestoreFields(asMap(body)['fields']);
      final Object? entries = fields['sources'];
      if (entries is! List<Object?>) return <NewsSource>[];
      return entries.whereType<Map<String, Object?>>().map((Map<String, Object?> row) {
        final Uri? uri = parseWebUri(row['url']);
        if (uri == null || row['enabled'] == false) return null;
        return NewsSource(
          id: row['id'] as String? ?? uri.toString(),
          publisher: row['publisher'] as String? ?? uri.host,
          url: uri, category: row['category'] as String? ?? 'World', region: region,
        );
      }).whereType<NewsSource>().toList(growable: false);
    } on Exception {
      return <NewsSource>[];
    }
  }
}

Map<String, Object?> asMap(Object? value) => value is Map<String, Object?> ? value : <String, Object?>{};

Map<String, Object?> firestoreFields(Object? fields) => asMap(fields).map(
  (String key, Object? value) => MapEntry<String, Object?>(key, _firestoreValue(value)),
);

Object? _firestoreValue(Object? wrapped) {
  final Map<String, Object?> value = asMap(wrapped);
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('booleanValue')) return value['booleanValue'];
  if (value.containsKey('doubleValue')) return value['doubleValue'];
  if (value case <String, Object?>{'integerValue': final String integer}) return int.tryParse(integer);
  if (value.containsKey('mapValue')) return firestoreFields(asMap(value['mapValue'])['fields']);
  final Object? items = asMap(value['arrayValue'])['values'];
  return items is List<Object?> ? items.map(_firestoreValue).toList(growable: false) : null;
}
