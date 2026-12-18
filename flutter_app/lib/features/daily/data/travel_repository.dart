import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import 'gtfs_realtime.dart';

typedef TravelUpdate = ({
  String title,
  String detail,
  String source,
  Uri? link,
  DateTime? arrival,
});

class TravelRepository {
  TravelRepository(this.http, this.assets);
  final BoundedHttp http;
  final AssetBundle assets;

  Future<List<Map<String, Object?>>>? _providers;
  final Map<String, ({DateTime time, List<TravelUpdate> rows})> _recent = {};

  Future<List<Map<String, Object?>>> _loadProviders() async => (jsonDecode(
    await assets.loadString('assets/transit/providers.json'),
  ) as List<Object?>).whereType<Map<String, Object?>>().toList();

  Future<List<TravelUpdate>> updates(LocationReading position) async {
    if (position.country != 'CA') return [];
    final providers = await (_providers ??= _loadProviders());
    final selected = providers.where((row) {
      final box = (row['bounds']! as List<Object?>).cast<num>();
      return position.latitude >= box[0] &&
          position.longitude >= box[1] &&
          position.latitude <= box[2] &&
          position.longitude <= box[3];
    });
    final groups = await Future.wait(
      selected.map((row) => _updates(row, position)),
    );
    return groups.expand((rows) => rows).toList();
  }

  Future<List<TravelUpdate>> _updates(
    Map<String, Object?> row,
    LocationReading point,
  ) async {
    final id =
        '${row['id']}:${point.latitude.toStringAsFixed(3)}:${point.longitude.toStringAsFixed(3)}';
    final now = DateTime.now();
    final last = _recent[id];
    if (last != null &&
        now.difference(last.time) < const Duration(seconds: 45)) {
      return last.rows
          .where((item) => item.arrival?.isAfter(now) ?? true)
          .toList();
    }
    final website = Uri.tryParse(row['website'] as String? ?? '');
    final source = row['name']! as String;
    final updates = <TravelUpdate>[];
    if (row['type'] == 'gtfs-rt') {
      final results = await Future.wait([
        _recover(() => _arrivals(row, point, now, source, website)),
        _recover(() => _alerts(row, now, source, website)),
      ]);
      updates.addAll(results.expand((entries) => entries));
    } else if (row['type'] == 'arcgis-road-closures') {
      updates.addAll(await _recover(() => _roads(row, point, source, website)));
    }
    if (website != null && updates.isEmpty) {
      updates.add((
        title: 'Official local updates',
        detail: source,
        source: source,
        link: website,
        arrival: null,
      ));
    }
    if (_recent.length >= 12) _recent.remove(_recent.keys.first);
    _recent[id] = (time: now, rows: updates);
    return updates;
  }

  Future<List<TravelUpdate>> _recover(
    Future<List<TravelUpdate>> Function() fetch,
  ) async {
    try {
      return await fetch();
    } on Exception {
      return [];
    }
  }

  final Map<String, Future<Map<String, Object?>>> _stopIndexes = {};

  Future<Map<String, Object?>> _stopIndex(Map<String, Object?> row) {
    final filename = row['stops']! as String;
    return _stopIndexes.putIfAbsent(
      filename,
      () async => asMap(
        jsonDecode(await assets.loadString('assets/transit/$filename')),
      ),
    );
  }

  Future<List<TravelUpdate>> _arrivals(
    Map<String, Object?> row,
    LocationReading point,
    DateTime now,
    String source,
    Uri? link,
  ) async {
    final index = await _stopIndex(row);
    final expiry = DateTime.tryParse(index['expires']?.toString() ?? '');
    if (expiry == null || now.isAfter(expiry.add(const Duration(days: 1)))) {
      return [];
    }
    final stops = asMap(index['stops']);
    final nearest = <(String, double)>[];
    for (final entry in stops.entries) {
      final fields = entry.value! as List<Object?>;
      final lat = (fields[1]! as num) - point.latitude;
      final lon =
          ((fields[2]! as num) - point.longitude) *
          math.cos(point.latitude * math.pi / 180);
      final distance = lat * lat + lon * lon;
      if (distance < 0.0045 * 0.0045) nearest.add((entry.key, distance));
    }
    nearest.sort((a, b) => a.$2.compareTo(b.$2));
    final eligible = nearest.take(5).map((entry) => entry.$1).toSet();
    if (eligible.isEmpty) return [];
    final bytes = await http.bytes(
      Uri.parse(row['tripUpdates']! as String),
      limit: 2500000,
    );
    final arrivals = await Isolate.run(() {
      final next = GtfsRealtime(bytes, now).arrivals(eligible).toSet().toList();
      next.sort((a, b) => a.time.compareTo(b.time));
      return next.take(5).toList();
    });
    final routes = asMap(index['routes']);
    return [
      for (final item in arrivals)
        if (routes[item.route] case [final String label, final int type])
          (
            title: '${type == 4 ? 'Ferry' : 'Route'} $label',
            detail: (stops[item.stop]! as List<Object?>).first! as String,
            source: source,
            link: link,
            arrival: DateTime.fromMillisecondsSinceEpoch(item.time * 1000),
          ),
    ];
  }

  Future<List<TravelUpdate>> _alerts(
    Map<String, Object?> row,
    DateTime now,
    String source,
    Uri? link,
  ) async {
    final data = await http.bytes(
      Uri.parse(row['alerts']! as String),
      limit: 1200000,
    );
    final index = await _stopIndex(row);
    final routes = asMap(index['routes']);
    final alerts = await Isolate.run(
      () => GtfsRealtime(data, now).alerts().take(8).toList(),
    );
    return [
      for (final item in alerts)
        (
          title: item.title,
          detail:
              item.ferry ||
                  item.routes.any(
                    (id) => switch (routes[id]) {
                      [_, 4] => true,
                      _ => false,
                    },
                  )
              ? 'Ferry update'
              : item.construction
              ? 'Construction disruption'
              : 'Transit disruption',
          source: source,
          link: link,
          arrival: null,
        ),
    ];
  }

  Future<List<TravelUpdate>> _roads(
    Map<String, Object?> row,
    LocationReading point,
    String source,
    Uri? link,
  ) async {
    final base = Uri.parse(row['endpoint']! as String);
    final geo = [
      point.longitude - 0.045,
      point.latitude - 0.03,
      point.longitude + 0.045,
      point.latitude + 0.03,
    ].map((value) => value.toStringAsFixed(3)).join(',');
    final response = asMap(
      await http.json(
        base.replace(
          queryParameters: {
            'f': 'json',
            'where': "IS_CURRENT='Y'",
            'geometry': geo,
            'geometryType': 'esriGeometryEnvelope',
            'inSR': '4326',
            'returnGeometry': 'false',
            'outFields': 'MAIN_ROAD,DESCRIPTION,ISSUETYPE',
            'resultRecordCount': '8',
          },
        ),
        limit: 125000,
      ),
    );
    final rows = response['features'];
    if (rows is! List<Object?>) return [];
    return [
      for (final raw in rows)
        if (asMap(asMap(raw)['attributes']) case final attributes
            when (attributes['MAIN_ROAD'] as String? ?? '').isNotEmpty)
          (
            title: attributes['MAIN_ROAD']! as String,
            detail: (attributes['DESCRIPTION'] as String? ?? '').trim(),
            source: source,
            link: link,
            arrival: null,
          ),
    ];
  }
}
