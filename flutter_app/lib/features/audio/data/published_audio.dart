import 'package:quickies/core/data/technical_log.dart';

import 'dart:convert';
import 'dart:isolate';

import '../../../core/models/catalogue.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';
import '../domain/spoken_show.dart';
import '../domain/local_audio.dart';
import '../domain/radio_station.dart';

Future<T> audioCache<T>(Future<T> Function() read, T fallback) async {
  try {
    return await tech.run(
      Op.databaseRead,
      () => read().timeout(const Duration(seconds: 1)),
      source: Origin.cache,
    );
  } on Object {
    return fallback;
  }
}

class PublishedAudio {
  PublishedAudio(this.http, this.store);

  final BoundedHttp http;
  final DocumentStore store;
  final Map<String, Future<Map<String, Object?>>> _pending =
      <String, Future<Map<String, Object?>>>{};

  Set<String> _excluded = {};
  Set<String> _radioBlocks = {};
  Set<String> _providerBlocks = {};
  List<RadioStation> importedRadio = [];
  List<SpokenShow> importedShows = [];

  Future<void> loaded = Future<void>.value();
  Object? _revision;
  LocalAudio? _area;
  String _areaKey = '';
  int _generation = 0;
  void setLocation(Map<String, Object?> settings,String country, List<String> cities, String? province){
    final key = [country,province,...cities].join('|');
    if(key == _areaKey && settings['revision']==_revision) return;
    _areaKey=key;
    _area=LocalAudio(country,cities,province);
    _revision=null;
    setChoices(settings);
  }

  void setChoices(Map<String, Object?> settings) {
    final revision = settings['revision'];
    if (revision != null && revision == _revision) return;
    final generation = ++_generation;
    final hidden = settings['disabled'];
    _excluded = hidden is List ? hidden.whereType<String>().toSet() : {};
    importedRadio = [];
    importedShows = [];
    final rows = settings['imports'];
    _revision = revision;
    loaded = Future<void>.value();
    if (rows is! List) return;
    if (rows.length > 1500) {
      loaded = _background(rows,_area)
          .then<void>((pair) {
            if (_generation != generation) return;
            importedRadio = pair.$1;
            importedShows = pair.$2;
          })
          .onError<Object>((error, stack) {
            tech.event(Op.catalogue, error: error, stack: stack);
            if (_generation == generation) {
              final pair = _readChoices(rows,_area);
              importedRadio = pair.$1;
              importedShows = pair.$2;
            }
          });
    } else {
      final pair = _readChoices(rows,_area);
      importedRadio = pair.$1;
      importedShows = pair.$2;
    }
  }

  static Future<(List<RadioStation>, List<SpokenShow>)> _background(
    List rows, LocalAudio? area,
  ) => Isolate.run(() => _readChoices(rows,area));

  static (List<RadioStation>, List<SpokenShow>) _readChoices(List rows, LocalAudio? area) {
    final importedRadio = <RadioStation>[];
    final importedShows = <SpokenShow>[];
    for (final row in rows.whereType<Map<String, Object?>>()) {
      if (row['community'] != true && row['custom'] != true) continue;
      final url = parseWebUri(row['url']);
      final title = row['name'];
      if (url == null ||
          url.scheme != 'https' ||
          title is! String ||
          title.isEmpty) {
        continue;
      }
      final country = row['country'] is String ? row['country'] as String : '';
      final language = row['language'] is String
          ? row['language'] as String
          : '';
      final publisher = row['publisher'] is String
          ? row['publisher'] as String
          : title;
      final category = row['category'] is String
          ? row['category'] as String
          : '';
      final image = parseWebUri(row['artwork']);
      if (row['kind'] == 'radio') {
        importedRadio.add(
          RadioStation(
            AudioItem(
              id: 'import_${articleId(url)}',
              title: title,
              publisher: publisher,
              artwork: image,
              streams: [url],
              live: true,
            ),
            city: row['city'] is String ? row['city'] as String : '',
            state: [row['state'],row['province'],row['region']].whereType<String>().where((s)=>s.isNotEmpty).firstOrNull??'',
            genre: category,
            country: country,
            language: language,
          ),
        );
      } else if (row['kind'] == 'brief' || row['kind'] == 'podcast') {
        importedShows.add(
          SpokenShow(
            feed: url,
            title: title,
            artwork: image,
            publisher: publisher,
            category: category,
            briefing: row['kind'] == 'brief',
            keywords: [row['city'],row['province'],row['state'],row['region']].whereType<String>().join(' '),
            country: country,
            language: language,
          ),
        );
      }
    }
    if (area == null) return (importedRadio, importedShows);
    return (area.ordered(importedRadio,area.radio),area.ordered(importedShows,area.spoken));
  }

