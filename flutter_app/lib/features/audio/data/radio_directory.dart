import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';
import '../domain/radio_station.dart';
import 'published_audio.dart';

class StationPage {
  const StationPage(this.stations, {this.hasMore = false});

  final List<RadioStation> stations;
  final bool hasMore;
}

class RadioDirectory {
  RadioDirectory(this.http, this.store, this.assets, this.published);

  final BoundedHttp http;
  final DocumentStore store;
  final AssetBundle assets;
  final PublishedAudio published;
  static const int _pageSize = 40;
  final Map<String, String> _icecastCursors = <String, String>{};

  Future<StationPage> search(RadioFilter filter, int page, {void Function(List<RadioStation>)? onBundled}) async {
    final Object? bundled = jsonDecode(await assets.loadString('assets/audio/curated-radio.json'));
    final List<RadioStation> first = <RadioStation>[
      ..._rows(bundled).map(RadioStation.fromJson),
      ...await local(Buckets.manualStations),
      for (final String mix in <String>['aac-128', 'rock-128', 'mellow-128', 'global-128', 'serenity'])
        RadioStation(AudioItem(
          id: 'rp_$mix', title: 'Radio Paradise · $mix', publisher: 'Radio Paradise',
          streams: <Uri>[Uri.https('stream.radioparadise.com', '/$mix.m3u')], live: true,
        ), country: 'US', genre: 'Music', language: 'English'),
    ];
    if (page == 0) onBundled?.call(deduplicateStations(first.where(filter.matches).toList()));
    final Map<String, Object?> providers = await published.providers();
    final int offset = page * _pageSize;
    final List<StationPage> others = await Future.wait(<Future<StationPage>>[
      if (providers['radioBrowser'] != false) _safe(() => _browser(filter, offset)),
      if (providers['onlineRadios'] != false) _safe(() => _online(filter, offset)),
      if (providers['icecast'] != false && (filter.query.isNotEmpty || filter.category.isNotEmpty))
        _safe(() => _icecast(filter, page)),
    ]);
    return StationPage(
      deduplicateStations(<RadioStation>[
        if (page == 0) ...first.where(filter.matches),
        for (final StationPage other in others) ...other.stations.where(filter.matches),
      ]),
      hasMore: others.any((StationPage other) => other.hasMore),
    );
  }

  Future<StationPage> _safe(Future<StationPage> Function() work) async {
    try {
      return await work();
    } on Exception {
      return const StationPage(<RadioStation>[]);
    }
  }

  Future<List<RadioStation>> local(String bucket) async =>
      (await store.read(bucket)).map((StoredDocument row) => RadioStation.fromJson(row.payload)).toList();

  Future<void> save(String bucket, RadioStation station) =>
      store.put(bucket, StoredDocument(station.item.id, station.toJson(), DateTime.now()));

  Future<void> remove(String bucket, RadioStation station) => store.delete(bucket, station.item.id);

  Future<Object?> _fetch(Uri uri) async {
    final String key = 'radio:$uri';
    final StoredDocument? cached = await store.get(Buckets.providerCache, key);
    if (cached != null && DateTime.now().difference(cached.updatedAt) < const Duration(minutes: 8)) {
      return cached.payload['body'];
    }
    try {
      final Object? value = await http.json(uri, limit: 512000);
      await store.put(Buckets.providerCache, StoredDocument(key, <String, Object?>{'body': value}, DateTime.now()));
      return value;
    } on Exception {
      if (cached != null) return cached.payload['body'];
      rethrow;
    }
  }

  Future<StationPage> _browser(RadioFilter filter, int offset) async {
    final Map<String, String> params = <String, String>{
      'hidebroken': 'true', 'order': 'votes', 'reverse': 'true', 'limit': '40',
      'offset': offset.toString(), if (filter.country.isNotEmpty) 'countrycode': filter.country,
      if (filter.language.isNotEmpty) 'language': filter.language,
      if (filter.category.isNotEmpty) 'tag': filter.category,
    };
    final List<List<Map<String, Object?>>> documents = await Future.wait(
      (filter.query.isEmpty ? <String>['name'] : <String>['name', 'state', 'country', 'tag']).map(
        (String field) async {
          for (final String host in <String>['de1.api.radio-browser.info', 'all.api.radio-browser.info']) {
            try {
              return _rows(await _fetch(Uri.https(host, '/json/stations/search', <String, String>{
                ...params, if (filter.query.isNotEmpty) field: filter.query,
              })));
            } on Exception {
              continue;
            }
          }
          return <Map<String, Object?>>[];
        },
      ),
    );
    return StationPage(
      documents.expand((List<Map<String, Object?>> rows) => rows)
          .map((Map<String, Object?> row) => _station(row,
            id: 'stationuuid', title: 'name', streams: <String>['url_resolved', 'url'],
            artwork: 'favicon', country: 'countrycode', genre: 'tags'))
          .whereType<RadioStation>().toList(),
      hasMore: documents.any((List<Map<String, Object?>> rows) => rows.length >= _pageSize),
    );
  }

