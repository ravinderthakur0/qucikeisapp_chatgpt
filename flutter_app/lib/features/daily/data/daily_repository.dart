import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';

class DailyEditorial {
  const DailyEditorial(this.fact, this.word, this.meaning, this.motivation);

  final String fact;
  final String word;
  final String meaning;
  final String motivation;
}

class DailyForecast {
  const DailyForecast({
    required this.label, required this.temperature, required this.condition,
    required this.hourly, this.regional = false, this.sunrise, this.sunset,
    this.high, this.low, this.alerts = const <String>[], this.predicted = false,
  });

  final String label;
  final double temperature;
  final String condition;
  final List<WeatherHour> hourly;
  final bool regional;
  final DateTime? sunrise;
  final DateTime? sunset;
  final double? high;
  final double? low;
  final List<String> alerts;
  final bool predicted;
}

class WeatherHour {
  const WeatherHour(this.time, this.temperature, this.condition, this.precipitation);

  final DateTime time;
  final double temperature;
  final String condition;
  final int? precipitation;
}

class DailyRepository {
  DailyRepository(this.http, this.store, this.assets);

  final BoundedHttp http;
  final DocumentStore store;
  final AssetBundle assets;
  Future<List<Map<String, Object?>>>? _facts;
  Future<List<Map<String, Object?>>>? _words;
  Future<Object?>? _daily;

  Future<DailyEditorial> read(DateTime date) async {
    final String key = '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final List<Map<String, Object?>> facts = await (_facts ??= _rows('daily_facts.json'));
    final List<Map<String, Object?>> words = await (_words ??= _rows('daily_words.json'));
    final Map<String, Object?> motivation = asMap(asMap(await (_daily ??= _asset('daily.json')))[key]);
    final Map<String, Object?> fact = facts.firstWhere((Map<String, Object?> item) => item['date'] == key,
      orElse: () => <String, Object?>{});
    final Map<String, Object?> word = words.firstWhere((Map<String, Object?> item) => item['date'] == key,
      orElse: () => <String, Object?>{});
    return DailyEditorial(_text(fact['fact']), _text(word['word']), _text(word['meaning']), _text(motivation['motivation']));
  }

  Future<Object?> _asset(String file) async => jsonDecode(await assets.loadString('assets/daily/$file'));

  Future<List<Map<String, Object?>>> _rows(String file) async => _objects(await _asset(file));

  Future<DailyForecast?> weather(LocationReading point) async {
    switch ((point.country ?? '').toUpperCase()) {
      case 'CA':
        return _canada(point);
      case 'US':
        return _unitedStates(point);
      default:
        return null;
    }
  }

  Future<DailyForecast?> _canada(LocationReading point) async {
    final Object? catalogue = await _asset('weather-geomet-sites.json');
    if (catalogue is! List<Object?>) return null;
    final String? city = point.city?.toLowerCase();
    final List<List<Object?>> entries = catalogue.whereType<List<Object?>>().where((List<Object?> row) => row.length >= 5).toList();
    entries.sort((List<Object?> a, List<Object?> b) => _distance(point, a).compareTo(_distance(point, b)));
    final List<Object?>? closest = entries.firstOrNull;
    if (closest == null || _distance(point, closest) > 3) return null;
    final List<Object?>? exact = entries.where((List<Object?> row) =>
      _text(row[0]).toLowerCase() == city && _distance(point, row) < .6).firstOrNull;
    final String station = (exact ?? closest)[4]! as String;
    final Object? response = await _cached('ca:$station', Uri.https('api.weather.gc.ca',
      '/collections/citypageweather-realtime/items/$station'), const Duration(minutes: 12));
    final Map<String, Object?> fields = asMap(asMap(response)['properties']);
    final Map<String, Object?> observation = asMap(fields['currentConditions']);
    final DateTime now = DateTime.now();
    final DateTime? updated = _time(_english(observation['timestamp']));
    final bool fresh = updated != null && now.difference(updated).inMinutes <= 120 && !updated.isAfter(now);
    final List<WeatherHour> hourly = <WeatherHour>[];
    for (final Map<String, Object?> row in _objects(asMap(fields['hourlyForecastGroup'])['hourlyForecasts'])) {
      final DateTime? time = _time(row['timestamp']);
      final double? temperature = _canadianMeasure(row['temperature']);
      if (time != null && temperature != null) {
        hourly.add(WeatherHour(time, temperature, _english(row['condition']), _canadianMeasure(row['lop'])?.round()));
      }
    }
    final WeatherHour? current = hourly.where((WeatherHour hour) =>
        !hour.time.isAfter(now) && now.difference(hour.time) < const Duration(hours: 1)).firstOrNull;
    final double? temperature = (fresh ? _canadianMeasure(observation['temperature']) : null) ?? current?.temperature;
    if (temperature == null) return null;
    final List<WeatherHour> future = hourly.where((WeatherHour hour) => hour.time.isAfter(now)).take(4).toList();
    final String observed = fresh ? _english(observation['condition']) : '';
    final String predicted = current?.condition ?? future.firstOrNull?.condition ?? '';
    final Map<String, Object?> solar = asMap(fields['riseSet']);
    final List<double> daily = _dailyTemperatures(hourly, now);
    return DailyForecast(
      label: exact != null ? <String?>[point.city, point.region].whereType<String>().join(', ') : point.region ?? 'Canada',
      temperature: temperature, regional: exact == null, predicted: observed.isEmpty,
      condition: observed.isNotEmpty ? observed : predicted, hourly: future,
      sunrise: _time(_english(solar['sunrise'])), sunset: _time(_english(solar['sunset'])),
      high: daily.isEmpty ? null : daily.reduce(math.max), low: daily.isEmpty ? null : daily.reduce(math.min),
      alerts: _objects(fields['warnings']).where((Map<String, Object?> row) =>
        _time(_english(row['expiryTime']))?.isAfter(now) == true)
          .map((Map<String, Object?> row) => _english(row['description'])).where((String text) => text.isNotEmpty).toList(),
    );
  }