  Set<String> disabledStations(Map<String, Object?> config) => {
    if (config['stations'] case final List rows)
      for (final row in rows.whereType<Map<String, Object?>>())
        if (row['enabled'] == false)
          if (parseWebUri(row['url']) case final Uri uri) articleId(uri),
  };

  Future<void> loadRadioBlocks() async {
    final (config, radio) = await (cachedProviders(), cached('radio')).wait;
    _providerBlocks = blocked(config);
    _radioBlocks = disabledStations(radio);
    // Refresh administrator vetoes in the background without importing Firebase rows.
    await loaded;
    if (importedRadio.isEmpty && importedShows.isEmpty) return;
    try {
      await Future.wait<void>([
        providers().then<void>((data) => _providerBlocks = blocked(data)),
        if (importedRadio.isNotEmpty) stations().then<void>((_) {}),
      ]);
    } on Object catch (error) {
      tech.event(Op.catalogue, error: error);
    }
  }

  bool visibleStation(RadioStation station) => station.item.streams.every(
    (url) =>
        (_excluded.isEmpty ||
            !_excluded.contains(canonicalArticleUri(url).toString())) &&
        (_radioBlocks.isEmpty || !_radioBlocks.contains(articleId(url))) &&
        (_providerBlocks.isEmpty || !_providerBlocks.contains(articleId(url))),
  );

  Future<Map<String, Object?>> providers() => _cached('providers', () async {
    final Object? response = await http.json(
      Uri.parse('${NewsSources.firestoreRoot}/public_config/audio_directory'),
      deadline: const Duration(seconds: 2),
    );
    final Map<String, Object?> fields = firestoreFields(
      asMap(response)['fields'],
    );
    final Object? blocked = fields['blocked'];
    if (blocked != null &&
        (blocked is! List<Object?> ||
            blocked.length > 150 ||
            !blocked.every(
              (Object? item) =>
                  item is String &&
                  RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(item),
            ))) {
      throw const FormatException('Invalid audio source blocks');
    }
    return fields;
  });

  Future<Map<String, Object?>> cached(String id) => audioCache(
    () async =>
        (await store.get(
          Buckets.providerCache,
          'published-audio:$id',
        ))?.payload ??
        <String, Object?>{},
    <String, Object?>{},
  );

  Future<Map<String, Object?>> cachedProviders() => cached('providers');

  Future<List<RadioStation>> stations() async {
    final config = await _cached('radio', () async {
      final response = await http.get(
        Uri.parse('${NewsSources.firestoreRoot}/public_config/radio'),
        limit: 128 * 1024,
        deadline: const Duration(seconds: 3),
      );
      final fields = firestoreFields(
        asMap(jsonDecode(utf8.decode(response.bytes)))['fields'],
      );
      if (fields['stations'] is! List) {
        throw const FormatException('Invalid stations');
      }
      return fields;
    });
    return stationRows(config);
  }

  List<RadioStation> stationRows(Map<String, Object?> config) {
    final rows = config['stations'];
    if (rows is! List) return [];
    final stations = <RadioStation>[];
    for (final row in rows.whereType<Map<String, Object?>>().take(32)) {
      final url = parseWebUri(row['url']);
      final name = row['name'];
      if (url == null ||
          url.scheme != 'https' ||
          name is! String ||
          name.trim().isEmpty ||
          row['enabled'] == false) {
        continue;
      }
      stations.add(
        RadioStation.fromJson({
          'id': 'admin_${row['id'] ?? articleId(url)}',
          'title': name,
          'publisher': name,
          'streams': [url.toString()],
          'live': true,
          'artwork': row['artwork'] ?? row['logo'],
          'language': row['language']?.toString(),
          'country': row['country']?.toString(),
        }),
      );
    }
    return stations;
  }

  Future<List<SpokenShow>> sources() async {
    final Map<String, Object?> body = await _cached('sources', _fetchSources);
    final Object? rows = body['sources'];
    if (rows is! List<Object?>) return <SpokenShow>[];
    return rows
        .map((Object? row) => SpokenShow.fromJson(asMap(row)))
        .whereType<SpokenShow>()
        .toList();
  }

