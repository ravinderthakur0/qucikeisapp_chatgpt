import 'package:quickies/core/data/technical_log.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:geocoding/geocoding.dart' as geocoding;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';

part 'weather_details.dart';

class DailyEditorial {
  const DailyEditorial(this.motivation);
  final String motivation;
}

typedef WeatherDay = ({String day, String condition, int? high, int? low});

List<WeatherDay> forecastDays(List<WeatherHour> hours, Duration offset) {
  final groups = <DateTime, List<WeatherHour>>{};
  for (final hour in hours) {
    final date = hour.time.toUtc().add(offset);
    groups
        .putIfAbsent(DateTime.utc(date.year, date.month, date.day), () => [])
        .add(hour);
  }
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return groups.entries.take(7).map((entry) {
    final sorted = entry.value.map((h) => h.temperature.round()).toList()
      ..sort();
    return (
      day: labels[entry.key.weekday - 1],
      condition: entry.value[entry.value.length ~/ 2].condition,
      high: sorted.last,
      low: sorted.first,
    );
  }).toList();
}

class DailyForecast {
  const DailyForecast({
    required this.label,
    required this.temperature,
    required this.condition,
    required this.hourly,
    this.week = const [],
    this.regional = false,
    this.sunrise,
    this.sunset,
    this.high,
    this.low,
    this.feelsLike,
    this.isDaytime,
    this.alerts = const <String>[],
    this.expiry = const {},
    this.predicted = false,
    this.attribution,
    this.readings = const WeatherReadings(),
  });

  final String label;
  final double temperature;
  final String condition;
  final List<WeatherHour> hourly;
  final List<WeatherDay> week;
  final bool regional;
  final DateTime? sunrise;
  final DateTime? sunset;
  final double? high;
  final double? low;
  final double? feelsLike;
  final bool? isDaytime;
  final List<String> alerts;
  final Map<String, DateTime> expiry;
  final bool predicted;
  final String? attribution;
  final WeatherReadings readings;
}

class WeatherHour {
  const WeatherHour(
    this.time,
    this.temperature,
    this.condition,
    this.precipitation, {
    this.isDaytime,
  });

  final DateTime time;
  final double temperature;
  final String condition;
  final int? precipitation;
  final bool? isDaytime;
}

class DailyRepository {
  DailyRepository(this.http, this.store, this.assets);

  final BoundedHttp http;
  final DocumentStore store;
  final AssetBundle assets;
  Future<Object?>? _daily;
  bool _cacheOnly = false;

  // Parse the same location-specific records and require a valid hour now.
  // Never wait on a provider before displaying a usable cached forecast.
  Future<DailyForecast?> cachedWeather(LocationReading point) {
    final cache = DailyRepository(http, store, assets).._cacheOnly = true;
    return cache._weather(point).timeout(const Duration(seconds: 3));
  }
  static const weatherProxy = String.fromEnvironment(
    'QUICKIES_MET_WEATHER_URL',
    defaultValue: 'https://terminal.quickies.online/v1/weather',
  );
  static const globalWeatherEnabled = weatherProxy != '';
  static bool usesWeatherProxy(String country) =>
      globalWeatherEnabled && const {'AU', 'GB', 'IN', 'NZ'}.contains(country);

  Future<LocationReading?> resolveWeatherLocation(
    String country,
    String? region,
    String? city,
  ) async {
    if (!usesWeatherProxy(country) && country != 'US' && country != 'CA') {
      return null;
    }
    final name = rssCountries[country]!;
    final query = <String>[
      if (city?.isNotEmpty == true) city!,
      if (region?.isNotEmpty == true) region!,
      name,
    ].join(', ');
    try {
      final geocoder = geocoding.Geocoding();
      final rows = await geocoder
          .locationFromAddress(query)
          .timeout(const Duration(seconds: 6));
      final point = rows.firstOrNull;
      if (point == null) return null;
      final marks = await geocoder
          .placemarkFromCoordinates(point.latitude, point.longitude)
          .timeout(const Duration(seconds: 6));
      if (!marks.any((mark) => mark.isoCountryCode?.toUpperCase() == country)) {
        return null;
      }
      return LocationReading(
        latitude: point.latitude,
        longitude: point.longitude,
        country: country,
        region: region,
        city: city ?? region ?? name,
      );
    } on Exception {
      return null;
    }
  }

