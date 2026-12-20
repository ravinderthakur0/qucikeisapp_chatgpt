import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';
import '../domain/audio_filter_options.dart';
import '../domain/audio_normalization.dart';
import '../domain/radio_station.dart';
import 'published_audio.dart';
import 'remote_audio_catalogue.dart';

class StationPage {
  const StationPage(this.stations, {this.hasMore = false});

  final List<RadioStation> stations;
  final bool hasMore;
}

class RadioDirectory {
  RadioDirectory(
    this.http,
    this.store,
    this.assets,
    this.published, {
    this.filters,
  });

  final BoundedHttp http;
  late final RemoteAudioCatalogue _remote = RemoteAudioCatalogue(http, store: store);
  final DocumentStore store;
  final AssetBundle assets;
  final PublishedAudio published;
  final AudioFilterOptions? filters;
  static const int _pageSize = 10;
  static const int _localLimit = 12;
  final Map<String, String> _icecastCursors = <String, String>{};
  Future<List<RadioStation>>? _bundled;

  List<RadioStation> _nearby = const [];
  int _preparation = 0;
  int _revision = 0;
  int get localRevision => _revision;
  set localRevision(int value) {
    if (value == _revision) return;
    _revision = value;
    _preparation = 0;
    _nearby = const [];
  }
  static const _localKey = 'setup:local-radio-v2';

  Future<List<RadioStation>> _localDefaults() async {
    if (_preparation != 0 || localRevision == 0) return _nearby;
    final saved = await store.get(Buckets.providerCache, _localKey);
    if (saved == null ||
        saved.payload['revision'] != localRevision ||
        DateTime.now().difference(saved.updatedAt) > const Duration(days: 7)) {
      return const [];
    }
    if (_preparation == 0) {
      _nearby = _rows(saved.payload['stations'])
          .map(RadioStation.fromJson)
          .take(_localLimit)
          .toList();
      _preparation++;
    }
    return _nearby;
  }

  Future<List<RadioStation>> prepareLocal(
    String country,
    String? province,
    String? city,
  ) async {
    final revision = localRevision;
    final cached = await _localDefaults();
    if (_preparation != 0 && revision == localRevision) return cached;
    final request = ++_preparation;
    final best = await _discoverLocal(country, province, city);
    if (request == _preparation && revision == localRevision) {
      _nearby = best;
      if (revision > 0) {
        try {
          await store.put(
            Buckets.providerCache,
            StoredDocument(_localKey, {
              'revision': revision,
              'stations': [for (final row in best) row.toJson()],
            }, DateTime.now()),
          );
        } on Exception {
          // Memory results can still be used with storage full.
        }
      }
    }
    return best;
  }

  Future<List<RadioStation>> _discoverLocal(
    String country, String? province, String? city,
  ) async {
    if (country.isEmpty || (city ?? province ?? '').isEmpty) return const [];
    final results = await Future.wait([
      for (final place in {city, province}.whereType<String>().where((value) => value.isNotEmpty))
        _safe(() async {
          final rows = _rows(await _fetch(Uri.https(
            'de1.api.radio-browser.info', '/json/stations/search', {
              'countrycode': country, 'state': place, 'hidebroken': 'true',
              'order': 'votes', 'reverse': 'true', 'limit': '24',
            },
          )).timeout(const Duration(seconds: 4)));
          return StationPage([
            for (final row in rows)
              if (row['countrycode'] == country &&
                  (row['state']?.toString().trim().toLowerCase() == place.trim().toLowerCase()))
                if (_station(row, id: 'stationuuid', title: 'name', streams: const ['url_resolved','url'],
                  country: 'countrycode', artwork: 'favicon', genre: 'tags') case final RadioStation station) station,
          ]);
        }),
    ]);
    return deduplicateStations(results.expand((page) => page.stations)).take(_localLimit).toList();
  }

  Future<List<RadioStation>> loadBundled() => _loadBundled();

  Future<List<RadioStation>> _loadBundled() => _bundled ??= () async {
    final Object? bundled = jsonDecode(
      await assets.loadString('assets/audio/default-stations.json'),
    );
    return _rows(asMap(bundled)['radio']).map(RadioStation.fromJson).toList();
  }();

