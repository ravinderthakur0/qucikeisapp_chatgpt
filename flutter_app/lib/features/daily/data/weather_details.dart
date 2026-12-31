part of 'daily_repository.dart';

class WeatherReadings {
  const WeatherReadings({
    this.wind,
    this.gust,
    this.humidity,
    this.pressure,
    this.visibility,
    this.uv,
  });
  // km/h, percent, hPa, km and UV index.
  final double? wind, gust, humidity, pressure, visibility, uv;
}

typedef WeatherPhoto = ({
  String image,
  String page,
  String artist,
  String license,
  String terms,
  String title,
});
typedef Tide = ({DateTime time, double meters, bool high, String station});
typedef Quake = ({DateTime time, double magnitude, int km});

class WeatherDetails {
  const WeatherDetails({this.aqhi, this.kp, this.quake, this.tides = const []});
  final int? aqhi;
  final double? kp;
  final Quake? quake;
  final List<Tide> tides;
}

double? _finite(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

// An optional endpoint or an unexpected response must never suppress the forecast.
Future<T?> _optional<T>(Future<T?> Function() read) async {
  try {
    return await read();
  } catch (_) {
    return null;
  }
}

// Approximate civil-date solar events using the NOAA fractional-year equations.
// Use the longitude to choose the local solar day, including near the date line.
({DateTime? rise, DateTime? set, bool day}) solarDay(
  LocationReading point,
  DateTime now, [
  double zenith = 90.833,
]) {
  final utc = now.toUtc();
  final shift = Duration(minutes: (4 * point.longitude).round());
  final date = utc.add(shift);
  final midnight = DateTime.utc(date.year, date.month, date.day);
  final days = midnight.difference(DateTime.utc(date.year)).inDays;
  const rad = math.pi / 180;
  final angle =
      2 *
      math.pi *
      days /
      (DateTime.utc(date.year, 3, 0).day == 29 ? 366 : 365);
  final correction =
      229.18 *
      (.000075 +
          .001868 * math.cos(angle) -
          .032077 * math.sin(angle) -
          .014615 * math.cos(2 * angle) -
          .040849 * math.sin(2 * angle));
  final dec =
      .006918 -
      .399912 * math.cos(angle) +
      .070257 * math.sin(angle) -
      .006758 * math.cos(2 * angle) +
      .000907 * math.sin(2 * angle) -
      .002697 * math.cos(3 * angle) +
      .00148 * math.sin(3 * angle);
  final lat = point.latitude * rad;
  final cosine =
      (math.cos(zenith * rad) - math.sin(lat) * math.sin(dec)) /
      (math.cos(lat) * math.cos(dec));
  if (cosine.abs() >= 1) return (rise: null, set: null, day: cosine < 0);
  final noon = midnight
      .subtract(shift)
      .add(Duration(minutes: (720 - correction).round()));
  final half = Duration(minutes: (4 * math.acos(cosine) / rad).round());
  final rise = noon.subtract(half);
  final set = noon.add(half);
  return (rise: rise, set: set, day: !utc.isBefore(rise) && utc.isBefore(set));
}

String moonPhase(DateTime now) {
  const cycle = 29.530588853;
  final age =
      now.difference(DateTime.utc(2000, 1, 6, 18, 14)).inSeconds /
      86400 %
      cycle;
  final phase = age / cycle;
  const names = [
    'New',
    'Waxing crescent',
    'First quarter',
    'Waxing gibbous',
    'Full',
    'Waning gibbous',
    'Last quarter',
    'Waning crescent',
  ];
  return '${names[(phase * 8).round() % 8]} · ${(50 * (1 - math.cos(2 * math.pi * phase))).round()}%';
}

extension WeatherExtras on DailyRepository {
  Future<WeatherDetails> weatherDetails(LocationReading point) async {
    final now = DateTime.now().toUtc();
    final kp = _optional(() => _planetaryIndex(now));
    final quake = _optional(() => _nearbyQuake(point, now));
    final aqhi = point.country == 'CA'
        ? _optional(() => _air(point, now))
        : null;
    final tides = point.country == 'CA'
        ? _optional(() => _canadaTides(point, now))
        : point.country == 'US'
        ? _optional(() => _tides(point, now))
        : null;
    return WeatherDetails(
      aqhi: await aqhi,
      kp: await kp,
      quake: await quake,
      tides: await tides ?? const [],
    );
  }

  double _km(LocationReading point, double lat, double lon) {
    final dx =
        ((point.longitude - lon + 180) % 360 - 180) *
        math.cos(point.latitude * math.pi / 180);
    return 111.2 * math.sqrt(dx * dx + math.pow(point.latitude - lat, 2));
  }

  Future<int?> _air(LocationReading point, DateTime now) async {
    final lat = (point.latitude * 10).round() / 10;
    final lon = (point.longitude * 10).round() / 10;
    final uri = Uri.https(
      'api.weather.gc.ca',
      '/collections/aqhi-observations-realtime/items',
      {
        'bbox': [
          lon - .6,
          lat - .4,
          lon + .6,
          lat + .4,
        ].map((v) => v.toStringAsFixed(1)).join(','),
        'latest': 'true',
        'limit': '40',
        'f': 'json',
      },
    );
    final data = await _cached(
      'aqhi:$lat,$lon',
      uri,
      const Duration(minutes: 30),
    );
    var closest = 35.0;
    int? result;
    for (final row in _objects(asMap(data)['features'])) {
      final coordinates = asMap(row['geometry'])['coordinates'];
      final fields = asMap(row['properties']);
      final time = _time(fields['observation_datetime']);
      final value = _finite(fields['aqhi']);
      if (time == null ||
          time.isAfter(now) ||
          now.difference(time).inMinutes > 150 ||
          value == null ||
          value <= 0 ||
          coordinates is! List ||
          coordinates.length < 2) {
        continue;
      }
      final x = _finite(coordinates[0]);
      final y = _finite(coordinates[1]);
      if (x == null || y == null) continue;
      final distance = _km(point, y, x);
      if (distance < closest) {
        closest = distance;
        result = math.max(1, value.round());
      }
    }
    return result;
  }

  Future<double?> _planetaryIndex(DateTime now) async {
    final data = await _cached(
      'swpc:kp',
      Uri.https(
        'services.swpc.noaa.gov',
        '/products/noaa-planetary-k-index.json',
      ),
      const Duration(hours: 1),
    );
    for (final row in _objects(data).reversed) {
      final raw = _text(row['time_tag']);
      final time = _time(raw.endsWith('Z') ? raw : '${raw}Z');
      final value = _finite(row['Kp']);
      if (value != null &&
          value >= 0 &&
          value <= 9 &&
          time != null &&
          !time.isAfter(now) &&
          now.difference(time).inHours < 7) {
        return value;
      }
    }
    return null;
  }

  Future<Quake?> _nearbyQuake(LocationReading point, DateTime now) async {
    final lat = point.latitude.toStringAsFixed(1);
    final lon = point.longitude.toStringAsFixed(1);
    final data = await _cached(
      'quake:$lat,$lon',
      Uri.https('earthquake.usgs.gov', '/fdsnws/event/1/query', {
        'format': 'geojson',
        'latitude': lat,
        'longitude': lon,
        'maxradiuskm': '150',
        'minmagnitude': '2.5',
        'eventtype': 'earthquake',
        'limit': '1',
        'starttime': now.subtract(const Duration(days: 1)).toIso8601String(),
      }),
      const Duration(minutes: 30),
    );
    final feature = _objects(asMap(data)['features']).firstOrNull;
    final props = asMap(feature?['properties']);
    final coords = asMap(feature?['geometry'])['coordinates'];
    final mag = _finite(props['mag']);
    final epoch = props['time'];
    if (epoch is! int || mag == null || coords is! List || coords.length < 2) {
      return null;
    }
    final time = DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true);
    final distance = _km(point, _finite(coords[1])!, _finite(coords[0])!);
    if (time.isAfter(now) ||
        now.difference(time).inHours >= 24 ||
        distance > 150) {
      return null;
    }
    return (time: time, magnitude: mag, km: distance.round());
  }

  Future<List<String>?> orbit() => _optional(() async {
    final r = asMap(
      await _cached(
        'iss-v1',
        Uri.https('api.wheretheiss.at', '/v1/satellites/25544/tles'),
        const Duration(hours: 12),
        stale: const Duration(days: 3),
        limit: 4096,
      ),
    );
    return [
      for (final k in ['line1', 'line2']) _text(r[k]),
    ];
  });

  static Future<Object?>? _zones;
  Future<Duration?> localOffset(LocationReading p, DateTime now) =>
      _optional(() async {
        final a = (await (_zones ??= _asset('zones.json'))) as List;
        final u = a[0] as String, z = a[1] as List;
        double x = 48 * (180 + p.longitude) / 360.00000000000006,
            y = 24 * (90 - p.latitude) / 180.00000000000003;
        int cell(int i) => 56 * u.codeUnitAt(i) + u.codeUnitAt(i + 1) - 1995;
        int g = cell(96 * y.floor() + 2 * x.floor()), s = -1;
        for (int i = 0; g + z.length < 3136 && i < 16; i++) {
          s += g + 1;
          x = (x - x.floor()) * 2;
          y = (y - y.floor()) * 2;
          g = cell(8 * s + 4 * y.floor() + 2 * x.floor() + 2304);
        }
        final times = (a[2] as Map)[z[g + z.length - 3136]] as List;
        for (int i = times.length - 2; i >= 0; i -= 2) {
          if ((times[i] as int) * 3600000 <= now.millisecondsSinceEpoch) {
            return Duration(minutes: times[i + 1] as int);
          }
        }
        return null;
      });

  Future<List<Tide>> _canadaTides(LocationReading point, DateTime now) async {
    var nearest = 25.0;
    Map<String, Object?>? station;
    for (final row in _objects(await _asset('chs.json'))) {
      final km = _km(
        point,
        _finite(row['latitude'])!,
        _finite(row['longitude'])!,
      );
      if (km < nearest) {
        nearest = km;
        station = row;
      }
    }
    if (station == null) return [];
    final id = station['id'];
    final day = DateTime.utc(now.year, now.month, now.day);
    String iso(int n) =>
        day.add(Duration(days: n)).toIso8601String().replaceFirst('.000Z', 'Z');
    final data = await _cached(
      'chs:$id:$day',
      Uri.https('api-iwls.dfo-mpo.gc.ca', '/api/v1/stations/$id/data', {
        'time-series-code': 'wlp-hilo',
        'from': iso(-1),
        'to': iso(2),
      }),
      const Duration(days: 1),
    );
    final events = [
      for (final row in _objects(data))
        if (_time(row['eventDate']) case final t?)
          if (_finite(row['value']) case final v?) (t, v),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (int i = 1; i < events.length; i++)
        if (events[i].$1.isAfter(now))
          (
            time: events[i].$1,
            meters: events[i].$2,
            high: events[i].$2 > events[i - 1].$2,
            station: _text(station['officialName']),
          ),
    ].take(2).toList();
  }

  Future<List<Tide>> _tides(LocationReading point, DateTime now) async {
    final catalog = await _cached(
      'noaa:stations',
      Uri.https(
        'api.tidesandcurrents.noaa.gov',
        '/mdapi/prod/webapi/stations.json',
        {'type': 'waterlevels', 'units': 'metric'},
      ),
      const Duration(days: 30),
      limit: 1500000,
    );
    var distance = 25.0;
    String? id;
    var station = '';
    for (final row in _objects(asMap(catalog)['stations'])) {
      final lat = _finite(row['lat']);
      final lon = _finite(row['lng']);
      if (lat == null ||
          lon == null ||
          row['tidal'] != true ||
          row['state'] == null) {
        continue;
      }
      final km = _km(point, lat, lon);
      if (km < distance && RegExp(r'^\d{7}$').hasMatch(_text(row['id']))) {
        id = _text(row['id']);
        station = _text(row['name']);
        distance = km;
      }
    }
    if (id == null) return [];
    final date = now.toIso8601String().substring(0, 10).replaceAll('-', '');
    final response = await _cached(
      'hilo:$id',
      Uri.https('api.tidesandcurrents.noaa.gov', '/api/prod/datagetter', {
        'product': 'predictions',
        'station': id,
        'application': 'Quickies',
        'datum': 'MLLW',
        'time_zone': 'gmt',
        'units': 'metric',
        'interval': 'hilo',
        'format': 'json',
        'begin_date': date,
        'range': '48',
      }),
      const Duration(hours: 12),
    );
    final result = <Tide>[];
    for (final row in _objects(asMap(response)['predictions'])) {
      final time = _time("${row['t']}Z");
      final level = double.tryParse(_text(row['v']));
      if (time == null ||
          !time.isAfter(now) ||
          level == null ||
          !level.isFinite ||
          !const {'H', 'L'}.contains(row['type'])) {
        continue;
      }
      result.add((
        time: time,
        meters: level,
        high: row['type'] == 'H',
        station: station,
      ));
      if (result.length == 2) break;
    }
    return result;
  }

  Future<List<WeatherPhoto>> photos(
    LocationReading point, {
    String conditions = '',
    int batch = 0,
  }) async =>
      await _optional(() => _findPhotos(point, conditions, batch)) ?? const [];

  bool _scenery(String title, String city) {
    final name = title.toLowerCase().replaceAll('_', ' ');
    return name.contains(city.toLowerCase()) &&
        RegExp(
          r'\b(landmark|building|architecture|skyline|cityscape|panorama|waterfront|harbou?r|coast|landscape|mountains?|beach|river|lake|fields?|valley|sunset|sunrise|downtown|village|town|street|pier|water|sky|aerial|panoramic|promenade|wharf|ocean|shoreline|view|townscape|dusk|bridge|park|bay|shore|hills?|gardens?|countryside|sunlight|evening|night|rain|snow|seafront|snowfall)\b',
        ).hasMatch(name) &&
        !RegExp(
          r'engraved|lithograph|historic print|paint|portrait|illustrat|drawing|atelier|manuscript|engraving|map of|museum|miniature|lithograph|artwork|watercolou?r|postcard|sculpture|statue|sketch',
        ).hasMatch(name);
  }

  Future<List<WeatherPhoto>> _openverse(
    String city,
    String query,
    int batch,
  ) async {
    final data = await _cached(
      'openverse:$query:$batch',
      Uri.https('api.openverse.org', '/v1/images/', {
        'q': query,
        'license': 'cc0,pdm,by',
        'size': 'large',
        'page_size': '16',
        'page': '${batch + 1}',
        'mature': 'false',
      }),
      const Duration(days: 7),
      stale: const Duration(days: 30),
      limit: 130000,
    );
    final photos = <WeatherPhoto>[];
    for (final item in _objects(asMap(data)['results'])) {
      final title = _text(item['title']);
      final image = Uri.tryParse(_text(item['url']));
      final source = Uri.tryParse(_text(item['foreign_landing_url']));
      final terms = Uri.tryParse(_text(item['license_url']));
      final author = _text(item['creator']).trim();
      final license = _text(item['license']);
      final size = _finite(item['filesize']);
      if (!_scenery(title, city) ||
          item['mature'] == true ||
          !const {'cc0', 'pdm', 'by'}.contains(license) ||
          (license == 'by' && author.isEmpty) ||
          image == null ||
          image.scheme != 'https' ||
          image.userInfo.isNotEmpty ||
          !const {
            'live.staticflickr.com',
            'upload.wikimedia.org',
          }.contains(image.host) ||
          source == null ||
          source.scheme != 'https' ||
          !const {
            'www.flickr.com',
            'flickr.com',
            'commons.wikimedia.org',
          }.contains(source.host) ||
          terms == null ||
          terms.host != 'creativecommons.org' ||
          terms.scheme != 'https' ||
          size == null ||
          size <= 0 ||
          size > 4000000 ||
          item['filetype'] != 'jpg' ||
          (_finite(item['width']) ?? 0) < 1600 ||
          (_finite(item['height']) ?? 0) < 1080) {
        continue;
      }
      photos.add((
        image: image.toString(),
        page: source.toString(),
        artist: author,
        license: license == 'by'
            ? 'CC BY ${_text(item['license_version'])}'
            : license == 'pdm'
            ? 'Public domain'
            : 'CC0',
        terms: terms.toString(),
        title: title,
      ));
    }
    return photos;
  }

  Future<List<WeatherPhoto>> _findPhotos(
    LocationReading point,
    String conditions,
    int batch,
  ) async {
    final region = point.region?.trim() ?? '';
    final country = rssCountries[point.country] ?? '';
    final area = [
      point.city?.trim() ?? '',
      region,
      country,
    ].where((s) => s.isNotEmpty).firstOrNull;
    if (area == null ||
        area.length > 90 ||
        !RegExp(r"^[\p{L}\p{M}\d .,’'()-]+$", unicode: true).hasMatch(area)) {
      return [];
    }
    final broad = area == region || area == country;
    final place = {
      area,
      if (region.length > 3) region,
      country,
    }.where((s) => s.isNotEmpty).join(' ');
    final scene = broad ? 'landscape' : 'skyline';
    const subjects = [
      'waterfront',
      'panorama',
      'downtown',
      'landscape',
      'river',
      'aerial',
      'park',
      'sunset',
    ];
    final subject = batch == 0
        ? (broad ? scene : 'landmark')
        : subjects[(batch - 1) % subjects.length];
    final local = !broad && region.isNotEmpty && region != area;
    final category = local ? '$area, $region' : area;
    final queries = {
      if (batch == 0)
        '$place $subject $conditions'.trim()
      else
        '$area ${local ? region : country} $subject'.trim(),
      if (batch.isEven)
        '$area incategory:"${category.replaceAll(' ', '_')}"'
      else
        '$area $country $scene'.trim(),
    };
    final found = <String, WeatherPhoto>{};
    final alt = _optional(
      () => _openverse(
        area,
        batch == 0
            ? (broad ? '$area $country $conditions' : '$place $subject $conditions').trim()
            : '$area $country $subject',
        batch == 0 ? 0 : (batch - 1) ~/ subjects.length,
      ),
    );
    for (final query in queries) {
      final pageIndex = query == queries.first
          ? (batch == 0 ? 0 : (batch - 1) ~/ subjects.length)
          : batch ~/ 2;
      final data = await _optional(
        () => _cached(
          'commons:$query:$pageIndex',
          Uri.https('commons.wikimedia.org', '/w/api.php', {
            'action': 'query',
            'generator': 'search',
            'gsrsearch': '$query filetype:bitmap',
            'gsrnamespace': '6',
            'gsrlimit': '24',
            if (pageIndex > 0) 'gsroffset': '${24 * pageIndex}',
            'prop': 'imageinfo',
            'iiprop': 'url|extmetadata|size|mime',
            'iiurlwidth': '1920',
            'format': 'json',
            'formatversion': '2',
            'iiextmetadatafilter':
                'Artist|LicenseShortName|LicenseUrl|Restrictions',
          }),
          const Duration(days: 7),
          stale: const Duration(days: 30),
          limit: 220000,
        ),
      );
      if (data == null) continue;
      final result = <WeatherPhoto>[];
      for (final page in _objects(asMap(asMap(data)['query'])['pages'])) {
        final info = _objects(page['imageinfo']).firstOrNull;
        if (info == null ||
            info['mime'] != 'image/jpeg' ||
            (_finite(info['width']) ?? 0) < 1600 ||
            (_finite(info['height']) ?? 0) < 1080) {
          continue;
        }
        final title = _text(page['title']).replaceFirst('File:', '');
        if (!_scenery(title, area)) continue;
        final metadata = asMap(info['extmetadata']);
        String field(String key) => _text(asMap(metadata[key])['value']).trim();
        final license = field('LicenseShortName');
        if (field('Restrictions').isNotEmpty ||
            !RegExp(r'^(Public domain|CC0|CC BY [1-4]\.[05])$')
                .hasMatch(license)) {
          continue;
        }
        final artist = parseFragment(field('Artist')).text?.trim() ?? '';
        final image = Uri.tryParse(_text(info['thumburl']));
        final source = Uri.tryParse(_text(info['descriptionurl']));
        final terms = Uri.tryParse(field('LicenseUrl'));
        if (image == null ||
            image.scheme != 'https' ||
            !const {
              'thumb.wikimedia.org',
              'upload.wikimedia.org',
            }.contains(image.host) ||
            source == null ||
            source.scheme != 'https' ||
            source.host != 'commons.wikimedia.org' ||
            (license.startsWith('CC BY') &&
                (artist.isEmpty || terms?.host != 'creativecommons.org'))) {
          continue;
        }
        result.add((
          image: image.toString(),
          page: source.toString(),
          artist: artist,
          license: license,
          title: title,
          terms: terms?.host == 'creativecommons.org'
              ? terms!.replace(scheme: 'https').toString()
              : '',
        ));
        if (result.length >= 8) break;
      }
      for (final p in result) {
        found[p.image] = p;
      }
      if (found.length >= 6) break;
    }
    var external = await alt ?? const <WeatherPhoto>[];
    if (external.isEmpty && local && batch == 0 && conditions.isNotEmpty) {
      external =
          await _optional(() => _openverse(area, '$place landmark', 0)) ??
          const <WeatherPhoto>[];
    }
    final ranked = <String, WeatherPhoto>{
      for (final p in external.where((p) => p.page.contains('flickr.com/')))
        p.image: p,
      for (final p in external) p.image: p,
      ...found,
    };
    return ranked.values.take(10).toList();
  }
}