  Future<Map<String, Object?>> _fetchSources() async {
    final List<Map<String, Object?>> results = <Map<String, Object?>>[];
    String? cursor;
    for (int page = 0; page < 20; page++) {
      final HttpPayload response = await http.get(
        Uri.parse('${NewsSources.firestoreRoot}:runQuery'),
        limit: 768 * 1024,
        deadline: const Duration(seconds: 3),
        jsonQuery: <String, Object?>{
          'structuredQuery': <String, Object?>{
            'from': <Object?>[
              <String, Object?>{'collectionId': 'audio_sources'},
            ],
            'where': <String, Object?>{
              'fieldFilter': <String, Object?>{
                'field': <String, String>{'fieldPath': 'enabled'},
                'op': 'EQUAL',
                'value': <String, bool>{'booleanValue': true},
              },
            },
            'orderBy': <Object?>[
              <String, Object?>{
                'field': <String, String>{'fieldPath': '__name__'},
                'direction': 'ASCENDING',
              },
            ],
            if (cursor != null)
              'startAt': <String, Object?>{
                'values': <Object?>[
                  <String, String>{'referenceValue': cursor},
                ],
                'before': false,
              },
            'limit': 150,
          },
        },
      );
      final Object? payload = jsonDecode(utf8.decode(response.bytes));
      if (payload is! List<Object?>) {
        throw const FormatException('Invalid published audio page');
      }
      final List<Map<String, Object?>> documents = payload
          .map((Object? item) => asMap(asMap(item)['document']))
          .where((Map<String, Object?> document) => document['name'] is String)
          .toList();
      for (final Map<String, Object?> document in documents) {
        final Map<String, Object?> fields = firestoreFields(document['fields']);
        final Object? kind = fields['kind'];
        if (fields['enabled'] != true ||
            kind != 'briefs' && kind != 'podcasts') {
          continue;
        }
        final SpokenShow? show = SpokenShow.fromJson(<String, Object?>{
          ...fields,
          'feed': fields['url'],
          'title': fields['name'],
          'briefing': kind == 'briefs',
        });
        if (show != null) results.add(show.toJson());
      }
      if (documents.length < 150) break;
      cursor = documents.last['name']! as String;
    }
    return <String, Object?>{'sources': results};
  }

  Set<String> blocked(Map<String, Object?> providers) {
    final Object? values = providers['blocked'];
    return values is List<Object?>
        ? values.whereType<String>().toSet()
        : <String>{};
  }

  bool isBlocked(SpokenShow show, Set<String> blocked) =>
      _excluded.isNotEmpty &&
          _excluded.contains(canonicalArticleUri(show.feed).toString()) ||
      blocked.isNotEmpty && blocked.contains(articleId(show.feed));

  Future<Map<String, Object?>> _cached(
    String id,
    Future<Map<String, Object?>> Function() fetch,
  ) => _pending.putIfAbsent(
    id,
    () => _read(id, fetch).whenComplete(() {
      _pending.remove(id);
    }),
  );

  Future<Map<String, Object?>> _read(
    String id,
    Future<Map<String, Object?>> Function() fetch,
  ) async {
    final String key = 'published-audio:$id';
    final DateTime now = DateTime.now();
    final cached = await audioCache<StoredDocument?>(
      () => store.get(Buckets.providerCache, key),
      null,
    );
    if (cached != null &&
        now.difference(cached.updatedAt) < const Duration(minutes: 15)) {
      return cached.payload;
    }
    try {
      final Map<String, Object?> fresh = await fetch();
      if (id == 'providers') _providerBlocks = blocked(fresh);
      if (id == 'radio') _radioBlocks = disabledStations(fresh);
      await store.put(Buckets.providerCache, StoredDocument(key, fresh, now));
      return fresh;
    } on Exception catch (error) {
      final Map<String, Object?> prior = cached?.payload ?? <String, Object?>{};
      // Avoid a network request per keystroke during an outage.
      final denied =
          error is HttpFailure && (error.status == 403 || error.status == 404);
      try {
        await store.put(
          Buckets.providerCache,
          StoredDocument(
            key,
            prior,
            denied ? now : now.subtract(const Duration(minutes: 14)),
          ),
        );
      } on Object {
        tech.event(Op.databaseWrite, failed: true);
      }
      return prior;
    }
  }
}