  Future<StationPage> _online(RadioFilter filter, int offset) async {
    final Object? response = await _fetch(Uri.https('www.onlineradios.app', '/api/v1/stations', <String, String>{
      'limit': '40', 'offset': offset.toString(),
      if (filter.query.isNotEmpty) 'q': filter.query else if (filter.category.isNotEmpty) 'genre': filter.category.toLowerCase(),
      if (filter.country.isNotEmpty) 'country': filter.country.toLowerCase(),
    }));
    final Map<String, Object?> page = asMap(response);
    final List<RadioStation> stations = _rows(page['stations']).map((Map<String, Object?> row) {
      return _station(<String, Object?>{...row, 'id': 'online_${row['id']}'},
        id: 'id', title: 'name', streams: <String>['stream_url'],
        artwork: 'logo_url', country: 'country', genre: 'genre');
    }).whereType<RadioStation>().toList(growable: false);
    final Object? upcoming = page['next_offset'];
    return StationPage(stations, hasMore: upcoming is int && upcoming > offset);
  }

  Future<StationPage> _icecast(RadioFilter filter, int page) async {
    final String key = '${filter.query}|${filter.category}';
    final String? cursor = _icecastCursors['$key:$page'];
    if (page > 0 && cursor == null) return const StationPage(<RadioStation>[]);
    final Uri url = Uri.https('dir.xiph.org', filter.query.isEmpty ? '/genres/${filter.category}' : '/search', <String, String>{
      if (filter.query.isNotEmpty) 'q': filter.query,
      'cursor': ?cursor,
    });
    final document = html.parse(await http.text(url, limit: 192000));
    final List<RadioStation> stations = <RadioStation>[];
    for (final card in document.querySelectorAll('.card')) {
      final String title = card.querySelector('.card-title')?.text.trim() ?? '';
      final Uri? stream = parseWebUri(card.querySelector('.card-footer a.btn-primary')?.attributes['href']);
      if (stream == null || title.isEmpty) continue;
      stations.add(RadioStation(
        AudioItem(id: 'ice_${articleId(stream)}', title: title, publisher: title, streams: <Uri>[stream], live: true),
        genre: card.querySelectorAll('a[href^="/genres/"]').map((e) => e.text).join(', '),
      ));
    }
    for (final link in document.querySelectorAll('a.page-link')) {
      if (link.text.trim() == 'Next') {
        final String? next = url.resolve(link.attributes['href'] ?? '').queryParameters['cursor'];
        if (next != null) _icecastCursors['$key:${page + 1}'] = next;
      }
    }
    return StationPage(stations, hasMore: _icecastCursors.containsKey('$key:${page + 1}'));
  }

  List<Map<String, Object?>> _rows(Object? value) =>
      value is List<Object?> ? value.whereType<Map<String, Object?>>().toList() : <Map<String, Object?>>[];

  RadioStation? _station(Map<String, Object?> row, {
    required String id, required String title, required List<String> streams,
    required String artwork, required String country, required String genre,
  }) {
    final String key = row[id]?.toString() ?? '';
    final String name = (row[title] as String? ?? '').trim();
    final Set<Uri> urls = streams.map((String field) => parseWebUri(row[field])).whereType<Uri>().toSet();
    if (name.isEmpty || key.isEmpty || urls.isEmpty) return null;
    return RadioStation(
      AudioItem(id: key, title: name, publisher: name, live: true, streams: urls.toList(),
        artwork: parseWebUri(row[artwork])),
      country: (row[country] as String? ?? '').toUpperCase(), state: row['state'] as String? ?? '',
      city: row['city'] as String? ?? '', genre: row[genre] as String? ?? '', language: row['language'] as String? ?? '',
      site: parseWebUri(row['website'] ?? row['homepage']),
    );
  }
}
