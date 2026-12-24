import 'dart:convert';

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

  Future<void> load() async {
    final StoredDocument? saved = await store.get(Buckets.preferences, _id);
    if (saved != null) _data.addAll(saved.payload);
    notifyListeners();
  }

  T? _value<T>(String key) {
    final value = _data[key];
    return value is T ? value : null;
  }

  bool get setupComplete => _data['rssSetup'] == true;
  DateTime? get feedPreparedAt => switch (_data['rssPreparedAt']) {
    final int millis when millis > 0 && millis <= DateTime.now().millisecondsSinceEpoch =>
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
  bool get allInterests => _data['rssSelectAll'] == true ||
      _data['rssSelectAll'] == null && _strings('rssInterests').length == rssInterests.length;

  void updateCatalogue(String code, List<Map<String, Object?>> rows) {
    if (!setupComplete || country != code) return;
    final next = NewsSources.supported(rows, NewsSelection(
      country: code, region: region, province: regionLabel, cities: cities, scoped: true,
    ));
    if (needsPreparation || manualRefreshId != null) {
      _pendingSupported = next;
      return;
    }
    final before = categories;
    _supported = next;
    if (!listEquals(before, categories)) notifyListeners();
  }

  List<String> get visibleCategories => categories;

  Future<void> finishPreparation(Iterable<String> available) async {
    final next = <String, Object?>{
      ..._data,
      'rssPreparing': false,
      'rssEarlyEntered': false,
      'manualRefreshId': null,
      'rssPreparedAt': DateTime.now().millisecondsSinceEpoch,
      'rssAvailable': available.toList(),
    };
    await store.put(Buckets.preferences, StoredDocument(_id, next, DateTime.now()));
    _supported = _pendingSupported ?? _supported;
    _pendingSupported = null;
    _data.addAll(next);
    notifyListeners();
  }

  int? get manualRefreshId => _value<int>('manualRefreshId');

  Future<void> beginManualRefresh() async {
    if (manualRefreshId == null) {
      await _change('manualRefreshId', -DateTime.now().microsecondsSinceEpoch);
    }
  }

  List<String> get cities => _strings('rssCities');
  int get rssRevision => _value<int>('rssRevision') ?? 0;
  Future<void> saveSetup(
    NewsRegion place,
    List<String> interests,
    List<String> cities,
    LocationReading? location, {
    bool selectAll = false,
  }) async {
    final locationRegion = location?.region?.trim().toLowerCase();
    final inSelectedRegion = location?.country == place.country &&
        (locationRegion == place.label.toLowerCase() ||
            locationRegion == place.code.split('-').last.toLowerCase());
    if (!inSelectedRegion) location = null;
    final next = <String, Object?>{
      ..._data,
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
      if (location != null) ...{
        'locationLatitude': location.latitude,
        'locationLongitude': location.longitude,
        'locationArea': location.region,
        'locationCountry': location.country,
        'weatherCity': location.city,
        'automaticWeather': true,
      },
    };
    await store.put(
      Buckets.preferences,
      StoredDocument(_id, next, DateTime.now()),
    );
    _supported = _pendingSupported = null;
    _data.addAll(next);
    notifyListeners();
  }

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
    final int value when value > 0 && value <= DateTime.now().millisecondsSinceEpoch =>
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(value)) <
          const Duration(days: 1),
    _ => false,
  };
  List<String> get additionalRegions => setupComplete
      ? []
      : _strings('additionalRegions')
            .where((String code) => code != region)
            .toList();
  String get research => _value<String>('research') ?? '';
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
  List<String> get _selected => _strings('rssInterests').where(rssInterests.contains).toSet().toList();
  List<String> get categories => setupComplete
      ? ['My Feed', ...(_supported == null
          ? _selected
          : allInterests ? _supported! : _selected.where(_supported!.contains))]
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
  Future<void> setResearch(String value) => _change('research', value);
  Future<void> setAutomaticWeather(bool value) =>
      _change('automaticWeather', value);
  Future<void> chooseRegion(
    NewsRegion? place, {
    bool automatic = false,
    String? city,
    LocationReading? location,
  }) async {
    _data['locationLatitude'] = location?.latitude;
    _data['locationLongitude'] = location?.longitude;
    _data['locationArea'] = location?.region;
    _data['locationCountry'] = location?.country;
    if (setupComplete) {
      await _change('weatherCity', location?.city ?? city);
      return;
    }
    _data['region'] = place?.code;
    _data['country'] = place?.country;
    _data['city'] = location?.city ?? city;
    _data['manualLocation'] = !automatic && place != null;
    _data['locationChecked'] = automatic && location != null
        ? DateTime.now().millisecondsSinceEpoch
        : null;
    await _change('regionLabel', place?.label);
  }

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

  Future<void> _change(String key, Object? value) async {
    _data[key] = value;
    notifyListeners();
    await store.put(
      Buckets.preferences,
      StoredDocument(_id, <String, Object?>{..._data}, DateTime.now()),
    );
  }
}

const List<String> dailySections = <String>[
  'Weather',
  'Audio briefing',
  'Around you',
  'Holidays and festivals',
  'Daily motivation',
];
