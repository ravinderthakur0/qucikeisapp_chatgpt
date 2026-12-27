import 'package:quickies/core/data/technical_log.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';
import 'rss_health.dart';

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
  final bool scoped;
  final String? province;
  final List<String> cities;
  const NewsSelection({
    this.country = 'CA',
    this.scoped = false,
    this.province,
    this.cities = const [],
    this.region,
    this.city,
    this.categories = CatalogueCategories.baseline,
    this.chosenUrls,
    this.imports = const [],
    this.revision = 0,
    this.following = const <String>[],
  });

  final String country;
  final String? region;
  final String? city;
  final List<String> categories;
  final Iterable<String> following;
  final Set<String>? chosenUrls;
  final List<Map<String,Object?>> imports;
  final int revision;

  bool accepts(String? id) {
    if (chosenUrls == null) return true;
    final prefix = 'rss-$country:';
    return id != null && id.startsWith(prefix) && chosenUrls!.contains(id.substring(prefix.length));
  }

  Iterable<Map<String,Object?>> chosen(Iterable<Map<String,Object?>> rows) =>
    rows.where((row) => chosenUrls?.contains(row['url']) ?? true);

  bool includes(
    String tab,
    String category,
    String? scope, [
    String? sourceCity,
  ]) {
    if (scoped) {
      if (!categories.contains(category) ||
          !categories.contains(tab) ||
          tab != 'My Feed' && category != tab) {
        return false;
      }
      if (category != 'Local') return scope == country;
      if (scope != null && scope != region) {
        return imports.any((row) => row['additionalLocal'] == true &&
            row['province'] == scope && row['city'] == (sourceCity ?? '') &&
            chosenUrls?.contains(row['url']) == true);
      }
      return scope != null &&
          scope == region &&
          region != country &&
          (sourceCity == null ||
              sourceCity.isEmpty ||
              cities.contains(sourceCity));
    }
    if (!categories.contains(tab)) return false;
    final String place = scope ?? 'CA';
    final domestic = domesticCategory(place);
    final allowed =
        categories.contains(category) ||
        (category == domestic && categories.contains('National')) ||
        (category == 'National' && categories.contains(domestic));
    final bool local = place == region && region != country;
    final bool followedCountryCategory =
        allowed ||
        (place == 'IN' &&
            category == 'India' &&
            !categories.contains('India') &&
            country != 'IN');
    final bool followed =
        following.contains(place) && categories.contains('Local:$place');
    final bool world =
        category == 'World' && (place == 'CA' || place == country);
    if (tab == 'My Feed') {
      return (local && categories.contains('Local')) ||
          (allowed && (place == country || world)) ||
          (followed &&
              (place.contains('-') ||
                  !<String>{'CA', 'IN', 'US'}.contains(place) ||
                  followedCountryCategory));
    }
    if (tab == 'Local') return local;
    if (tab.startsWith('Local:')) {
      return place == tab.substring(6) &&
          followed &&
          (!<String>{'CA', 'IN', 'US'}.contains(place) ||
              followedCountryCategory);
    }
    if (countryTabs.containsKey(tab)) {
      return place == countryTabs[tab] &&
          (category == tab ||
              category == 'National' ||
              (category != 'World' && allowed));
    }
    if (tab == 'National') {
      return place == country &&
          category != 'World' &&
          (category == 'National' || categories.contains(category));
    }
    return category == tab && (place == country || tab == 'World' && world);
  }

  Set<String> scopes(String tab) {
    if (scoped) {
      return {
        if (categories.contains(tab) && categories.any(rssInterests.contains))
          country,
      };
    }
    if (!categories.contains(tab)) return <String>{};
    if (countryTabs[tab] case final String scope) return {scope};
    if (tab == 'Local') {
      return <String>{if (region != country && region != null) region!};
    }
    if (tab.startsWith('Local:')) {
      final String place = tab.substring(6);
      return following.contains(place) ? <String>{place} : <String>{};
    }
    return <String>{
      if (tab != 'My Feed' ||
          categories.any(
            (category) =>
                category != 'My Feed' &&
                category != 'Local' &&
                !category.startsWith('Local:'),
          ))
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
  NewsSources(this.http, this.bundle, this.store, {
    this.health,
    bool requireApproved = false,
  }) : _requireApproved = kReleaseMode || requireApproved;

  final BoundedHttp http;
  final AssetBundle bundle;
  final DocumentStore store;
  final RssHealth? health;
  final bool _requireApproved;
  void Function(String, List<Map<String, Object?>>)? onCatalogue;

  static bool eligible(Map<String, Object?> row, NewsSelection s) {
    final url = parseWebUri(row['url']);
    if (row['country'] != s.country || row['enabled'] == false ||
        url == null || url.scheme != 'https' || url.userInfo.isNotEmpty) {
      return false;
    }
    if (row['category'] != 'Local') return row['city'] == '' && row['province'] == '';
    if (row['additionalLocal'] == true && row['pack'] is String &&
        row['province'] is String && row['province'] != '') {
      return true;
    }
    return matchesProvince(row, s.region, s.province) &&
        (row['city'] == '' || s.cities.contains(row['city']));
  }

  static List<String> supported(Iterable<Map<String, Object?>> rows, NewsSelection selection) {
    final names = rows.where((row) => eligible(row, selection)).map((row) => row['category']).toSet();
    return rssInterests.where(names.contains).toList();
  }
  static const String firestoreRoot =
      'https://firestore.googleapis.com/v1/projects/quickiesnewsapp/databases/'
      'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a/documents';

  final _managed = <String,Set<String>>{};
  bool denied(String country,Uri url)=>_managed[country]?.contains(articleId(url))==true &&
    _allowedIds[country]?.contains('rss-$country:$url')!=true;

  Iterable<Map<String,Object?>> effectiveRows(List<Map<String,Object?>> policy,NewsSelection selection) sync* {
    // Firebase can veto a URL but cannot subscribe the reader to one.
    for(final row in selection.imports){
      final url=parseWebUri(row['url']);
      if(url==null || denied(selection.country,url) || selection.chosenUrls?.contains(row['url'])!=true)continue;
      yield row;
    }
  }

  final _allowedIds = <String, Set<String>>{};

  bool allowsArticle(String country, String? id, [List<Map<String,Object?>> imports = const []]) {
    if (id == null || !id.startsWith('rss-$country:')) return true;
    final allowed = _allowedIds[country];
    if (allowed == null || allowed.contains(id)) return true;
    final uri = parseWebUri(id.substring('rss-$country:'.length));
    return uri != null && !denied(country,uri) && imports.any((r) => r['url'] == uri.toString());
  }

  Future<List<Map<String, Object?>>> priorityRows(
    String country, {
    bool force = false,
    bool localOnly = false,
  }) async {
    if (!rssCountries.containsKey(country)) return [];
    final remote = await _remote(
      'rss-$country',
      force: force,
      localOnly: localOnly,
    );
    final approved = await _approved(country, remote);
    final known = _managed.putIfAbsent(country, () => {});
    for (final row in remote ?? approved) {
      if (parseWebUri(row['url']) case final Uri url) known.add(articleId(url));
    }
    if (remote != null) {
      _allowedIds[country] = {for (final row in approved) 'rss-$country:${parseWebUri(row['url'])}'};
    }
    if (!localOnly) onCatalogue?.call(country, approved);
    return approved;
  }

  Future<List<Map<String,Object?>>> _approved(String country,List<Map<String,Object?>>? remote) async {
    final rows=remote??const <Map<String,Object?>>[];
    final approved = rows
        .where(
          (row) =>
              row['country'] == country &&
              (!_requireApproved ||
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
    return approved;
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
    final seen = <String>{};
    for (final row in effectiveRows(rows,s)) {
      final category = row['category']! as String;
      final city = row['city']! as String;
      final local = category == 'Local';
      if (!eligible(row, s)) continue;
      final scope = row['additionalLocal'] == true
          ? row['province']! as String
          : local ? s.region : s.country;
      if (!s.includes(tab, category, scope, city)) continue;
      final url = parseWebUri(row['url'])!;
      if (!seen.add(_sourceKey(url))) continue;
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

  // Legacy, unscoped readers have no explicit subscriptions.
  Future<List<NewsSource>> forScope(String scope, {required bool force}) async => const [];

  static String _sourceKey(Uri url) =>
      canonicalArticleUri(url).toString().replaceFirst(RegExp(r'/$'), '');

  final _observed = <String, int>{};
  int observedRevision(String country) => _observed[country] ?? 0;

  Future<int> localRevision(String country) async {
    final doc = await store.get(Buckets.providerCache, 'published-news:rss-$country');
    return switch (doc?.payload['revision']) { int revision => revision, _ => 0 };
  }

  Future<int?> serverRevision(String country) async {
    final document = Uri.parse('$firestoreRoot/public_config/rss-$country');
    final stamp = await http.get(
      document.replace(queryParameters: {'mask.fieldPaths': 'revision'}),
      limit: 4096,
      deadline: const Duration(milliseconds: 2500),
    );
    final fields = firestoreFields(asMap(jsonDecode(utf8.decode(stamp.bytes)))['fields']);
    return switch (fields['revision']) { int revision => revision, _ => null };
  }

  final _nextAttempt = <String, DateTime>{};
  final _countryRevisions = <String, int>{};
  Future<void> applyPatch(String country, int revision, String patch) async {
    final db = store;
    if (db is! QuickiesStore || patch.length > 1600) return;
    try {
      final change = jsonDecode(patch);
      if (change is! Map || change['base'] is! int || (change['base'] as int) >= revision ||
          change['start'] is! int || change['remove'] is! int || change['rows'] is! List) {
        return;
      }
      final int start = change['start'];
      final int remove = change['remove'];
      final rows = change['rows'] as List;
      if (start < 0 || remove < 0 || !rows.every((row) =>
          row is Map<String, Object?> && row['country'] == country &&
          row['url'] is String && row['publisher'] is String &&
          row['category'] is String && row['city'] is String && row['province'] is String &&
          row['grade'] is String && row['low'] is bool)) {
        return;
      }
      await db.updateDocument(Buckets.providerCache, 'published-news:rss-$country', (previous) {
        final entries = previous?['sources'];
        if (entries is! List || previous?['revision'] != change['base'] ||
            start + remove > entries.length || entries.length - remove + rows.length > 1000) {
          throw const FormatException('Catalogue base unavailable');
        }
        return {'revision': revision, 'managed': _remember(previous), 'sources': [...entries.take(start), ...rows,
          ...entries.skip(start + remove)]};
      });
    } on FormatException {
      // A missed revision or malformed patch requires the current country snapshot.
    }
  }

  Future<void> noteRevision(String country, int revision) async {
    if (!rssCountries.containsKey(country) || revision <= (_countryRevisions[country] ?? 0)) return;
    tech.event(Op.revision);
    _countryRevisions[country] = revision;
    _nextAttempt.remove('rss-$country');
    final key = 'rss-revision-hint:$country';
    if (store case final QuickiesStore db) {
      await db.updateDocument(Buckets.providerCache, key, (previous) {
        final value = previous?['revision'];
        if (value is int && value >= revision) return previous!;
        return {'revision': revision};
      });
    } else {
      await store.put(Buckets.providerCache, StoredDocument(key, {'revision': revision}, DateTime.now()));
    }
  }

  List<String> _remember(Map<String,Object?>? previous) => <String>{
    if (previous?['managed'] case final List ids) ...ids.whereType<String>(),
    if (previous?['sources'] case final List rows)
      for (final row in rows.whereType<Map<String,Object?>>())
        if (parseWebUri(row['url']) case final Uri uri) articleId(uri),
  }.toList();

  final _readsInFlight = <String, Future<List<Map<String, Object?>>?>>{};

  Future<List<Map<String, Object?>>?> _remote(String key, {required bool force, bool localOnly = false}) {
    if (localOnly) return _readRemote(key, force: false, localOnly: true);
    return _readsInFlight.putIfAbsent(key, () async {
      try {
        return await _readRemote(key, force: force);
      } finally {
        _readsInFlight.remove(key);
      }
    });
  }

  Future<List<Map<String, Object?>>?> _readRemote(
    String key, {
    required bool force,
    bool localOnly = false,
  }) async {
    final String cacheKey = 'published-news:$key';
    final DateTime now = DateTime.now();
    Future<StoredDocument?> read(String id) async {
      try {
        return await store.get(Buckets.providerCache, id).timeout(const Duration(seconds: 2));
      } on Object catch (error, stack) {
        tech.event(Op.catalogue, source: Origin.cache, error: error, stack: stack);
        return null;
      }
    }
    final cached = await read(cacheKey);
    Object? entries = cached?.payload['sources'];
    final priority = key.startsWith('rss-');
    final country = priority ? key.substring(4) : '';
    final hint = priority && !localOnly ? await read('rss-revision-hint:$country') : null;
    final diskRevision = switch (hint?.payload['revision']) { int n => n, _ => 0 };
    final memoryRevision = _countryRevisions[country] ?? 0;
    final requestedRevision = diskRevision > memoryRevision ? diskRevision : memoryRevision;
    final cachedRevision = cached?.payload['revision'];
    if (cached?.payload['managed'] case final List ids) {
      _managed.putIfAbsent(country, () => {}).addAll(ids.whereType<String>());
    }
    if (priority && (entries is! List || entries.isNotEmpty && !entries.any((row) =>
        row is Map<String, Object?> && row['country'] == country &&
        row['url'] is String && row['category'] is String &&
        row['province'] is String && row['city'] is String && row['publisher'] is String))) {
      if (cached != null) tech.event(Op.catalogue, source: Origin.cache, failed: true);
      entries = null;
    }
    if (entries != null) tech.event(Op.catalogue, source: Origin.cache);
    if (priority && entries != null && cachedRevision is int) {
      _observed[country] = cachedRevision;
    }
    final revisionChanged = entries == null || requestedRevision > (cachedRevision is int ? cachedRevision : 0);
    final ttl = priority ? const Duration(days: 1) : const Duration(minutes: 15);
    if (!localOnly &&
        (force ||
            (!(_nextAttempt[key]?.isAfter(now) ?? false) &&
                (revisionChanged ||
                    cached == null ||
                    cached.updatedAt.isAfter(now) || now.difference(cached.updatedAt) >= ttl)))) {
      try {
        final document = Uri.parse('$firestoreRoot/public_config/$key');
        if (priority && !revisionChanged && cached != null && cachedRevision is int) {
          if (await serverRevision(country) == cachedRevision) {
            if (store is QuickiesStore) {
              await (store as QuickiesStore).updateDocument(Buckets.providerCache, cacheKey, (latest) {
                if (latest == null) throw const FormatException('Cache cleared');
                if (latest['revision'] != cachedRevision) {
                  entries = latest['sources'];
                  return latest;
                }
                return {...latest};
              });
            } else {
              await store.put(Buckets.providerCache, StoredDocument(cacheKey, cached.payload, now));
            }
            return (entries as List<Object?>).whereType<Map<String, Object?>>().toList();
          }
        }
        final HttpPayload response = await http.get(
          document,
          limit: 1024 * 1024,
          deadline: const Duration(milliseconds: 2500),
        );
        final Object? body = jsonDecode(utf8.decode(response.bytes));
        final fields = firestoreFields(asMap(body)['fields']);
        final Object? fresh = fields['sources'];
        if ((!priority || fields['revision'] is int &&
                (fields['revision']! as int) >= requestedRevision &&
                (cachedRevision is! int || (fields['revision']! as int) >= cachedRevision)) &&
            fresh is List<Object?> &&
            fresh.length <= (key.startsWith('rss-') ? 1000 : 400) &&
            fresh.every((Object? row) => row is Map<String, Object?> &&
                (!priority || row['country'] == country && row['category'] is String &&
                    row['url'] is String && row['publisher'] is String &&
                    row['province'] is String && row['city'] is String &&
                    row['low'] is bool && row['grade'] is String))) {
          tech.event(Op.catalogue, source: Origin.internet);
          entries = fresh;
          final payload = <String, Object?>{if(priority) 'managed':_remember(cached?.payload), 'sources': fresh, 'revision': fields['revision']};
          if (priority && store is QuickiesStore) {
            await (store as QuickiesStore).updateDocument(Buckets.providerCache, cacheKey, (previous) {
              final current = previous?['revision'];
              if (current is int && current > (fields['revision']! as int)) {
                entries = previous!['sources'];
                _observed[country] = current;
                return previous;
              }
              _observed[country] = fields['revision']! as int;
              return {...payload, 'managed':_remember(previous)};
            });
          } else {
            await store.put(Buckets.providerCache, StoredDocument(cacheKey, payload, now));
            if (priority) _observed[country] = fields['revision']! as int;
          }
        }
      } on Exception catch (error) {
        if (key.startsWith('rss-')) {
          health?.failure('rss_sync', 'firestore_catalogue', error);
          _nextAttempt[key] = now.add(const Duration(minutes: 2));
        }
        // A transient provider failure leaves the last valid configuration in use.
      }
    }
    final result = entries;
    return result is List<Object?>
        ? result.whereType<Map<String, Object?>>().toList()
        : null;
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