  Future<DailyEditorial> read(DateTime date) async {
    final String key =
        '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final Map<String, Object?> motivation = asMap(
      asMap(await (_daily ??= _asset('daily.json')))[key],
    );
    return DailyEditorial(_text(motivation['motivation']));
  }

  Future<Object?> _asset(String file) async =>
      jsonDecode(await assets.loadString('assets/daily/$file'));

  Future<List<LocationReading>> canadianCities() async =>
      ((await _asset('weather-geomet-sites.json')) as List<Object?>)
          .whereType<List<Object?>>()
          .where((row) => row.length >= 5)
          .map(
            (row) => LocationReading(
              latitude: (row[2]! as num).toDouble(),
              longitude: (row[3]! as num).toDouble(),
              country: 'CA',
              region: row[1]! as String,
              city: row[0]! as String,
            ),
          )
          .toList(growable: false);

  final _weatherRequests =
      <(String?, double, double), Future<DailyForecast?>>{};
  ({(String?, double, double) key, DailyForecast? value, DateTime until})?
  _preparedWeather;

  Future<DailyForecast?> prepareWeather(LocationReading point) async {
    final value = await weather(point);
    _preparedWeather = (
      key: (point.country, point.latitude, point.longitude),
      value: value,
      until: DateTime.now().add(const Duration(minutes: 10)),
    );
    return value;
  }

  Future<DailyForecast?> weather(
    LocationReading point, {
    bool retry = false,
  }) async {
    final key = (point.country, point.latitude, point.longitude);
    final prepared = _preparedWeather;
    if (!retry &&
        prepared != null &&
        prepared.key == key &&
        prepared.until.isAfter(DateTime.now())) {
      if (prepared.value != null) return prepared.value;
    }
    if (retry) _preparedWeather = null;
    return _weatherRequests.putIfAbsent(key, () async {
      try {
        return await tech.run(Op.weather, () => _weather(point).timeout(const Duration(seconds: 25)));
      } finally {
        _weatherRequests.remove(key);
      }
    });
  }

  Future<DailyForecast?> _weather(LocationReading point) async {
    final country = point.country?.toUpperCase();
    if (country == 'CA' || country == 'US') {
      final local = await _optional(
        () => country == 'CA' ? _canada(point) : _unitedStates(point),
      );
      if (local != null) return local;
    } else if (country == null || !usesWeatherProxy(country)) {
      return null;
    }
    if (!globalWeatherEnabled) return null;
    return _optional(() => _globalForecast(point));
  }

  Future<DailyForecast?> _globalForecast(LocationReading point) async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return null;
    }
    String truncate(double coordinate) =>
        ((coordinate * 10000).truncate() / 10000).toStringAsFixed(4);
    final latitude = truncate(point.latitude);
    final longitude = truncate(point.longitude);
    final endpoint = Uri.tryParse(weatherProxy);
    if (endpoint == null || endpoint.scheme != 'https') return null;
    final uri = endpoint.replace(
      queryParameters: {'lat': latitude, 'lon': longitude},
    );
    final raw = await _cached(
      'met-proxy:$latitude,$longitude',
      uri,
      const Duration(hours: 1),
      useExpiry: true,
    );
    return parseGlobalForecast(raw, point, DateTime.now());
  }

  static DailyForecast? parseGlobalForecast(
    Object? response,
    LocationReading point,
    DateTime now,
  ) {
    final data = asMap(asMap(response)['properties'])['timeseries'];
    if (data is! List) return null;
    final hours = <WeatherHour>[];
    var readings = const WeatherReadings();
    for (final entry in data) {
      final row = asMap(entry);
      final time = DateTime.tryParse(row['time']?.toString() ?? '');
      if (time == null ||
          time.isBefore(now.subtract(const Duration(hours: 1)))) {
        continue;
      }
      final payload = asMap(row['data']);
      final details = asMap(asMap(payload['instant'])['details']);
      final temperature = details['air_temperature'];
      if (temperature is! num) continue;
      if (hours.isEmpty) {
        final speed = _finite(details['wind_speed']);
        readings = WeatherReadings(
          wind: speed == null ? null : speed * 3.6,
          humidity: _finite(details['relative_humidity']),
          pressure: _finite(details['air_pressure_at_sea_level']),
          uv: _finite(details['ultraviolet_index_clear_sky']),
        );
      }
      final symbol =
          asMap(
            asMap(
              payload['next_1_hours'] ?? payload['next_6_hours'],
            )['summary'],
          )['symbol_code']?.toString() ??
          '';
      final condition = switch (symbol.split('_').first) {
        final String text when text.contains('thunder') => 'Thunderstorms',
        final String text when text.contains('snow') => 'Snow',
        final String text when text.contains('sleet') => 'Sleet',
        final String text when text.contains('rain') => 'Rain',
        'clearsky' || 'fair' => 'Clear',
        'partlycloudy' => 'Partly cloudy',
        'cloudy' => 'Cloudy',
        'fog' => 'Fog',
        _ => 'Forecast',
      };
      hours.add(
        WeatherHour(
          time,
          temperature.toDouble(),
          condition,
          null,
          isDaytime: symbol.endsWith('_night')
              ? false
              : symbol.endsWith('_day')
              ? true
              : null,
        ),
      );
      if (hours.length >= 192) break;
    }
    if (hours.isEmpty ||
        hours.first.time.isAfter(now.add(const Duration(hours: 2)))) {
      return null;
    }
    final first = hours.first;
    return DailyForecast(
      label: point.city ?? point.region ?? '',
      temperature: first.temperature,
      condition: first.condition,
      hourly: hours.take(8).toList(),
      week: forecastDays(
        hours,
        point.country == 'IN'
            ? const Duration(hours: 5, minutes: 30)
            : now.timeZoneOffset,
      ),
      isDaytime: first.isDaytime,
      predicted: true,
      readings: readings,
      attribution: 'MET Norway forecast · CC BY 4.0',
    );
  }

  Future<DailyForecast?> _canada(LocationReading point) async {
    final Object? catalogue = await _asset('weather-geomet-sites.json');
    if (catalogue is! List<Object?>) return null;
    final String? city = point.city?.toLowerCase();
    final List<List<Object?>> entries = catalogue
        .whereType<List<Object?>>()
        .where((List<Object?> row) => row.length >= 5)
        .toList();
    entries.sort(
      (List<Object?> a, List<Object?> b) =>
          _distance(point, a).compareTo(_distance(point, b)),
    );
    final List<Object?>? closest = entries.firstOrNull;
    if (closest == null || _distance(point, closest) > 3) return null;
    final List<Object?>? exact = entries
        .where(
          (List<Object?> row) =>
              _text(row[0]).toLowerCase() == city && _distance(point, row) < .6,
        )
        .firstOrNull;
    final String station = (exact ?? closest)[4]! as String;
    final Object? response = await _cached(
      'ca:$station',
      Uri.https(
        'api.weather.gc.ca',
        '/collections/citypageweather-realtime/items/$station',
      ),
      const Duration(minutes: 12),
    );
    final Map<String, Object?> fields = asMap(asMap(response)['properties']);
    final Map<String, Object?> observation = asMap(fields['currentConditions']);
    final DateTime now = DateTime.now();
    final DateTime? updated = _time(_english(observation['timestamp']));
    final bool fresh =
        updated != null &&
        now.difference(updated).inMinutes <= 120 &&
        !updated.isAfter(now);
    final List<WeatherHour> hourly = <WeatherHour>[];
    for (final Map<String, Object?> row in _objects(
      asMap(fields['hourlyForecastGroup'])['hourlyForecasts'],
    )) {
      final DateTime? time = _time(row['timestamp']);
      final double? temperature = _canadianMeasure(row['temperature']);
      if (time != null && temperature != null) {
        hourly.add(
          WeatherHour(
            time,
            temperature,
            _english(row['condition']),
            _canadianMeasure(row['lop'])?.round(),
          ),
        );
      }
    }
    final WeatherHour? current = hourly
        .where(
          (WeatherHour hour) =>
              !hour.time.isAfter(now) &&
              now.difference(hour.time) < const Duration(hours: 1),
        )
        .firstOrNull;
    final double? temperature =
        (fresh ? _canadianMeasure(observation['temperature']) : null) ??
        current?.temperature;
    if (temperature == null) return null;
    final List<WeatherHour> future = hourly
        .where((WeatherHour hour) => hour.time.isAfter(now))
        .take(4)
        .toList();
    final String observed = fresh ? _english(observation['condition']) : '';
    final String predicted =
        current?.condition ?? future.firstOrNull?.condition ?? '';
    final Map<String, Object?> solar = asMap(fields['riseSet']);
    final List<double> daily = _dailyTemperatures(hourly, now);
    final DateTime? rise = _time(_english(solar['sunrise']));
    final DateTime? set = _time(_english(solar['sunset']));
    final wind = asMap(observation['wind']);
    final uv = _objects(asMap(fields['forecastGroup'])['forecasts'])
        .take(2)
        .map((f) => double.tryParse(_english(asMap(f['uv'])['index'])))
        .whereType<double>()
        .where((v) => v.isFinite && v >= 0)
        .firstOrNull;
    final week = <WeatherDay>[];
    for (final period in _objects(
      asMap(fields['forecastGroup'])['forecasts'],
    )) {
      final day = _english(asMap(period['period'])['value']).split(' ').first;
      if (day.length < 3) continue;
      final name = day.substring(0, 3);
      final previous = week.isNotEmpty && week.last.day == name
          ? week.removeLast()
          : null;
      int? high = previous?.high, low = previous?.low;
      for (final t in _objects(asMap(period['temperatures'])['temperature'])) {
        final degrees = _canadianMeasure(t)?.round();
        if (_english(t['class']) == 'high') high = degrees;
        if (_english(t['class']) == 'low') low = degrees;
      }
      if (high == null && low == null) continue;
      week.add((
        day: name,
        high: high,
        low: low,
        condition:
            previous?.condition ??
            _english(asMap(period['abbreviatedForecast'])['textSummary']),
      ));
    }
    final pressure = _canadianMeasure(observation['pressure']);
    return DailyForecast(
      week: week.take(7).toList(),
      attribution: 'Environment and Climate Change Canada',
      readings: WeatherReadings(
        wind: fresh ? _canadianMeasure(wind['speed']) : null,
        gust: fresh ? _canadianMeasure(wind['gust']) : null,
        humidity: fresh
            ? _canadianMeasure(observation['relativeHumidity'])
            : null,
        pressure: fresh && pressure != null ? pressure * 10 : null,
        visibility: fresh ? _canadianMeasure(observation['visibility']) : null,
        uv: uv,
      ),
      label: exact != null
          ? <String?>[point.city, point.region].whereType<String>().join(', ')
          : point.region ?? 'Canada',
      temperature: temperature,
      regional: exact == null,
      predicted: observed.isEmpty,
      condition: observed.isNotEmpty ? observed : predicted,
      hourly: future,
      sunrise: rise,
      sunset: set,
      isDaytime: rise == null || set == null
          ? null
          : !now.isBefore(rise) && now.isBefore(set),
      feelsLike: fresh
          ? _canadianMeasure(observation['humidex']) ??
                _canadianMeasure(observation['windChill'])
          : null,
      high: daily.isEmpty
          ? null
          : math.max(temperature, daily.reduce(math.max)),
      low: daily.isEmpty ? null : math.min(temperature, daily.reduce(math.min)),
      expiry: {
        for (final row in _objects(fields['warnings']))
          _english(row['description']): ?_time(_english(row['expiryTime'])),
      },
      alerts: _objects(fields['warnings'])
          .where(
            (Map<String, Object?> row) =>
                _time(_english(row['expiryTime']))?.isAfter(now) == true,
          )
          .map((Map<String, Object?> row) => _english(row['description']))
          .where((String text) => text.isNotEmpty)
          .toList(),
    );
  }

  Future<DailyForecast?> _unitedStates(LocationReading point) async {
    final String location =
        '${point.latitude.toStringAsFixed(2)},${point.longitude.toStringAsFixed(2)}';
    final Map<String, Object?> grid = asMap(
      asMap(
        await _cached(
          'us-grid:$location',
          Uri.https('api.weather.gov', '/points/$location'),
          const Duration(days: 1),
        ),
      )['properties'],
    );
    final Object? link = grid['forecastHourly'];
    final Uri? uri = link is String ? Uri.tryParse(link) : null;
    if (uri == null || uri.host != 'api.weather.gov' || uri.scheme != 'https') {
      return null;
    }
    final Map<String, Object?> forecast = asMap(
      asMap(
        await _cached('us-hour:$location', uri, const Duration(minutes: 18)),
      )['properties'],
    );
    final DateTime now = DateTime.now();
    final Future<Map<String, Object?>?> observation = _usObservation(
      location,
      grid,
      now,
    );
    final alerts = _usAlerts(location, now);
    final List<WeatherHour> rows = <WeatherHour>[];
    WeatherHour? current;
    for (final Map<String, Object?> row in _objects(forecast['periods'])) {
      final DateTime? start = _time(row['startTime']);
      final DateTime? end = _time(row['endTime']);
      final double? temperature = _number(row['temperature']);
      if (start == null || temperature == null) continue;
      final double degrees = row['temperatureUnit'] == 'F'
          ? (temperature - 32) * 5 / 9
          : temperature;
      final WeatherHour hour = WeatherHour(
        start,
        degrees,
        _text(row['shortForecast']),
        _number(asMap(row['probabilityOfPrecipitation'])['value'])?.round(),
        isDaytime: row['isDaytime'] as bool?,
      );
      if (!start.isAfter(now) && end?.isAfter(now) == true) current = hour;
      if (start.isAfter(now)) rows.add(hour);
    }
    final Map<String, Object?>? actual = await observation;
    final double? temperature =
        _measure(actual?['temperature']) ?? current?.temperature;
    if (temperature == null) return null;
    final List<double> daily = _dailyTemperatures(<WeatherHour>[
      ?current,
      ...rows,
    ], now);
    final String observed = _text(actual?['textDescription']);
    double? wind(String field) {
      final value = _measure(actual?[field]);
      return switch (asMap(actual?[field])['unitCode']) {
        'wmoUnit:km_h-1' => value,
        'wmoUnit:m_s-1' when value != null => value * 3.6,
        _ => null,
      };
    }

    final pressure = _measure(actual?['barometricPressure']);
    final visibility = _measure(actual?['visibility']);
    return DailyForecast(
      attribution: 'National Weather Service',
      readings: WeatherReadings(
        wind: wind('windSpeed'),
        gust: wind('windGust'),
        humidity: _measure(actual?['relativeHumidity']),
        pressure: pressure == null ? null : pressure / 100,
        visibility: visibility == null ? null : visibility / 1000,
      ),
      label: <String?>[
        point.city,
        point.region,
      ].whereType<String>().join(', ').ifEmpty('United States'),
      temperature: temperature,
      condition: observed.ifEmpty(current?.condition ?? ''),
      predicted: actual == null,
      regional: point.city == null,
      hourly: rows.take(4).toList(),
      week: forecastDays([?current, ...rows], now.timeZoneOffset),
      isDaytime: current?.isDaytime,
      high: daily.isEmpty
          ? null
          : math.max(temperature, daily.reduce(math.max)),
      low: daily.isEmpty ? null : math.min(temperature, daily.reduce(math.min)),
      feelsLike:
          _measure(actual?['heatIndex']) ?? _measure(actual?['windChill']),
      alerts: (await alerts).keys.toList(),
      expiry: await alerts,
    );
  }

  Future<Map<String, Object?>?> _usObservation(
    String point,
    Map<String, Object?> grid,
    DateTime now,
  ) async {
    final Uri? uri = Uri.tryParse(_text(grid['observationStations']));
    if (uri == null || uri.scheme != 'https' || uri.host != 'api.weather.gov') {
      return null;
    }
    final Map<String, Object?> list = asMap(
      await _cached('us-stations:$point', uri, const Duration(days: 1)),
    );
    for (final Map<String, Object?> feature in _objects(
      list['features'],
    ).take(2)) {
      final String id = _text(
        asMap(feature['properties'])['stationIdentifier'],
      );
      if (!RegExp(r'^[A-Z0-9]{3,12}$').hasMatch(id)) continue;
      final Map<String, Object?> observed = asMap(
        asMap(
          await _cached(
            'us-observation:$id',
            Uri.https('api.weather.gov', '/stations/$id/observations/latest'),
            const Duration(minutes: 12),
          ),
        )['properties'],
      );
      final DateTime? time = _time(observed['timestamp']);
      if (time == null || _measure(observed['temperature']) == null) continue;
      final int age = now.difference(time).inMinutes;
      if (age >= -10 && age <= 120) return observed;
    }
    return null;
  }

  Future<Map<String, DateTime>> _usAlerts(String point, DateTime now) async {
    final Map<String, Object?> response = asMap(
      await _cached(
        'us-alerts:$point',
        Uri.https('api.weather.gov', '/alerts/active', <String, String>{
          'point': point,
        }),
        const Duration(minutes: 15),
      ),
    );
    final active = <String, DateTime>{};
    for (final feature in _objects(response['features'])) {
      final row = asMap(feature['properties']);
      final key = _text(row['event']);
      final end = _time(row['expires']);
      if (key.isNotEmpty && end != null && end.isAfter(active[key] ?? now)) {
        active[key] = end;
      }
    }
    return active;
  }

  double? _measure(Object? value) => _number(asMap(value)['value']);

  Future<Object?> _cached(
    String key,
    Uri uri,
    Duration ttl, {
    bool useExpiry = false,
    int limit = 750000,
    Duration stale = const Duration(hours: 2),
  }) async {
    final StoredDocument? previous = await store.get(Buckets.weather, key);
    final DateTime now = DateTime.now();
    if (_cacheOnly) {
      if (previous == null || now.isBefore(previous.updatedAt)) return null;
      final maxAge = key.startsWith('us-alerts:') ? ttl :
          key.startsWith('us-grid:') ? const Duration(days: 1) :
          const Duration(hours: 18);
      return now.difference(previous.updatedAt) < maxAge ? previous.payload['value'] : null;
    }
    final expiry = previous?.payload['expires'] as int?;
    if (previous != null &&
        (useExpiry && expiry != null
            ? now.millisecondsSinceEpoch < expiry
            : now.difference(previous.updatedAt) < ttl)) {
      return previous.payload['value'];
    }
    try {
      if (useExpiry) {
        final response = await http.get(
          uri,
          limit: 200000,
          deadline: const Duration(seconds: 8),
        );
        final value = jsonDecode(utf8.decode(response.bytes));
        if (!(response.headers['cache-control'] ?? '').contains('no-store')) {
          DateTime expires = now.add(ttl);
          try {
            expires = HttpDate.parse(response.headers['expires'] ?? '');
          } on Exception {
            // Use the bounded local lifetime if no proxy expiry is supplied.
          }
          await store.put(
            Buckets.weather,
            StoredDocument(key, {
              'value': value,
              'expires': expires.millisecondsSinceEpoch,
            }, now),
          );
        }
        return value;
      }
      final response = await http.get(
        uri,
        limit: limit,
        deadline: const Duration(seconds: 6),
      );
      final Object? value = jsonDecode(utf8.decode(response.bytes));
      if (asMap(value)['error'] != null) {
        throw const FormatException('Weather provider error');
      }
      await store.put(
        Buckets.weather,
        StoredDocument(key, <String, Object?>{'value': value}, now),
      );
      return value;
    } on Exception {
      if (previous != null && now.difference(previous.updatedAt) < stale) {
        return previous.payload['value'];
      }
      return null;
    }
  }

  double _distance(LocationReading point, List<Object?> row) {
    final double dy = (row[2]! as num).toDouble() - point.latitude;
    final double dx =
        ((row[3]! as num).toDouble() - point.longitude) *
        math.cos(point.latitude * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }

  List<double> _dailyTemperatures(List<WeatherHour> rows, DateTime now) => rows
      .where(
        (WeatherHour row) =>
            row.time.toLocal().year == now.year &&
            row.time.toLocal().month == now.month &&
            row.time.toLocal().day == now.day,
      )
      .map((WeatherHour row) => row.temperature)
      .toList();

  List<Map<String, Object?>> _objects(Object? value) => value is List<Object?>
      ? value.whereType<Map<String, Object?>>().toList()
      : <Map<String, Object?>>[];

  String _text(Object? text) => text is String ? text : '';
  String _english(Object? value) => _text(asMap(value)['en']);
  double? _number(Object? value) => value is num ? value.toDouble() : null;
  double? _canadianMeasure(Object? value) =>
      _number(asMap(asMap(value)['value'])['en']);
  DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
