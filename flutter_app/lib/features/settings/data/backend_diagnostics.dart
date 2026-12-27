import 'package:quickies/core/data/technical_log.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:package_info_plus/package_info_plus.dart';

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
  NewsSources sources, {
  List<int>? counts,
}) async {
  final code = settings.country;
  final db = settings.store;
  final selection = NewsSelection(
          chosenUrls: settings.chosenFor(settings.country),
          imports: settings.importsFor(settings.country),
          revision: settings.rssRevision,
    country: code,
    scoped: true,
    province: settings.regionLabel,
    region: settings.region,
    cities: settings.cities,
    categories: settings.categories,
  );
  Future<String> check(String name, Future<String> Function() read) async {
    final watch = Stopwatch()..start();
    String result;
    try {
      result = await tech.run(
        Op.diagnostics,
        () => read().timeout(const Duration(seconds: 15)),
      );
    } on HttpFailure catch (error) {
      result = 'HTTP ${error.status}';
    } on Object {
      result = 'unavailable';
    }
    return '$name · $result · ${watch.elapsedMilliseconds} ms';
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
      final revision = row?.payload['revision'];
      final cached = row?.payload['sources'];
      if (counts != null) {
        counts[0] = revision is int ? revision : 0;
        counts[1] = cached is List ? cached.length : 0;
      }
      final rows = await sources.priorityRows(code, localOnly: true);
      final scoped = rows.where((r) => NewsSources.eligible(r, selection));
      final national = scoped.where((r) => r['category'] != 'Local').length;
      final regional = scoped.where((r) => r['category'] == 'Local' && r['city'] == '').length;
      final city = scoped.length - national - regional;
      final active = sources.effectiveRows(rows, selection).where((r)=>NewsSources.eligible(r, selection))
          .where((r) => selection.categories.contains(r['category']))
          .length;
      return 'revision ${revision is int ? revision : "not cached"} · ${cached is List ? cached.length : 0} cached · $active active imports\nFirebase policy · ${scoped.length} applicable / ${rows.length} approved'
          '\nApplicable feeds · $national national · $regional regional · $city city'
          '\nLast server check · ${row?.updatedAt.toUtc().toIso8601String() ?? 'none'}';
    }),
    check('Firebase / Firestore', () async {
      final reply = await sources.http.get(
        Uri.parse('${NewsSources.firestoreRoot}/public_config/rss-$code'),
        limit: 1024 * 1024,
        deadline: const Duration(seconds: 6),
      );
      final fields = firestoreFields(
        asMap(jsonDecode(utf8.decode(reply.bytes)))['fields'],
      );
      final revision = fields['revision'];
      final feeds = fields['sources'];
      if (revision is! int || feeds is! List) return 'invalid server catalogue';
      if (counts != null) {
        counts[2] = revision;
        counts[3] = feeds.length;
      }
      return 'server revision $revision · ${feeds.length} feeds';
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
        if (body['complete'] == false) {
          final rows = body['items'];
          return rows is List && rows.isNotEmpty ? 'partial catalogue · results available'
              : 'partial catalogue · no results';
        }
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
  final recent = await tech.recent();
  return [
    'Quickies · $code · ${DateTime.now().toUtc().toIso8601String()}',
    ...checks,
    'Recent sync passes',
    ...recent.where((row) => row['operation'] == 'sync').take(6).map(jsonEncode),
    'Recent failures',
    ...recent.where((row) => row['result'] != 'ok').take(25).map(jsonEncode),
    if (tech.detailed) ...[
      'Recent operations',
      ...recent.where((row) => row['result'] == 'ok').take(30).map(jsonEncode),
    ],
  ].join('\n');
}

// The existing weekly uploader remains independent. A manual send contains
// only typed counters, never the clipboard text, stack frames or configuration.
class ManualReport {
  ManualReport(this.store, this.http);
  final DocumentStore store;
  final BoundedHttp http;
  final counts = List<int>.filled(4, 0);
  static const key = 'manual-diagnostic';
  static bool _sending = false;
  DateTime? last;

  Future<StoredDocument?> load() async {
    final doc = await store.get(Buckets.preferences, key);
    final time = doc?.payload['last'];
    if (time is int) last = DateTime.fromMillisecondsSinceEpoch(time);
    return doc;
  }

  String _id() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<String> send() async {
    if (_sending) return 'Submission in progress.';
    if (!RssHealth.enabled ||
        !RssHealth.configured ||
        Uri.parse(RssHealth.reporter).scheme != 'https') {
      return 'Report submission is not configured for this build.';
    }
    _sending = true;
    try {
      final prior = await load();
      if (last != null &&
          DateTime.now().difference(last!) < const Duration(days: 1)) {
        return 'One report is allowed every 24 hours.';
      }
      final install = prior?.payload['install'] ?? _id();
      final receipt = prior?.payload['receipt'] ?? _id();
      final pending = {
        'install': install,
        'receipt': receipt,
        'last': last?.millisecondsSinceEpoch,
      };
      await store.put(
        Buckets.preferences,
        StoredDocument(key, pending, DateTime.now()),
      );
      final rows = await tech.recent();
      final events = [
        for (final row in [
          ...rows.where((row) => row['result'] != 'ok').take(40),
          ...rows.where((row) => row['result'] == 'ok'),
        ].take(60))
          [
            row['operation'],
            row['source'],
            row['result'],
            row['count'],
            (row['maxMs'] as int).clamp(0, 3600000),
            row['status'] ?? 0,
            row['attempt'] ?? 0,
            DateTime.now()
                .difference(DateTime.parse(row['utc'] as String))
                .inSeconds
                .clamp(0, 604800),
          ],
        if (rows.isEmpty) ['diagnostics', 'device', 'ok', 1, 0, 0, 0, 0],
      ];
      final time = await tech.run(
        Op.submission,
        () => _submit({
          'install': install,
          'receipt': receipt,
          'catalogue': counts,
          'events': events,
        }),
        source: Origin.internet,
      );
      last = DateTime.fromMillisecondsSinceEpoch(time);
      await store.put(
        Buckets.preferences,
        StoredDocument(key, {'install': install, 'last': time}, DateTime.now()),
      );
      return 'Report received by Quickies.';
    } on Object catch (error, stack) {
      tech.event(Op.submission, error: error, stack: stack);
      return 'Submission not confirmed. Please try later.';
    } finally {
      _sending = false;
    }
  }

  Future<int> _submit(Map<String, Object> data) async {
    final token = await RssHealth.appCheckToken();
    if (token == null || token.isEmpty) {
      throw StateError('Attestation unavailable');
    }
    final headers = {'X-Firebase-AppCheck': token};
    final package = await PackageInfo.fromPlatform();
    final signature = package.buildSignature.replaceAll(':', '');
    final appHeaders = <String, String>{
      if (Platform.isAndroid) ...{
        'X-Android-Package': package.packageName,
        'X-Android-Cert': signature,
      },
      if (Platform.isIOS) 'X-Ios-Bundle-Identifier': package.packageName,
    };
    if (Platform.isAndroid && !RegExp(r'^[0-9A-Fa-f]{40}$').hasMatch(signature)) {
      throw StateError('Android signing identity unavailable');
    }
    // Create a short-lived identity only when the reader selects Send.
    // Platform identity headers are sent exclusively to Firebase Auth.
    Future<HttpPayload> auth(String action, Map<String, Object> body) =>
        http.get(
          Uri.https('identitytoolkit.googleapis.com', '/v1/accounts:$action', {
            'key': RssHealth.options.apiKey,
          }),
          headers: {...headers, ...appHeaders},
          jsonQuery: body,
          limit: 16384,
          deadline: const Duration(seconds: 8),
        );
    final session = await auth('signUp', {'returnSecureToken': true});
    final id = asMap(jsonDecode(utf8.decode(session.bytes)))['idToken'];
    if (id is! String || id.isEmpty) {
      throw StateError('Authentication unavailable');
    }
    try {
      final response = await http.get(
        Uri.parse(RssHealth.reporter),
        headers: {...headers, 'Authorization': 'Bearer $id'},
        jsonQuery: {
          'data': {'manual': data},
        },
        limit: 4096,
        deadline: const Duration(seconds: 10),
      );
      final result = asMap(
        asMap(jsonDecode(utf8.decode(response.bytes)))['result'],
      );
      final time = result['received'];
      if (result['ok'] != true || time is! int || time <= 0) {
        throw const FormatException();
      }
      return time;
    } finally {
      try {
        await auth('delete', {'idToken': id});
      } on Object catch (error, stack) {
        tech.event(Op.authentication, error: error, stack: stack);
      }
    }
  }
}
