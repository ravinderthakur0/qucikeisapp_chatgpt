import 'package:quickies/core/data/technical_log.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:sqflite/sqflite.dart' show DatabaseException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../news/data/news_sources.dart';
import '../../../core/platform/platform_services.dart';

class NewsRegion {
  const NewsRegion(this.code, this.label, this.country);

  final String code;
  final String label;
  final String country;

  static NewsRegion? detected(
    List<NewsRegion> regions,
    String? country,
    String? area,
  ) {
    String normalize(String value) => value
        .toLowerCase()
        .replaceAll('é', 'e')
        .replaceAll('ū', 'u')
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final raw = normalize(area ?? '');
    final name = switch (country?.toUpperCase()) {
      'AU' =>
        const {
              'act': 'australiancapitalterritory',
              'nsw': 'newsouthwales',
              'nt': 'northernterritory',
              'qld': 'queensland',
              'sa': 'southaustralia',
              'tas': 'tasmania',
              'vic': 'victoria',
              'wa': 'westernaustralia',
            }[raw] ??
            raw,
      'NZ' => raw.replaceFirst(RegExp(r'region$'), ''),
      _ => raw,
    };
    final List<NewsRegion> choices = regions
        .where((NewsRegion place) => place.country == country?.toUpperCase())
        .toList();
    return choices
            .where(
              (NewsRegion place) =>
                  place.code != place.country &&
                  (normalize(place.label) == name ||
                      normalize(place.code.split('-').last) == name ||
                      place.code == 'US-DC' && name == 'districtofcolumbia' ||
                      place.code == 'IN-DL' &&
                          (name == 'newdelhi' ||
                              name == 'nationalcapitalterritoryofdelhi')),
            )
            .firstOrNull ??
        choices
            .where((NewsRegion place) => place.code == place.country)
            .firstOrNull;
  }

  static Future<List<NewsRegion>> all(AssetBundle assets) async {
    final Object? rows = jsonDecode(
      await assets.loadString('assets/news/regions.json'),
    );
    if (rows is! List<Object?>) return <NewsRegion>[];
    return rows
        .whereType<List<Object?>>()
        .where((List<Object?> row) => row.length == 3)
        .map(
          (List<Object?> row) => NewsRegion(
            row[0]! as String,
            row[1]! as String,
            row[2]! as String,
          ),
        )
        .toList(growable: false);
  }
}

class ReaderSettings extends ChangeNotifier {
  ReaderSettings(this.store);

  final DocumentStore store;
  final Map<String, Object?> _data = <String, Object?>{};
  static const String _id = 'reader';

  Future<void> load({bool newsOnly = false}) async {
    final StoredDocument? saved = await store.get(Buckets.preferences, _id);
    if (saved != null) {
      _data.addAll(newsOnly ? saved.payload : await _unpack(saved.payload));
    }
    notifyListeners();
  }

  // Keep the persisted references intact until the complete restore succeeds.
  // Serialize with saves so no concurrent change can be lost.
  Future<void>? audioReady;
  bool _restoringAudio = false;
  bool get audioPending => audioChoices['parts'] is int || audioChoices['compressed'] is String;
  void publishAudioRecovery() => notifyListeners();
  Future<void> restoreAudio() {
    if (_restoringAudio) return audioReady!;
    _restoringAudio = true;
    final work = _restoreAudio().whenComplete(() => _restoringAudio = false);
    audioReady = work;
    return work;
  }