  Future<List<RadioStation>> bundled(RadioFilter filter) async {
    final List<RadioStation> base = await _loadBundled();
    final List<RadioStation> manual = await local(Buckets.manualStations);
    final List<RadioStation> curated = deduplicateStations(
      <RadioStation>[...manual, ...base].where(filter.matches),
    );
    return curated;
  }

  Future<AudioFilterOptions> filterOptions(AudioFilterOptions base) async {
    final Set<String> countries = <String>{};
    final Set<String> languages = <String>{};
    for (final RadioStation station in await _loadBundled()) {
      if (station.country.isNotEmpty) {
        countries.add(station.country.toUpperCase());
      }
      languages.addAll(splitLanguageCodes(station.language));
    }
    return base.filtered(
      allowedCountries: countries,
      allowedLanguages: languages,
    );
  }

  Future<StationPage> search(
    RadioFilter filter,
    int page, {
    void Function(List<RadioStation>)? onBundled,
    bool Function()? shouldFetchRemote,
  }) async {
    if (filter.query.isEmpty &&
        filter.category.isEmpty &&
        filter.language.isEmpty &&
        filter.languageCode.isEmpty &&
        filter.country.isEmpty) {
      final curated = await _loadBundled();
      final nearby = await _localDefaults();
      final manual = await local(Buckets.manualStations);
      final merged = deduplicateStations([...manual, ...curated, ...nearby]);
      final curatedIds = {...manual.map((row) => row.item.id), ...curated.map((row) => row.item.id)};
      final rows = [
        ...merged.where((row) => !curatedIds.contains(row.item.id)),
        ...merged.where((row) => curatedIds.contains(row.item.id)),
      ];
      final offset = page == 0 ? 0 : _localLimit + (page - 1) * _pageSize;
      final count = page == 0 ? _localLimit : _pageSize;
      final visible = rows.skip(offset).take(count).toList();
      if (page == 0) onBundled?.call(visible);
      return StationPage(visible, hasMore: rows.length > offset + count);
    }
    final List<RadioStation> first = page == 0
        ? <RadioStation>[
            ...await local(Buckets.manualStations),
            ...await _loadBundled(),
          ].where(filter.matches).toList()
        : const <RadioStation>[];
    if (page == 0 && first.isNotEmpty) {
      onBundled?.call(deduplicateStations(first).take(_pageSize).toList());
    }
    final bool discovery =
        filter.query.isNotEmpty ||
        filter.category.isNotEmpty ||
        filter.language.isNotEmpty ||
        filter.languageCode.isNotEmpty;
    final remote = discovery && shouldFetchRemote?.call() != false
        ? await _remote.search(
            kind: 'radio',
            query: filter.query,
            language: normalizeLanguageCode(
              filter.languageCode.isNotEmpty
                  ? filter.languageCode
                  : filter.language,
            ),
            country: filter.country,
            category: filter.category,
            page: page,
          )
        : null;
    final apiRows = <RadioStation>[
      for (final row in remote?.items ?? const <Map<String, Object?>>[])
        RadioStation.fromJson(row),
    ];
    if (!discovery && page > 0) {
      return StationPage([], hasMore: false);
    }
    final filteredRows = apiRows.where(
      (s) =>
          filter.country.isEmpty ||
          s.country.toUpperCase() == filter.country.toUpperCase(),
    );
    List<RadioStation> localPage = deduplicateStations(<RadioStation>[
      ...filteredRows,
      ...first,
    ]);
    final bool dbHasMore = remote?.hasMore ?? false;
    if (page == 0) onBundled?.call(localPage.take(_pageSize).toList());

    if (page == 0 && localPage.length < _pageSize && shouldFetchRemote?.call() == true) {
      final configured = await published.stations();
      if (configured.isNotEmpty) {
        localPage = deduplicateStations([
          ...first,
          ...configured.where(filter.matches),
          ...filteredRows,
        ]);
      }
    }
    final bool needOnlineFallback =
        discovery && (remote == null || filteredRows.length < _pageSize);
    if (!needOnlineFallback || shouldFetchRemote?.call() == false) {
      return StationPage(localPage, hasMore: dbHasMore);
    }

    final Map<String, Object?> providers = await published.providers();
    if (shouldFetchRemote?.call() == false) {
      return StationPage(localPage, hasMore: dbHasMore);
    }
    final int offset = page * _pageSize;
    final List<StationPage> others = await Future.wait(<Future<StationPage>>[
      if (providers['radioBrowser'] != false)
        _safe(() => _browser(filter, offset)),
      if (providers['onlineRadios'] != false)
        _safe(() => _online(filter, offset)),
      if (providers['icecast'] != false &&
          (filter.query.isNotEmpty || filter.category.isNotEmpty))
        _safe(() => _icecast(filter, page)),
    ]);
    return StationPage(
      deduplicateStations(<RadioStation>[
        ...localPage,
        for (final StationPage other in others)
          ...other.stations.where(filter.matches),
      ]),
      hasMore: dbHasMore || others.any((StationPage other) => other.hasMore),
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
      (await store.read(bucket))
          .map((StoredDocument row) => RadioStation.fromJson(row.payload))
          .toList();

  Future<void> save(String bucket, RadioStation station) => store.put(
    bucket,
    StoredDocument(station.item.id, station.toJson(), DateTime.now()),
  );

  Future<void> remove(String bucket, RadioStation station) =>
      store.delete(bucket, station.item.id);

  Future<Object?> _fetch(Uri uri) async {
    final String key = 'radio:$uri';
    StoredDocument? cached;
    try {
      cached = await store.get(Buckets.providerCache, key);
    } on Object {
      cached = null;
    }
    if (cached != null &&
        DateTime.now().difference(cached.updatedAt) <
            const Duration(minutes: 8)) {
      return cached.payload['body'];
    }
    try {
      final Object? value = await http.json(uri, limit: 512000);
      try {
        await store.put(
          Buckets.providerCache,
          StoredDocument(key, <String, Object?>{'body': value}, DateTime.now()),
        );
      } on Object {
        // Ignore cache write errors.
      }
      return value;
    } on Exception {
      if (cached != null) return cached.payload['body'];
      rethrow;
    }
  }

  Future<StationPage> _browser(RadioFilter filter, int offset) async {
    final Map<String, String> params = <String, String>{
      'hidebroken': 'true',
      'order': 'votes',
      'reverse': 'true',
      'limit': _pageSize.toString(),
      'offset': offset.toString(),
      if (filter.country.isNotEmpty) 'countrycode': filter.country,
      if (filter.language.isNotEmpty) 'language': filter.language,
      if (filter.category.isNotEmpty) 'tag': filter.category,
    };
    final List<List<Map<String, Object?>>> documents = await Future.wait(
      (filter.query.isEmpty
              ? <String>['name']
              : <String>['name', 'state', 'country', 'tag'])
          .map((String field) async {
            for (final String host in <String>[
              'de1.api.radio-browser.info',
              'all.api.radio-browser.info',
            ]) {
              try {
                return _rows(
                  await _fetch(
                    Uri.https(host, '/json/stations/search', <String, String>{
                      ...params,
                      if (filter.query.isNotEmpty) field: filter.query,
                    }),
                  ),
                );
              } on Exception {
                continue;
              }
            }
            return <Map<String, Object?>>[];
          }),
    );
    return StationPage(
      documents
          .expand((List<Map<String, Object?>> rows) => rows)
          .map(
            (Map<String, Object?> row) => _station(
              row,
              id: 'stationuuid',
              title: 'name',
              streams: <String>['url_resolved', 'url'],
              artwork: 'favicon',
              country: 'countrycode',
              genre: 'tags',
            ),
          )
          .whereType<RadioStation>()
          .toList(),
      hasMore: documents.any(
        (List<Map<String, Object?>> rows) => rows.length >= _pageSize,
      ),
    );
  }

  Future<StationPage> _online(RadioFilter filter, int offset) async {
    final Object? response = await _fetch(
      Uri.https('www.onlineradios.app', '/api/v1/stations', <String, String>{
        'limit': _pageSize.toString(),
        'offset': offset.toString(),
        if (filter.query.isNotEmpty)
          'q': filter.query
        else if (filter.category.isNotEmpty)
          'genre': filter.category.toLowerCase(),
        if (filter.country.isNotEmpty) 'country': filter.country.toLowerCase(),
      }),
    );
    final Map<String, Object?> page = asMap(response);
    final List<RadioStation> stations = _rows(page['stations'])
        .map((Map<String, Object?> row) {
          return _station(
            <String, Object?>{...row, 'id': 'online_${row['id']}'},
            id: 'id',
            title: 'name',
            streams: <String>['stream_url'],
            artwork: 'logo_url',
            country: 'country',
            genre: 'genre',
          );
        })
        .whereType<RadioStation>()
        .toList(growable: false);
    final Object? upcoming = page['next_offset'];
    return StationPage(stations, hasMore: upcoming is int && upcoming > offset);
  }

  Future<StationPage> _icecast(RadioFilter filter, int page) async {
    final String key = '${filter.query}|${filter.category}';
    final String? cursor = _icecastCursors['$key:$page'];
    if (page > 0 && cursor == null) return const StationPage(<RadioStation>[]);
    final Uri url = Uri.https(
      'dir.xiph.org',
      filter.query.isEmpty ? '/genres/${filter.category}' : '/search',
      <String, String>{
        if (filter.query.isNotEmpty) 'q': filter.query,
        'cursor': ?cursor,
      },
    );
    final document = html.parse(await http.text(url, limit: 192000));
    final List<RadioStation> stations = <RadioStation>[];
    for (final card in document.querySelectorAll('.card')) {
      final String title = card.querySelector('.card-title')?.text.trim() ?? '';
      final Uri? stream = parseWebUri(
        card.querySelector('.card-footer a.btn-primary')?.attributes['href'],
      );
      if (stream == null || title.isEmpty) continue;
      stations.add(
        RadioStation(
          AudioItem(
            id: 'ice_${articleId(stream)}',
            title: title,
            publisher: title,
            streams: <Uri>[stream],
            live: true,
          ),
          genre: card
              .querySelectorAll('a[href^="/genres/"]')
              .map((e) => e.text)
              .join(', '),
        ),
      );
    }
    for (final link in document.querySelectorAll('a.page-link')) {
      if (link.text.trim() == 'Next') {
        final String? next = url
            .resolve(link.attributes['href'] ?? '')
            .queryParameters['cursor'];
        if (next != null) _icecastCursors['$key:${page + 1}'] = next;
      }
    }
    return StationPage(
      stations,
      hasMore: _icecastCursors.containsKey('$key:${page + 1}'),
    );
  }

  List<Map<String, Object?>> _rows(Object? value) => value is List<Object?>
      ? value.whereType<Map<String, Object?>>().toList()
      : <Map<String, Object?>>[];

  RadioStation? _station(
    Map<String, Object?> row, {
    required String id,
    required String title,
    required List<String> streams,
    required String artwork,
    required String country,
    required String genre,
  }) {
    final String key = row[id]?.toString() ?? '';
    final String name = (row[title] as String? ?? '').trim();
    final Set<Uri> urls = streams
        .map((String field) => parseWebUri(row[field]))
        .whereType<Uri>()
        .toSet();
    if (name.isEmpty || key.isEmpty || urls.isEmpty) return null;
    return RadioStation(
      AudioItem(
        id: key,
        title: name,
        publisher: name,
        live: true,
        streams: urls.toList(),
        artwork: parseWebUri(row[artwork]),
      ),
      country: (row[country] as String? ?? '').toUpperCase(),
      state: row['state'] as String? ?? '',
      city: row['city'] as String? ?? '',
      genre: row[genre] as String? ?? '',
      language: row['language'] as String? ?? '',
      site: parseWebUri(row['website'] ?? row['homepage']),
    );
  }
}
