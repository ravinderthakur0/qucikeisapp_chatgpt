import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/data/technical_log.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';
import 'reader_settings.dart';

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

  static const _state = 'community:directory:v1';
  static final _checks = Expando<Future<void>>();
  Future<void> checkUpdates() => _checks[store] ??=
      _check().whenComplete(() => _checks[store] = null);

  Future<void> _check() async {
    try {
      final now = DateTime.now();
      final prior = await store.get(Buckets.providerCache, _state);
      if (prior != null) {
        final age = now.difference(prior.updatedAt);
        if (!age.isNegative && age < const Duration(days: 1)) return;
      }
      final raw = await http.bytes(Uri.parse('${_root}packs/version.txt'),
          limit: 16, deadline: const Duration(seconds: 4));
      final version = int.tryParse(ascii.decode(raw).trim());
      final previous = prior?.payload['version'] as int? ?? 0;
      if (version == null || version < 1 || version < previous) return;
      if (prior != null && version == previous) {
        await store.put(Buckets.providerCache, StoredDocument(_state, prior.payload, now));
        return;
      }
      final bytes = await http.bytes(Uri.parse('${_root}packs/changes.json?v=$version'),
          limit: 65536, deadline: const Duration(seconds: 5));
      final doc = asMap(jsonDecode(utf8.decode(bytes)));
      final files = asMap(doc['files']);
      if (doc['version'] != version || !files.containsKey('catalogue.json') ||
          !files.containsKey('audio/catalogue.json') ||
          files.values.any((v) => v is! String || !_digest.hasMatch(v))) {
        throw const FormatException('Invalid directory manifest');
      }
      await store.put(Buckets.providerCache, StoredDocument(_state, doc, now));
    } on Object catch (error, stack) {
      tech.event(Op.catalogue, source: Origin.internet, error: error, stack: stack);
    }
  }

  // Reconcile by URL, never by name. A replacement URL requires fresh consent.
  Future<bool> synchronize(ReaderSettings settings) async {
    await checkUpdates();
    await settings.audioReady;
    if (settings.audioPending || settings.needsPreparation || settings.manualRefreshId != null ||
        !settings.setupComplete) {
        return false;
      }
    final state = await store.get(Buckets.providerCache, _state);
    if (state == null) return false;
    final files = asMap(state.payload['files']);
    final country = settings.country;
    final appliedKey = 'community:applied:$country';
    final prior = await store.get(Buckets.providerCache, appliedKey);
    if (prior?.payload['version'] == state.payload['version'] &&
        (settings.audioChoices['imports'] is! List ||
        (await store.get(Buckets.providerCache, 'community:applied:audio'))?.payload['version'] == state.payload['version'])) {
        return false;
      }
    final previous = asMap(prior?.payload['files']);
    final rev = settings.rssRevision;
    final audio = settings.audioChoices;
    final audioRev = audio['revision'];
    final feeds = settings.importsFor(country);
    List<SourceRow>? nextFeeds, nextAudio;
    if (feeds.any((r) => r['pack'] != null) &&
        ['catalogue.json', 'countries/$country/publishers.json', 'packs/$country.json']
            .any((path) => files[path] != previous[path])) {
      final packs = await publishers(country);
      if (packs == null || offline) return false;
      final ids = feeds.map((r) => r['pack']).toSet();
      final updated = <Object?, SourceRow>{};
      for (final pack in packs.where((p) => ids.contains(p.id))) {
        final rows = await this.feeds(country, pack);
        if (rows == null || offline) return false;
        for (final row in rows) {
          updated[row['url']] = row;
        }
      }
      final result = <SourceRow>[];
      for (final row in feeds) {
        final fresh = updated[row['url']];
        if (row['custom'] == true || row['pack'] == null) {
          result.add(row);
        } else if (fresh != null && fresh['pack'] == row['pack'] &&
            fresh['category'] == row['category'] && fresh['province'] == row['province'] &&
            fresh['city'] == row['city']) {
          result.add({...row, ...fresh});
        }
      }
      if (jsonEncode(result) != jsonEncode(feeds)) nextFeeds = result;
    }

    final backups = <String>[];
    if (audio['imports'] case final List imports) {
      final audioKey = 'community:applied:audio';
      final last = await store.get(Buckets.providerCache, audioKey);
      final before = asMap(last?.payload['files']);
      final affected = <Object?>{};
      var blocked = false;
      final fresh = <Object?, SourceRow>{};
      final paths = {...before.keys, ...files.keys};
      for (final path in paths) {
        if (!path.startsWith('audio/') || files[path] == before[path]) continue;
        final parts = path.split('/');
        final page = parts.length == 3;
        final backup = 'community:pending:$path';
        final pending = await store.get(Buckets.providerCache, backup);
        final old = pending ?? await store.get(Buckets.providerCache,
            page ? 'directory:$path' : 'community:v3:$path');
        if (old == null && last == null) continue;
        final hash = files[path] as String?;
        if (page && pending == null && old != null && old.payload['hash'] == hash && last == null) continue;
        if (old != null) {
          if (pending == null) {
            await store.put(Buckets.providerCache, StoredDocument(backup, old.payload, DateTime.now()));
          }
          backups.add(backup);
        }
        if (page) {
          if (old != null) {
            final bytes = base64Decode(old.payload['data']! as String);
            for (final row in await _parsePage(bytes, parts[1])) {
              affected.add(row['url']);
            }
          }
          if (hash == null) continue;
          final bytes = await _revision(path, hash);
          if (bytes == null) return false;
          for (final row in await _parsePage(bytes, parts[1])) {
            fresh[row['url']] = row;
          }
        } else {
          if (old != null) {
            for (final row in _audioRows(old.payload)) {
              affected.add(row['url']);
            }
          }
          if (hash == null) continue;
          final rows = await _load(path, (doc) {
            if (path == 'audio/catalogue.json' && !_open(doc)) {
              blocked = true;
              affected.addAll(imports.whereType<SourceRow>().map((r) => r['url']));
            }
            return _audioRows(doc);
          });
          if (rows == null || offline) return false;
          for (final row in rows) {
            fresh[row['url']] = row;
          }
        }
      }
      if (affected.isNotEmpty || fresh.isNotEmpty) {
        var changed = false;
        final result = <SourceRow>[];
        var i = 0;
        for (final row in imports.whereType<SourceRow>()) {
          if (++i % 1500 == 0) await Future<void>.delayed(Duration.zero);
          final url = row['url'];
          final item = fresh[url];
          if (row['community'] != true || row['custom'] == true ||
              !affected.contains(url) && item == null) {
            result.add(row);
          } else if (!blocked && item != null && item['kind'] == row['kind']) {
            result.add(item);
            if (jsonEncode(row) != jsonEncode(item)) changed = true;
          } else {
            changed = true;
          }
        }
        if (changed) nextAudio = result;
      }
    }
    if (settings.country != country || settings.rssRevision != rev ||
        settings.audioChoices['revision'] != audioRev) {
        return false;
      }
    if (nextFeeds != null || nextAudio != null) {
      if (!await settings.reconcileDirectory(rev, audioRev, nextFeeds, nextAudio)) return false;
    }
    await store.put(Buckets.providerCache, StoredDocument(appliedKey, state.payload, DateTime.now()));
    if (audio['imports'] is List) {
      await store.put(Buckets.providerCache, StoredDocument('community:applied:audio', state.payload, DateTime.now()));
      for (final backup in backups) {
        await store.delete(Buckets.providerCache, backup);
      }
    }
    return nextFeeds != null;
  }

  Future<T?> _load<T>(String path, T Function(SourceRow) parse) async {
    final key = 'community:v3:$path';
    T decode(SourceRow doc) {
      if (doc['schemaVersion'] != 1) throw const FormatException();
      return parse(doc);
    }

    T? prior;
    String? expected;
    try {
      final state = await store.get(Buckets.providerCache, _state);
      expected = asMap(state?.payload['files'])[path] as String?;
      final old = await store.get(Buckets.providerCache, key);
      if (old != null) {
        final age = DateTime.now().difference(old.updatedAt);
        if (expected == null || old.payload['_fileHash'] == expected ||
            old.payload['_fileHash'] == null &&
                sha256.convert(utf8.encode('${jsonEncode(old.payload)}\n')).toString() == expected) {
          prior = decode(old.payload);
          if (expected != null || !age.isNegative && age < const Duration(hours: 6)) return prior;
        }
      }
    } on Object catch (error) {
      tech.event(Op.catalogue, source: Origin.cache, error: error);
    }
    try {
      final bytes = await http.bytes(
        Uri.parse('$_root$path').replace(queryParameters: expected == null ? null : {'v': expected}),
        limit: path.startsWith('audio/') ? 512 * 1024 : 128 * 1024,
        deadline: const Duration(seconds: 4),
      );
      final digest = sha256.convert(bytes).toString();
      if (expected != null && digest != expected) throw const FormatException('Directory mismatch');
      final doc = asMap(jsonDecode(utf8.decode(bytes)));
      final result = decode(doc);
      doc['_fileHash'] = digest;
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
      if (prior != null) return prior;
      try {
        final old = await store.get(Buckets.providerCache, key);
        return old == null ? null : decode(old.payload);
      } on Object {
        return null;
      }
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