  Future<DailyForecast?> _unitedStates(LocationReading point) async {
    final String location = '${point.latitude.toStringAsFixed(2)},${point.longitude.toStringAsFixed(2)}';
    final Map<String, Object?> grid = asMap(asMap(await _cached('us-grid:$location',
      Uri.https('api.weather.gov', '/points/$location'), const Duration(days: 1)))['properties']);
    final Object? link = grid['forecastHourly'];
    final Uri? uri = link is String ? Uri.tryParse(link) : null;
    if (uri == null || uri.host != 'api.weather.gov' || uri.scheme != 'https') return null;
    final Map<String, Object?> forecast = asMap(asMap(await _cached('us-hour:$location',
      uri, const Duration(minutes: 18)))['properties']);
    final DateTime now = DateTime.now();
    final List<WeatherHour> rows = <WeatherHour>[];
    WeatherHour? current;
    for (final Map<String, Object?> row in _objects(forecast['periods'])) {
      final DateTime? start = _time(row['startTime']);
      final DateTime? end = _time(row['endTime']);
      final double? temperature = _number(row['temperature']);
      if (start == null || temperature == null) continue;
      final double degrees = row['temperatureUnit'] == 'F' ? (temperature - 32) * 5 / 9 : temperature;
      final WeatherHour hour = WeatherHour(start, degrees, _text(row['shortForecast']),
        _number(asMap(row['probabilityOfPrecipitation'])['value'])?.round());
      if (!start.isAfter(now) && end?.isAfter(now) == true) current = hour;
      if (start.isAfter(now)) rows.add(hour);
    }
    if (current == null) return null;
    final List<double> daily = _dailyTemperatures(<WeatherHour>[current, ...rows], now);
    return DailyForecast(
      label: <String?>[point.city, point.region].whereType<String>().join(', ').ifEmpty('United States'),
      temperature: current.temperature, condition: current.condition, predicted: true,
      regional: point.city == null, hourly: rows.take(4).toList(),
      high: daily.isEmpty ? null : daily.reduce(math.max), low: daily.isEmpty ? null : daily.reduce(math.min),
    );
  }

  Future<Object?> _cached(String key, Uri uri, Duration ttl) async {
    final StoredDocument? previous = await store.get(Buckets.weather, key);
    final DateTime now = DateTime.now();
    if (previous != null && now.difference(previous.updatedAt) < ttl) return previous.payload['value'];
    try {
      final Object? value = await http.json(uri, limit: 750000);
      await store.put(Buckets.weather, StoredDocument(key, <String, Object?>{'value':value}, now));
      return value;
    } on Exception {
      if (previous != null && now.difference(previous.updatedAt) < const Duration(hours: 2)) {
        return previous.payload['value'];
      }
      return null;
    }
  }

  double _distance(LocationReading point, List<Object?> row) {
    final double dy = (row[2]! as num).toDouble() - point.latitude;
    final double dx = ((row[3]! as num).toDouble() - point.longitude) * math.cos(point.latitude * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }

  List<double> _dailyTemperatures(List<WeatherHour> rows, DateTime now) => rows
      .where((WeatherHour row) => row.time.toLocal().year == now.year && row.time.toLocal().month == now.month &&
        row.time.toLocal().day == now.day).map((WeatherHour row) => row.temperature).toList();

  List<Map<String, Object?>> _objects(Object? value) =>
      value is List<Object?> ? value.whereType<Map<String, Object?>>().toList() : <Map<String, Object?>>[];

  String _text(Object? text) => text is String ? text : '';
  String _english(Object? value) => _text(asMap(value)['en']);
  double? _number(Object? value) => value is num ? value.toDouble() : null;
  double? _canadianMeasure(Object? value) => _number(asMap(asMap(value)['value'])['en']);
  DateTime? _time(Object? value) => value is String ? DateTime.tryParse(value) : null;
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
