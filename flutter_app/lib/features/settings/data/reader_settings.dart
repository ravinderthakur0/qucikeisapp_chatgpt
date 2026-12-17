import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';

class NewsRegion {
  const NewsRegion(this.code, this.label, this.country);

  final String code;
  final String label;
  final String country;

  static Future<List<NewsRegion>> all(AssetBundle assets) async {
    final Object? rows = jsonDecode(await assets.loadString('assets/news/regions.json'));
    if (rows is! List<Object?>) return <NewsRegion>[];
    return rows.whereType<List<Object?>>().where((List<Object?> row) => row.length == 3)
      .map((List<Object?> row) => NewsRegion(row[0]! as String, row[1]! as String, row[2]! as String))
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

  bool get darkReading => _data['darkReading'] == true;
  String? get region => _data['region'] as String?;
  String? get regionLabel => _data['regionLabel'] as String?;
  List<String> get additionalRegions => _strings('additionalRegions').where((String code) => code != region).toList();
  String get research => _data['research'] as String? ?? '';
  bool get automaticWeather => _data['automaticWeather'] == true;
  List<String> get hiddenCategories => _strings('hiddenCategories');
  List<String> get categories => <String>['My Feed', 'Local', ...orderedCategories.where(
    (String item) => !hiddenCategories.contains(item)),
  ];
  List<String> get orderedCategories => <String>{
    ..._strings('categoryOrder').where((String key) => key.startsWith('Local:')
        ? additionalRegions.contains(key.substring(6)) : !<String>{'My Feed', 'Local'}.contains(key)),
    ...CatalogueCategories.baseline.skip(2),
    for (final String code in additionalRegions) 'Local:$code',
  }.toList();
  List<String> get hiddenArticles => _strings('hiddenArticles');
  List<String> get dismissedAnnouncements => _strings('dismissedAnnouncements');
  Future<void> dismissAnnouncement(String id) => _change('dismissedAnnouncements',
    <String>{id, ...dismissedAnnouncements}.take(200).toList());
  bool dailyEnabled(String label) => !_strings('dailyDisabled').contains(label);

  Future<void> setDarkReading(bool value) => _change('darkReading', value);
  Future<void> setResearch(String value) => _change('research', value);
  Future<void> setAutomaticWeather(bool value) => _change('automaticWeather', value);
  Future<void> chooseRegion(NewsRegion? place) async {
    _data['region'] = place?.code;
    await _change('regionLabel', place?.label);
  }

  Future<void> addRegion(String code) =>
      _change('additionalRegions', <String>{...additionalRegions, if (code != region) code}.toList());

  Future<void> removeRegion(String code) =>
      _change('additionalRegions', additionalRegions.where((String value) => value != code).toList());

  Future<void> hideArticle(String id) => _change('hiddenArticles', <String>{...hiddenArticles, id}.toList());

  Future<void> setVisible(String label, bool visible) => _toggle('hiddenCategories', label, visible);
  Future<void> setDaily(String label, bool visible) => _toggle('dailyDisabled', label, visible);

  Future<void> reorder(int from, int to) async {
    final List<String> order = orderedCategories.toList();
    final String source = order.removeAt(from);
    order.insert(to, source);
    await _change('categoryOrder', order);
  }

  List<String> _strings(String key) {
    final Object? items = _data[key];
    return items is List<Object?> ? items.whereType<String>().toList() : <String>[];
  }

  Future<void> _toggle(String key, String label, bool visible) {
    final Set<String> values = _strings(key).toSet();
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
    await store.put(Buckets.preferences, StoredDocument(_id, <String, Object?>{..._data}, DateTime.now()));
  }
}

const List<String> dailySections = <String>[
  'Weather', 'Audio briefing', 'Around you', 'Market snapshot',
  'Holidays and festivals', 'Did You Know', 'Word of the day', 'Daily motivation',
];
