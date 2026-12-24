import 'dart:convert';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../audio/data/remote_audio_catalogue.dart';
import '../../daily/data/daily_repository.dart';
import '../../news/data/news_sources.dart';
import '../../news/data/rss_health.dart';
import '../../news/data/rss_revision_sync.dart';
import 'reader_settings.dart';

// Explicit, read-only checks. No GPS, stream URLs, account data or tokens in exports.
Future<String> backendReport(
  ReaderSettings settings,
  NewsSources sources,
) async {
  final code = settings.country;
  final db = settings.store;
  final selection = NewsSelection(
    country: code,
    scoped: true,
    province: settings.regionLabel,
    region: settings.region,
    cities: settings.cities,
    categories: settings.categories,
  );
  Future<String> check(String name, Future<String> Function() read) async {
    try {
      return '$name · ${await read().timeout(const Duration(seconds: 15))}';
    } on HttpFailure catch (error) {
      return '$name · HTTP ${error.status}';
    } on Object {
      return '$name · unavailable';
    }
  }

  Future<Map> readJson(Uri url) async {
    final reply = await sources.http.get(
      url,
      limit: 600000,
      deadline: const Duration(seconds: 6),
    );
    return jsonDecode(utf8.decode(reply.bytes)) as Map;
  }

  final audio = Uri.parse(RemoteAudioCatalogue.endpoint);
  String? token;
  final checks = await Future.wait([
    check('Local catalogue', () async {
      final row = await db.get(
        Buckets.providerCache,
        'published-news:rss-$code',
      );
      final revision = row?.payload['revision'] ?? 'bundled';
      final rows = await sources.priorityRows(code, localOnly: true);
      final scoped = rows.where((r) => NewsSources.eligible(r, selection));
      final active = scoped
          .where((r) => selection.categories.contains(r['category']))
          .length;
      return 'revision $revision · $active active / ${scoped.length} applicable / ${rows.length} approved'
          '\nLast server check · ${row?.updatedAt.toUtc().toIso8601String() ?? 'none'}';
    }),
    check('Firebase / Firestore', () async {
      final revision = await sources.serverRevision(code);
      return revision == null
          ? 'no server revision'
          : 'server revision $revision';
    }),
    check('Silent updates', () async {
      if (!rssPushEnabled || !RssHealth.configured) return 'not configured';
      final topic = await db.get(Buckets.preferences, 'rss-push-topic');
      return topic?.payload['country'] == code
          ? 'topic saved for $code'
          : 'subscription pending';
    }),
    check('App Check', () async {
      if (!RssHealth.configured) return 'not configured';
      token = await RssHealth.appCheckToken();
      return token == null ? 'no attestation' : 'token obtained';
    }),
    check('Reports', () async {
      var pending = 0, failures = 0;
      for (final row in await db.read(RssHealth.bucket, limit: 180)) {
        final entries = row.payload['entries'];
        if (entries is! Map || entries.isEmpty) continue;
        pending++;
        for (final entry in entries.values.whereType<Map>()) {
          if (entry['reason'] != '' && entry['count'] is int) {
            failures += entry['count'] as int;
          }
        }
      }
      return '$pending pending daily summaries · $failures failures';
    }),
    check('Cloudflare D1', () async {
      final body = await readJson(audio.resolve('/health'));
      return body['status'] == 'ok' && body['records'] is int
          ? '${body['records']} records'
          : 'not ready';
    }),
    for (final kind in ['radio', 'podcast', 'brief'])
      check('Audio search / $kind', () async {
        final body = await readJson(
          audio.replace(queryParameters: {'kind': kind, 'limit': '1'}),
        );
        if (body['complete'] == false) return 'partial catalogue';
        return body['items'] is List && (body['items'] as List).isNotEmpty
            ? 'OK'
            : 'no results';
      }),
    check('Weather', () async {
      final body = await readJson(
        Uri.parse(DailyRepository.weatherProxy)
            .replace(queryParameters: {'lat': '-33.87', 'lon': '151.21'}),
      );
      final properties = body['properties'];
      return properties is Map &&
              properties['timeseries'] is List &&
              (properties['timeseries'] as List).isNotEmpty
          ? 'OK'
          : 'no forecast';
    }),
  ]);
  checks.add(
    await check('Upload service', () async {
      if (!RssHealth.enabled) return 'disabled';
      if (token == null) return 'requires App Check';
      final response = await sources.http.get(
        Uri.parse(RssHealth.reporter),
        headers: {'X-Firebase-AppCheck': token!},
        jsonQuery: {
          'data': {'diagnostic': true},
        },
        limit: 4096,
        deadline: const Duration(seconds: 6),
      );
      final body = jsonDecode(utf8.decode(response.bytes)) as Map;
      final result = body['result'];
      return result is Map && result['diagnostic'] == true
          ? 'verified'
          : 'unverified';
    }),
  );
  return [
    'Quickies · $code · ${DateTime.now().toUtc().toIso8601String()}',
    ...checks,
  ].join('\n');
}
