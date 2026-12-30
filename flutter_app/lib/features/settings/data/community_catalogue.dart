import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/data/technical_log.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';

typedef SourceRow = Map<String, Object?>;
typedef PublisherPack = ({String id, String name});
const audioKinds = {
  'radio': 'Radio',
  'brief': 'News Briefs',
  'podcast': 'Podcasts',
};
const communityHome =
    'https://github.com/ravinderthakur0/Quickies-RSS-Community';
const _root =
    'https://raw.githubusercontent.com/ravinderthakur0/Quickies-RSS-Community/main/';

String? sourceName(Object? raw) =>
    raw is String &&
        raw.trim().isNotEmpty &&
        raw.length <= 140 &&
        !RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]').hasMatch(raw)
    ? raw.trim()
    : null;

Uri? sourceUri(Object? value) {
  if (value is! String || value.length > 1500) return null;
  final url = parseWebUri(value);
  if (url == null ||
      url.scheme != 'https' ||
      url.hasFragment ||
      url.userInfo.isNotEmpty ||
      url.hasPort && url.port != 443 ||
      !RegExp(r'^(?:[a-z0-9-]+\.)+[a-z]{2,63}$').hasMatch(url.host) ||
      const {
        'local',
        'internal',
        'lan',
        'localhost',
        'test',
        'invalid',
        'onion',
      }.contains(url.host.split('.').last) ||
      url.queryParameters.keys.any(
        (key) => RegExp(
          r'pass|secret|token|api[_-]?key|auth|signature|^key$|^sig$|session|credential|^jwt$',
          caseSensitive: false,
        ).hasMatch(key),
      )) {
    return null;
  }
  return canonicalArticleUri(url);
}

String feedReference(String url) =>
    sha256.convert(utf8.encode(url)).toString().substring(0, 16);

bool _open(SourceRow row) =>
    row['appImportAllowed'] != false &&
    row['enabled'] != false &&
    row['removed'] != true &&
    row['blocked'] != true &&
    row['restricted'] != true &&
    row['private'] != true &&
    row['authorized'] != false &&
    (row['access'] == null || row['access'] == 'public') &&
    (row['rightsStatus'] == null ||
        const {
          'unverified',
          'approved',
          'verified',
          'permitted',
          'licensed',
        }.contains(row['rightsStatus'])) &&
    (row['usagePermission'] == null || row['usagePermission'] == 'approved');

bool _permitted(SourceRow row) =>
    _open(row) &&
    row['appImportAllowed'] == true &&
    (row['access'] == 'public' ||
        const {
          'approved',
          'verified',
          'permitted',
          'licensed',
        }.contains(row['rightsStatus']));

class CommunityCatalogue {
  CommunityCatalogue(this.http, this.store);
  final BoundedHttp http;
  final DocumentStore store;
  bool offline = false;
  final _bundles = <String, String>{};
  final _bulk = <String, Future<SourceRow?>>{};
  final _coverage = <String, List<SourceRow>>{};

  Future<List<SourceRow>?> directory(String country) async {
    final packs = await publishers(country);
    if (packs == null) return null;
    return [for (final pack in packs) ...?_coverage['$country/${pack.id}']];
  }

  Future<T?> _load<T>(String path, T Function(SourceRow) parse) async {
    final key = 'community:v3:$path';
    T decode(SourceRow doc) {
      if (doc['schemaVersion'] != 1) throw const FormatException();
      return parse(doc);
    }

    T? prior;
    try {
      final old = await store.get(Buckets.providerCache, key);
      if (old != null) {
        prior = decode(old.payload);
        final age = DateTime.now().difference(old.updatedAt);
        if (!age.isNegative && age < const Duration(hours: 6)) return prior;
      }
    } on Object catch (error) {
      tech.event(Op.catalogue, source: Origin.cache, error: error);
    }
    try {
      final bytes = await http.bytes(
        Uri.parse('$_root$path'),
        limit: path.startsWith('audio/') ? 512 * 1024 : 128 * 1024,
        deadline: const Duration(seconds: 4),
      );
      final doc = asMap(jsonDecode(utf8.decode(bytes)));
      final result = decode(doc);
      try {
        await store.put(
          Buckets.providerCache,
          StoredDocument(key, doc, DateTime.now()),
        );
      } on Object catch (error) {
        tech.event(Op.databaseWrite, source: Origin.cache, error: error);
      }
      return result;
    } on Object catch (error) {
      offline = true;
      tech.event(Op.catalogue, source: Origin.internet, error: error);
      return prior;
    }
  }