  // Decode outside the settings writer. A slow part read must never queue
  // Refresh Feed behind the entire audio catalogue. Merge only unchanged refs.
  Future<void> _restoreAudio() async {
    final snapshot = {..._data};
    if (snapshot['audioChoices'] == null && snapshot['previousSetup'] == null) return;
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final restored = await _unpack(snapshot).timeout(const Duration(seconds: 35));
        for (final key in ['audioChoices', 'previousSetup']) {
          if (snapshot.containsKey(key) && identical(_data[key], snapshot[key])) {
            _data[key] = restored[key];
          }
        }
        return;
      } on Object catch (error, stack) {
        tech.event(Op.catalogue, source: Origin.cache, error: error, stack: stack, attempt: attempt);
        if (attempt == 1 && (error is DatabaseException || error is TimeoutException)) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        } else {
          return;
        }
      }
    }
  }

  T? _value<T>(String key) {
    final value = _data[key];
    return value is T ? value : null;
  }

  bool get setupComplete => _data['rssSetup'] == true;
  DateTime? get feedPreparedAt => switch (_data['rssPreparedAt']) {
    final int millis
        when millis > 0 && millis <= DateTime.now().millisecondsSinceEpoch =>
      DateTime.fromMillisecondsSinceEpoch(millis),
    _ => null,
  };
  bool get needsPreparation =>
      setupComplete &&
      (_data['rssPreparing'] == true || _data['rssAvailable'] is! List);
  bool get enteredDuringPreparation => _data['rssEarlyEntered'] == true;
  Future<void> enterDuringPreparation() async {
    if (needsPreparation) await _change('rssEarlyEntered', true);
  }

  List<String>? _supported, _pendingSupported;
  bool get allInterests =>
      _data['rssSelectAll'] == true ||
      _data['rssSelectAll'] == null &&
          _strings('rssInterests').length == rssInterests.length;

  void updateCatalogue(String code, List<Map<String, Object?>> rows) {
    if (!setupComplete || country != code) return;
    final next = NewsSources.supported(
      importsFor(code),
      NewsSelection(
        country: code,
        region: region,
        province: regionLabel,
        cities: cities,
        scoped: true,
      ),
    );
    if (needsPreparation || manualRefreshId != null) {
      _pendingSupported = next;
      return;
    }
    final before = categories;
    _supported = next;
    if (!listEquals(before, categories)) notifyListeners();
  }

  List<String> get visibleCategories => categories;

  Future<void> _writes = Future<void>.value();

  Future<void> _serialize(Future<void> Function() work) {
    final result = _writes.then((_) => tech.run(Op.settingsSave, work));
    _writes = result.onError<Object>((_, _) {});
    return result;
  }

  // Android may reject a large SQLite row when setup also holds a rollback copy.
  final _compressed = Expando<Map<String, Object?>>();
  static const _parts = 'audio-selection-parts';
  static const _width = 384 * 1024;
  static String _encode(Map<String, Object?> value) =>
      base64Encode(gzip.encode(utf8.encode(jsonEncode(value))));
  static Map<String, Object?> _decode(String text) =>
      asMap(jsonDecode(utf8.decode(gzip.decode(base64Decode(text)))));
  static Future<String> _compress(Map<String, Object?> audio) =>
      Isolate.run(() => _encode(audio));
  static Future<Map<String, Object?>> _decompress(String text) =>
      Isolate.run(() => _decode(text));

  // Write immutable parts before switching the pointer in reader preferences.
  Future<Map<String, Object?>> _pack(Map<String, Object?> data) async {
    final result = {...data};
    final audio = data['audioChoices'];
    if (audio is Map<String, Object?> &&
        audio['imports'] is List &&
        (audio['imports']! as List).length > 100) {
      var ref = _compressed[audio];
      if (ref == null) {
        final text = (audio['imports']! as List).length > 1500
            ? await _compress(audio)
            : _encode(audio);
        if (text.length <= _width) {
          ref = {'compressed': text};
        } else {
          final rev = audio['revision'] as int;
          final count = (text.length / _width).ceil();
          for (var i = 0; i < count; i++) {
            await store.put(
              _parts,
              StoredDocument('$rev/$i', {
                'part': text.substring(
                  i * _width,
                  ((i + 1) * _width).clamp(0, text.length),
                ),
              }, DateTime.now()),
            );
          }
          ref = {'parts': count, 'revision': rev};
        }
        _compressed[audio] = ref;
      }
      result['audioChoices'] = ref;
    }
    if (data['previousSetup'] case final Map<String, Object?> previous) {
      result['previousSetup'] = await _pack(previous);
    }
    return result;
  }

  Future<Map<String, Object?>> _unpack(Map<String, Object?> data) async {
    final result = {...data};
    final ref = asMap(data['audioChoices']);
    final text = ref['compressed'];
    Map<String, Object?>? audio;
    if (text is String) {
      audio = text.length > 32768 ? await _decompress(text) : _decode(text);
    } else if (ref['parts'] case final int count) {
      final rev = ref['revision'] as int;
      final buffer = StringBuffer();
      for (var i = 0; i < count; i++) {
        final row = await store.get(_parts, '$rev/$i').timeout(const Duration(seconds: 5));
        buffer.write(row!.payload['part'] as String);
      }
      audio = await _decompress(buffer.toString());
    }
    if (audio != null) {
      _compressed[audio] = ref;
      result['audioChoices'] = audio;
    }
    if (data['previousSetup'] case final Map<String, Object?> previous) {
      result['previousSetup'] = await _unpack(previous);
    }
    return result;
  }

  Iterable<Map<String, Object?>> _snapshots(Map<String, Object?> data) sync* {
    if (data['audioChoices'] case final Map<String, Object?> audio) yield audio;
    if (data['previousSetup'] case final Map<String, Object?> previous) {
      yield* _snapshots(previous);
    }
  }

  Future<void> _discardOldParts(Map<String, Object?> next) async {
    final retained = _snapshots(next).map((row) => row['revision']).toSet();
    for (final old in _snapshots(_data)) {
      final ref = _compressed[old];
      if (ref == null || retained.contains(old['revision'])) continue;
      if (ref['parts'] case final int count) {
        final rev = ref['revision'];
        for (var i = 0; i < count; i++) {
          await store.delete(_parts, '$rev/$i');
        }
      }
    }
  }

  Future<void> _persist(Map<String, Object?> next) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await store.put(
          Buckets.preferences,
          StoredDocument(_id, await _pack(next), DateTime.now()),
        );
        try {
          await _discardOldParts(next);
        } on Object catch (e) {
          tech.event(Op.databaseWrite, error: e);
        }
        return;
      } on DatabaseException catch (error, stack) {
        tech.event(
          Op.settingsSave,
          error: error,
          stack: stack,
          attempt: attempt,
        );
        if (attempt >= 3 ||
            !RegExp(
              'busy|locked',
              caseSensitive: false,
            ).hasMatch(error.toString())) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 150 * attempt));
      }
    }
  }

  Future<void> finishPreparation(Iterable<String> available, {int? revision}) =>
      _serialize(() async {
        if (revision != null && revision != rssRevision) return;
        final next = <String, Object?>{
          ..._data,
          'rssPreparing': false,
          'previousSetup': null,
          'rssEarlyEntered': false,
          'manualRefreshId': null,
          'rssPreparedAt': DateTime.now().millisecondsSinceEpoch,
          'rssAvailable': available.toList(),
        };
        await _persist(next);
        _supported = _pendingSupported ?? _supported;
        _pendingSupported = null;
        _data.addAll(next);
        notifyListeners();
      });

  int? get manualRefreshId => _value<int>('manualRefreshId');

  Future<void> stopManualRefresh(int id) => _serialize(() async {
    if (manualRefreshId != id) return;
    await _persist({..._data, 'manualRefreshId': null});
    _data['manualRefreshId'] = null;
    notifyListeners();
  });

  Future<void> beginManualRefresh() async {
    if (manualRefreshId == null) {
      await _change('manualRefreshId', -DateTime.now().microsecondsSinceEpoch);
    }
  }

  Map<String, Object?> sourcesFor(String code) =>
      asMap(asMap(_data['newsChoices'])[code]);
  bool get needsSourceReview =>
      setupComplete && _data['sourceSelectionVersion'] != 2;
  Set<String> chosenFor(String code) => {
    for (final row in importsFor(code))
      if (row['url'] case final String url) url,
  };
  List<Map<String, Object?>> importsFor(String code) =>
      switch (sourcesFor(code)['imports']) {
        final List list =>
          list
              .whereType<Map<String, Object?>>()
              .where((row) => row['custom'] == true || row['pack'] is String)
              .toList(),
        _ => [],
      };

  Map<String, Object?> get audioChoices => asMap(_data['audioChoices']);
  static const _termsVersion = 1;
  bool get sourceTermsAccepted => _data['sourceTermsVersion'] == _termsVersion;
  Future<void> acceptSourceTerms() => _change('sourceTermsVersion', _termsVersion);

  // Commit only against the snapshot we read. A Settings save always wins.
  Future<bool> reconcileDirectory(int revision, Object? audioRevision,
      List<Map<String, Object?>>? feeds, List<Map<String, Object?>>? audio) async {
    var saved = false;
    await _serialize(() async {
      if (revision != rssRevision || audioRevision != audioChoices['revision'] ||
          needsPreparation || manualRefreshId != null || !setupComplete) {
        return;
      }
      final next = <String, Object?>{
        ..._data,
        if (feeds != null) ...{
          'newsChoices': {...asMap(_data['newsChoices']), country: {
            ...sourcesFor(country), 'imports': feeds,
            'urls': feeds.map((r) => r['url']).toList(),
          }},
          'rssRevision': revision + 1,
        },
        if (audio != null) 'audioChoices': {
          ...audioChoices, 'imports': audio,
          'revision': DateTime.now().microsecondsSinceEpoch,
        },
      };
      await _persist(next);
      _data.addAll(next);
      if (feeds != null) updateCatalogue(country, feeds);
      notifyListeners();
      saved = true;
    });
    return saved;
  }

  Future<void> saveAudio(Map<String, Object?> value) =>
      _change('audioChoices', value);

  List<String> get cities => _strings('rssCities');
  List<String> get audioCities {
    final selected = cities;
    final fallback = city;
    return selected.isEmpty && fallback != null ? [fallback] : selected;
  }
  int get rssRevision => _value<int>('rssRevision') ?? 0;
  Future<void> saveSetup(
    NewsRegion place,
    List<String> interests,
    List<String> cities,
    LocationReading? location, {
    bool selectAll = false,
    Map<String, Object?>? sources,
    Map<String, Object?>? audio,
  }) => _serialize(() async {
    final locationRegion = location?.region?.trim().toLowerCase();
    final inSelectedRegion =
        location?.country == place.country &&
        (locationRegion == place.label.toLowerCase() ||
            locationRegion == place.code.split('-').last.toLowerCase());
    final detected = inSelectedRegion && (cities.isEmpty ||
        cities.first.toLowerCase() == location?.city?.toLowerCase()) ? location : null;
    final next = <String, Object?>{
      ..._data,
      if (setupComplete)
        'previousSetup':
            _data['previousSetup'] ??
            {
              for (final key in const [
                'sourceSelectionVersion',
                'audioChoices',
                'newsChoices',
                'country',
                'region',
                'regionLabel',
                'city',
                'rssInterests',
                'rssSelectAll',
                'rssCities',
                'rssAvailable',
                'rssPreparedAt',
                'rssPreparing',
                'manualLocation',
                'locationLatitude',
                'locationLongitude',
                'locationArea',
                'locationCountry',
                'weatherCity',
                'automaticWeather',
              ])
                key: _data[key],
            },
      if (sources != null)
        'newsChoices': {...asMap(_data['newsChoices']), place.country: sources},
      'audioChoices': ?audio,
      if (sources != null) 'sourceSelectionVersion': 2,
      'rssSetup': true,
      'rssPreparing': true,
      'rssEarlyEntered': false,
      'manualRefreshId': null,
      'rssAvailable': null,
      'rssRevision': rssRevision + 1,
      'country': place.country,
      'region': place.code,
      'regionLabel': place.label,
      'rssInterests': interests,
      'rssSelectAll': selectAll,
      'rssCities': cities,
      'manualLocation': true,
      'city': cities.firstOrNull,
      if (detected == null && (country != place.country || region != place.code ||
          city != cities.firstOrNull || savedLocation?.country != place.country)) ...{
        'locationLatitude': null, 'locationLongitude': null, 'locationArea': null,
        'locationCountry': null, 'weatherCity': null, 'automaticWeather': false,
      },
      if (detected != null) ...{
        'locationLatitude': detected.latitude,
        'locationLongitude': detected.longitude,
        'locationArea': detected.region,
        'locationCountry': detected.country,
        'weatherCity': detected.city,
        'automaticWeather': true,
      },
    };
    await _persist(next);
    _supported = _pendingSupported = null;
    _data.addAll(next);
    notifyListeners();
  });

  bool get canRestoreSetup => _data['previousSetup'] is Map<String, Object?>;

  Future<void> restoreSetup() => _serialize(() async {
    final previous = _data['previousSetup'];
    if (previous is! Map<String, Object?>) return;
    final next = {
      ..._data,
      ...previous,
      'previousSetup': null,
      'rssRevision': rssRevision + 1,
    };
    await _persist(next);
    _supported = _pendingSupported = null;
    _data.addAll(next);
    notifyListeners();
  });

  bool get darkReading => _data['darkReading'] == true;
  String? get region => _value<String>('region');
  String? get regionLabel => _value<String>('regionLabel');
  String get country =>
      _value<String>('country') ??
      switch (region) {
        'US' => 'US',
        'IN' => 'IN',
        final String code
            when code.startsWith('US-') || code.startsWith('IN-') =>
          code.substring(0, 2),
        _ => 'CA',
      };
  String? get city => _value<String>('city');
  LocationReading? get savedLocation {
    final latitude = _data['locationLatitude'];
    final longitude = _data['locationLongitude'];
    if (latitude is! num || longitude is! num) return null;
    if (setupComplete && _data['locationCountry'] != null &&
        _data['locationCountry'] != country) {
      return null;
    }
    return LocationReading(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      country: _value<String>('locationCountry') ?? country,
      region: _value<String>('locationArea') ?? regionLabel,
      city: setupComplete ? _value<String>('weatherCity') : city,
    );
  }

  bool get usesManualLocation =>
      _value<bool>('manualLocation') ?? region != null;
  bool get attemptedLocation => _data['locationAttempted'] == true;
  bool get locationFresh => switch (_data['locationChecked']) {
    final int value
        when value > 0 && value <= DateTime.now().millisecondsSinceEpoch =>
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(value)) <
          const Duration(days: 1),
    _ => false,
  };
  List<String> get additionalRegions => setupComplete
      ? []
      : _strings('additionalRegions')
            .where((String code) => code != region)
            .toList();
  bool get automaticWeather =>
      setupComplete ? savedLocation != null : _data['automaticWeather'] == true;
  List<String> get hiddenCategories =>
      _strings('hiddenCategories').map(_categoryKey).toList();
  String _categoryKey(String key) => key == 'National'
      ? switch (country) {
          'IN' => 'India',
          'US' => 'US',
          _ => 'Canada',
        }
      : key;
  List<String> get _selected =>
      _strings('rssInterests').where(rssInterests.contains).toSet().toList();
  List<String> get selectedInterests => _selected;
  List<String> get categories => setupComplete
      ? [
          'My Feed',
          ...(_supported == null
              ? _selected
              : allInterests
              ? _supported!
              : _selected.where(_supported!.contains)),
        ]
      : <String>[
          'My Feed',
          'Local',
          ...orderedCategories.where(
            (String item) => !hiddenCategories.contains(item),
          ),
        ];
  List<String> get orderedCategories => <String>{
    ..._strings('categoryOrder')
        .map(_categoryKey)
        .where(
          (String key) => key.startsWith('Local:')
              ? additionalRegions.contains(key.substring(6))
              : CatalogueCategories.baseline.skip(2).contains(key),
        ),
    ...CatalogueCategories.baseline
        .skip(2)
        .where((name) => name != 'India' || country == 'IN'),
    for (final String code in additionalRegions) 'Local:$code',
  }.toList();
  List<String> get hiddenArticles => _strings('hiddenArticles');
  List<String> get dismissedAnnouncements => _strings('dismissedAnnouncements');
  Future<void> dismissAnnouncement(String id) => _change(
    'dismissedAnnouncements',
    <String>{id, ...dismissedAnnouncements}.take(200).toList(),
  );
  bool dailyEnabled(String label) => !_strings('dailyDisabled').contains(label);

  Future<void> setDarkReading(bool value) => _change('darkReading', value);
  Future<void> setAutomaticWeather(bool value) =>
      _change('automaticWeather', value);
  Future<void> chooseRegion(
    NewsRegion? place, {
    bool automatic = false,
    String? city,
    LocationReading? location,
  }) => _serialize(() async {
    final next = {..._data};
    next['locationLatitude'] = location?.latitude;
    next['locationLongitude'] = location?.longitude;
    next['locationArea'] = location?.region;
    next['locationCountry'] = location?.country;
    if (setupComplete) {
      next['weatherCity'] = location?.city ?? city;
    } else {
      next['region'] = place?.code;
      next['country'] = place?.country;
      next['city'] = location?.city ?? city;
      next['manualLocation'] = !automatic && place != null;
      next['locationChecked'] = automatic && location != null
          ? DateTime.now().millisecondsSinceEpoch
          : null;
      next['regionLabel'] = place?.label;
    }
    await _persist(next);
    _data.addAll(next);
    notifyListeners();
  });

  Future<void> markLocationAttempted() => _change('locationAttempted', true);

  Future<void> addRegion(String code) => _change(
    'additionalRegions',
    <String>{...additionalRegions, if (code != region) code}.toList(),
  );

  Future<void> removeRegion(String code) => _change(
    'additionalRegions',
    additionalRegions.where((String value) => value != code).toList(),
  );

  Future<void> hideArticle(String id) =>
      _change('hiddenArticles', <String>{...hiddenArticles, id}.toList());

  Future<void> setVisible(String label, bool visible) =>
      _toggle('hiddenCategories', label, visible);
  Future<void> setDaily(String label, bool visible) =>
      _toggle('dailyDisabled', label, visible);

  Future<void> reorder(int from, int to) async {
    final List<String> order = orderedCategories.toList();
    final String source = order.removeAt(from);
    order.insert(to, source);
    await _change('categoryOrder', order);
  }

  List<String> _strings(String key) {
    final Object? items = _data[key];
    return items is List<Object?>
        ? items.whereType<String>().toList()
        : <String>[];
  }

  Future<void> _toggle(String key, String label, bool visible) {
    final Set<String> values =
        (key == 'hiddenCategories' ? hiddenCategories : _strings(key)).toSet();
    if (visible) {
      values.remove(label);
    } else {
      values.add(label);
    }
    return _change(key, values.toList());
  }

  Future<void> _change(String key, Object? value) => _serialize(() async {
    await _persist({..._data, key: value});
    _data[key] = value;
    notifyListeners();
  });
}

const List<String> dailySections = <String>[
  'Weather',
  'Audio briefing',
  'Around you',
  'Holidays and festivals',
  'Daily motivation',
];
