import 'dart:convert';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../news/data/news_sources.dart';

final class EconomyReading {
  const EconomyReading(this.label, this.value, this.context, this.period);

  final String label;
  final String value;
  final String context;
  final DateTime period;
}

class EconomyRepository {
  EconomyRepository(this.http, this.store);

  final BoundedHttp http;
  final DocumentStore store;
  static const _boc = 'Bank of Canada';
  static const _stats = 'Statistics Canada';
  static const _vectors = [41690973, 1352087861, 2062815];

  Future<List<EconomyReading>> read() async {
    final (rates, monthly) = await (
      _cached(
        'economy:valet',
        const Duration(hours: 16),
        () => http.json(
          Uri.https(
            'www.bankofcanada.ca',
            '/valet/observations/FXUSDCAD,FXINRCAD,V39079/json',
            {'recent': '3'},
          ),
          limit: 64000,
        ),
      ),
      _cached('economy:statcan', const Duration(days: 1), () async {
        final response = await http.get(
          Uri.https(
            'www150.statcan.gc.ca',
            '/t1/wds/rest/getDataFromVectorsAndLatestNPeriods',
          ),
          jsonQuery: [
            for (final vector in _vectors)
              {
                'vectorId': vector,
                'latestN': vector == _vectors.first ? 13 : 1,
              },
          ],
          limit: 96000,
        );
        return jsonDecode(utf8.decode(response.bytes));
      }),
    ).wait;
    return [...parseRates(rates), ...parseMonthly(monthly)];
  }

  Future<Object?> _cached(
    String key,
    Duration interval,
    Future<Object?> Function() fetch,
  ) async {
    final cached = await store.get(Buckets.providerCache, key);
    final now = DateTime.now();
    if (cached != null && now.difference(cached.updatedAt) < interval) {
      return cached.payload['body'];
    }
    try {
      final body = await fetch();
      final rows = key.endsWith('statcan')
          ? parseMonthly(body)
          : parseRates(body);
      final minimum = 3;
      if (rows.length != minimum) return cached?.payload['body'] ?? body;
      await store.put(
        Buckets.providerCache,
        StoredDocument(key, {'body': body}, now),
      );
      return body;
    } on Exception {
      return cached?.payload['body'];
    }
  }

  static List<EconomyReading> parseRates(Object? body) {
    EconomyReading? reading(
      String id,
      String label,
      String context,
      String Function(double) format,
    ) {
      final rows = asMap(body)['observations'];
      if (rows is! List<Object?>) return null;
      for (final row in rows.reversed.whereType<Map<String, Object?>>()) {
        final raw = asMap(row[id])['v'];
        final value = raw is String ? double.tryParse(raw) : null;
        final date = DateTime.tryParse(row['d']?.toString() ?? '');
        if (value != null && value.isFinite && date != null) {
          return EconomyReading(label, format(value), '$_boc · $context', date);
        }
      }
      return null;
    }

    return [
      ?reading(
        'FXUSDCAD',
        'USD/CAD',
        'Indicative daily average',
        (value) => '${value.toStringAsFixed(4)} CAD per USD',
      ),
      ?reading(
        'FXINRCAD',
        'CAD/INR',
        'Calculated from the INR/CAD rate',
        (value) => value > 0
            ? '${(1 / value).toStringAsFixed(2)} INR per CAD'
            : 'Unavailable',
      ),
      ?reading(
        'V39079',
        'Policy interest rate',
        'Canada · Overnight target',
        (value) => '${value.toStringAsFixed(2)}%',
      ),
    ];
  }

  static List<EconomyReading> parseMonthly(Object? body) {
    if (body is! List<Object?>) return [];
    final result = <EconomyReading>[];
    for (final entry in body.whereType<Map<String, Object?>>()) {
      if (entry['status'] != 'SUCCESS') continue;
      final series = asMap(entry['object']);
      final vector = series['vectorId'];
      final raw = series['vectorDataPoint'];
      if (raw is! List<Object?>) continue;
      final rows = {
        for (final row in raw.whereType<Map<String, Object?>>())
          if (row['statusCode'] == 0 && row['scalarFactorCode'] == 0)
            if (DateTime.tryParse(row['refPer']?.toString() ?? '')
                case final date?)
              if (row['value'] case final num value when value.isFinite)
                date: value,
      };
      final periods = rows.keys.toList()..sort();
      final period = periods.lastOrNull;
      if (period == null) continue;
      final value = rows[period]!;
      switch (vector) {
        case 41690973:
          final previous = rows[DateTime(period.year - 1, period.month)];
          if (previous != null && previous > 0) {
            final change = 100 * (value / previous - 1);
            result.add(
              EconomyReading(
                'Inflation',
                '${change.toStringAsFixed(1)}%',
                '$_stats · Canada · All-items CPI, year over year',
                period,
              ),
            );
          }
        case 1352087861:
          result.add(
            EconomyReading(
              'Regular gasoline',
              '${value.toStringAsFixed(1)} ¢/L',
              '$_stats · Canada · Monthly retail average',
              period,
            ),
          );
        case 2062815:
          result.add(
            EconomyReading(
              'Unemployment',
              '${value.toStringAsFixed(1)}%',
              '$_stats · Canada · Age 15+, seasonally adjusted',
              period,
            ),
          );
      }
    }
    return result;
  }
}