  static List<SourceRow> _rows(SourceRow doc, String key, int limit) {
    final rows = doc[key];
    if (rows is! List ||
        rows.length > limit ||
        !rows.every((e) => e is SourceRow)) {
      throw const FormatException();
    }
    return rows.cast<SourceRow>();
  }

  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,120}$');
  Future<List<PublisherPack>?> publishers(String country) async {
    if (!rssCountries.containsKey(country)) return null;
    final path = 'countries/$country/publishers.json';
    final listed = await _load('catalogue.json', (doc) {
      final countries = _rows(doc, 'countries', 250);
      if (countries.any((r) => r['code'] is! String || r['file'] is! String)) {
        throw const FormatException();
      }
      return _open(doc) &&
          countries.any(
            (r) => _open(r) && r['code'] == country && r['file'] == path,
          );
    });
    if (listed == null) return null;
    if (!listed) return [];
    return _load(path, (doc) {
      if (doc['country'] != country) throw const FormatException();
      final result = <String, PublisherPack>{};
      if (!_open(doc)) return <PublisherPack>[];
      if (doc['bundle'] case final String revision
          when _digest.hasMatch(revision)) {
        _bundles[country] = revision;
      }
      for (final row in _rows(doc, 'publishers', 1000)) {
        final id = row['id'];
        final name = sourceName(row['name']);
        if (id is! String ||
            !_id.hasMatch(id) ||
            name == null ||
            row['file'] != 'countries/$country/$id.json') {
          throw const FormatException();
        }
        if (!_open(row)) continue;
        final choices = row['choices'];
        if (choices != null) {
          if (choices is! List || choices.length > 500) {
            throw const FormatException();
          }
          final links = asMap(row['links']);
          _coverage['$country/$id'] = [
            for (final item in choices)
              if (item
                  case [
                    final String ref,
                    final String category,
                    final String region,
                    final String city,
                  ]
                  when RegExp(r'^[a-f0-9]{16}$').hasMatch(ref) &&
                      rssInterests.contains(category) &&
                      region.length <= 140 &&
                      city.length <= 140 &&
                      (category == 'Local') == region.isNotEmpty &&
                      (city.isEmpty || region.isNotEmpty))
                {
                  'pack': id,
                  'publisher': name,
                  'country': country,
                  'category': category,
                  'province': region,
                  'city': city,
                  'ref': ref,
                  if (links[ref] case final String url
                      when feedReference(url) == ref && sourceUri(url) != null)
                    'url': url,
                  'available': true,
                }
              else
                throw const FormatException(),
          ];
          result[id] = (name: name, id: id);
          continue;
        }
        final coverage = row['coverage'];
        // Older indexes only locate packs. Never infer permission from them.
        if (coverage is! List || coverage.length > 500) {
          throw const FormatException();
        }
        _coverage['$country/$id'] = [
          for (final scope in coverage)
            if (scope case [
              final String region,
              final String city,
              final bool permitted,
            ])
              {
                'pack': id,
                'publisher': name,
                'country': country,
                'province': region,
                'category': region.isEmpty ? 'National' : 'Local',
                'city': city,
                'available': permitted,
              }
            else
              throw const FormatException(),
        ];
        result[id] = (name: name, id: id);
      }
      return result.values.toList();
    });
  }

  static final _digest = RegExp(r'^[0-9a-f]{64}$');

  Future<Uint8List?> _revision(String path, String hash) async {
    final key = 'directory:$path';
    try {
      final cached = await store.get(Buckets.providerCache, key);
      if (cached?.payload['hash'] == hash) {
        final bytes = base64Decode(cached!.payload['data']! as String);
        if (sha256.convert(bytes).toString() == hash) return bytes;
      }
    } on Object catch (e) {
      tech.event(Op.catalogue, source: Origin.cache, error: e);
    }
    try {
      final bytes = await http.bytes(
        Uri.parse('$_root$path?v=$hash'),
        limit: 768 * 1024,
        deadline: const Duration(seconds: 8),
      );
      if (sha256.convert(bytes).toString() != hash) {
        throw const FormatException('Directory revision mismatch');
      }
      try {
        await store.put(
          Buckets.providerCache,
          StoredDocument(key, {
            'hash': hash,
            'data': base64Encode(bytes),
          }, DateTime.now()),
        );
      } on Object catch (e) {
        tech.event(Op.databaseWrite, source: Origin.cache, error: e);
      }
      return bytes;
    } on Object catch (e) {
      offline = true;
      tech.event(Op.catalogue, source: Origin.internet, error: e);
      return null;
    }
  }

  Future<List<SourceRow>?> feeds(String country, PublisherPack pack) async {
    final id = pack.id;
    if (!rssCountries.containsKey(country) || !_id.hasMatch(id)) {
      throw const FormatException();
    }
    List<SourceRow> parse(SourceRow doc) {
      if (doc['country'] != country ||
          doc['id'] != id ||
          doc['publisher'] != pack.name) {
        throw const FormatException();
      }
      final result = <String, SourceRow>{};
      if (!_open(doc)) return <SourceRow>[];
      for (final row in _rows(doc, 'feeds', 500)) {
        final url = sourceUri(row['url']);
        if (url == null ||
            !_permitted(row) ||
            !rssInterests.contains(row['category']) ||
            row['country'] != null && row['country'] != country ||
            row['region'] != null && row['region'] is! String ||
            row['city'] != null && row['city'] is! String) {
          continue;
        }
        result[url.toString()] = {
          'publisher': pack.name,
          'pack': id,
          'ref': feedReference(row['url']! as String),
          'url': url.toString(),
          'category': row['category'],
          'country': country,
          'province': row['region'] ?? '',
          'city': row['city'] ?? '',
          'grade': const {'A', 'B', 'C'}.contains(row['grade'])
              ? row['grade']
              : 'B',
          'low': row['low'] == true,
        };
      }
      return result.values.toList();
    }

    if (_bundles[country] case final String hash) {
      final bundle = await _bulk.putIfAbsent(hash, () async {
        final bytes = await _revision('packs/$country.json', hash);
        if (bytes == null) return null;
        final doc = asMap(jsonDecode(utf8.decode(bytes)));
        if (doc['schemaVersion'] != 1 ||
            doc['country'] != country ||
            !_open(doc)) {
          throw const FormatException();
        }
        return asMap(doc['publishers']);
      });
      if (bundle == null) return null;
      final row = bundle[id];
      if (row is! SourceRow || row['schemaVersion'] != 1) return [];
      return parse(row);
    }
    return _load('countries/$country/$id.json', parse);
  }

  void retryBundles() => _bulk.clear();
  bool partialAudio = false;
  Future<List<SourceRow>?> audio([
    String? kind,
    bool Function()? cancelled,
    void Function(int, int)? progress,
  ]) async {
    partialAudio = false;
    if (kind != null && !audioKinds.containsKey(kind)) return null;
    final base = await _load('audio/catalogue.json', (doc) {
      final packs = asMap(doc['packs']);
      final pages = asMap(asMap(doc['pages'])[kind]);
      if (pages.length > 100 ||
          pages.entries.any(
            (entry) =>
                !RegExp(r'^[0-9]{3}$').hasMatch(entry.key) ||
                entry.value is! String ||
                !_digest.hasMatch(entry.value! as String),
          )) {
        throw const FormatException();
      }
      return (
        rows: _audioRows(doc),
        pages: _open(doc) ? pages : <String, Object?>{},
        expand: _open(doc) && kind != null && packs[kind] == 'audio/$kind.json',
      );
    }).timeout(const Duration(seconds: 8));
    if (base == null) return null;
    final result = base.rows
        .where((row) => kind == null || row['kind'] == kind)
        .toList();
    if (base.expand) {
      final more = await _load('audio/$kind.json', (doc) {
        if (doc['kind'] != kind) throw const FormatException();
        return _audioRows(doc);
      });
      partialAudio = more == null;
      if (more != null) result.addAll(more.where((row) => row['kind'] == kind));
    }
    if (kind != null && base.pages.isNotEmpty) {
      final pages = base.pages.entries.toList();
      final parts = List<List<SourceRow>?>.filled(pages.length, null);
      int next = 0, failures = 0, completed = 0;
      Future<void> worker() async {
        while (next < pages.length &&
            failures < 4 &&
            cancelled?.call() != true) {
          final i = next++, page = pages[i];
          final bytes = await _revision(
            'audio/$kind/${page.key}.json',
            page.value! as String,
          );
          if (bytes != null) {
            try {
              parts[i] = await _parsePage(bytes, kind);
            } on Object catch (e) {
              tech.event(Op.catalogue, error: e);
            }
          }
          if (parts[i] == null) failures++;
          progress?.call(++completed, pages.length);
        }
      }

      await Future.wait(
        List.generate(pages.length.clamp(0, 4), (_) => worker()),
      );
      partialAudio = partialAudio || parts.contains(null);
      for (final rows in parts) {
        if (rows != null) result.addAll(rows);
      }
    }
    return result;
  }

  static Future<List<SourceRow>> _parsePage(Uint8List bytes, String kind) =>
      Isolate.run(() {
        final doc = asMap(jsonDecode(utf8.decode(bytes)));
        if (doc['kind'] != kind || doc['schemaVersion'] != 1) {
          throw const FormatException();
        }
        return _audioRows(doc).where((row) => row['kind'] == kind).toList();
      });

  static List<SourceRow> _audioRows(SourceRow doc) {
    final result = <String, SourceRow>{};
    if (!_open(doc)) return result.values.toList();
    for (final row in _rows(doc, 'sources', 3000)) {
      final kind = row['kind'];
      final url = sourceUri(row['url']);
      final name = sourceName(row['name'] ?? row['title']);
      if (!audioKinds.containsKey(kind) ||
          url == null ||
          name == null ||
          !_permitted(row)) {
        continue;
      }
      result[url.toString()] = {
        'kind': kind,
        'url': url.toString(),
        'name': name,
        'community': true,
        if (sourceUri(row['artwork']) case final Uri image)
          'artwork': image.toString(),
        'category': sourceName(row['category']) ?? '',
        for (final key in ['city','state','province','region'])
          if (sourceName(row[key]) case final String place) key: place,
        'publisher': sourceName(row['publisher']) ?? name,
        'country': sourceName(row['country']) ?? '',
        'language': sourceName(row['language']) ?? '',
      };
    }
    return result.values.toList();
  }
}
