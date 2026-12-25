import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' show ClientException;

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';

class RssHealth {
  RssHealth(this.store, this.http);
  final DocumentStore store;
  final BoundedHttp http;
  static const bucket = 'client-health-daily';
  static const enabled = bool.fromEnvironment('QUICKIES_RSS_REPORTS');
  static const reporter = String.fromEnvironment(
    'QUICKIES_RSS_REPORT_URL',
    defaultValue: 'https://us-central1-quickiesnewsapp.cloudfunctions.net/reportRssHealth',
  );
  static const options = FirebaseOptions(
    apiKey: String.fromEnvironment('QUICKIES_FIREBASE_API_KEY'),
    appId: String.fromEnvironment('QUICKIES_FIREBASE_APP_ID'),
    messagingSenderId: String.fromEnvironment('QUICKIES_FIREBASE_SENDER_ID'),
    projectId: 'quickiesnewsapp',
    storageBucket: 'quickiesnewsapp.firebasestorage.app',
    iosBundleId: 'online.quickies.migration.quickies',
  );
  static bool get configured => options.appId.isNotEmpty &&
      options.apiKey.isNotEmpty && options.messagingSenderId.isNotEmpty;
  static Future<void>? _initializing;
  static Future<void>? _ready;
  static bool _flushing = false;
  static DateTime? _nextAttempt;
  Future<void> _writes = Future<void>.value();
  String country = 'CA';

  void success(String operation, String provider) {
    _record(operation, provider, '', 0);
  }

  void failure(String operation, String provider, Object error) {
    tech.event(switch (operation) {
      'playback' => Op.playback,
      'rss_sync' => Op.sync,
      _ => Op.audioSearch,
    }, error: error, source: Origin.internet);
    if (error is SocketException || error is ClientException) return;
    final status = error is HttpFailure ? error.status : 0;
    final reason = switch (error) {
      TimeoutException() => 'timeout',
      HttpFailure(status: 429) => 'rate_limited',
      HttpFailure() => 'http',
      FormatException() => 'invalid',
      _ => 'unavailable',
    };
    _record(operation, provider, reason, status);
  }

  void _record(String operation, String provider, String reason, int status) {
    unawaited(enqueue(country, [
      {'operation': operation, 'provider': provider, 'reason': reason, 'status': status},
    ]).onError<Object>((_, _) {}));
  }

  static Future<String?> appCheckToken() async {
    try {
      await (_ready ??= _activate()).timeout(const Duration(seconds: 8));
      return await FirebaseAppCheck.instance.getToken().timeout(const Duration(seconds: 6));
    } on Object catch (error, stack) {
      tech.event(Op.firebase, error: error, stack: stack);
      _ready = null;
      rethrow;
    }
  }

  static Future<void> initialize() => _initializing ??= _initialize()
      .timeout(const Duration(seconds: 8)).onError<Object>((error, trace) {
    _initializing = null;
    Error.throwWithStackTrace(error, trace);
  });

  static Future<void> _initialize() async {
    if (!configured) throw const FormatException('Missing app registration');
    final package = (await PackageInfo.fromPlatform()).packageName;
    final expectedId = switch (package) {
      'online.quickies.migration.quickies.finaltest' when Platform.isAndroid =>
        '1:493413811669:android:efbc492a9ff9804f9fa95c',
      'com.aistudio.quickiesnews.krxvpz' when Platform.isAndroid =>
        '1:493413811669:android:4bd777fd72453c8d9fa95c',
      'online.quickies.migration.quickies' when Platform.isIOS =>
        '1:493413811669:ios:954815466199b1f19fa95c',
      _ => null,
    };
    if (options.appId != expectedId) {
      throw const FormatException('Firebase registration does not match the installed app');
    }
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
    final current = Firebase.app().options;
    if (current.projectId != options.projectId || current.appId != options.appId) {
      throw const FormatException('Unexpected app registration');
    }
  }

  static Future<void> _activate() async {
    await initialize();
    await FirebaseAppCheck.instance.activate(
      providerAndroid: const AndroidPlayIntegrityProvider(),
      providerApple: const AppleDeviceCheckProvider(),
    );
  }

  Future<void> enqueue(
    String country,
    List<Map<String, Object?>> events,
  ) {
    final utc = DateTime.now().toUtc();
    final day = utc.toIso8601String().substring(0, 10);
    final id = '$day:$country';
    final additions = <String, Map<String, Object?>>{};
    for (final event in events) {
      final rawReason = event['reason'] as String? ?? '';
      final reason = rawReason == 'image_unavailable' ? 'unavailable' : rawReason;
      if (reason == 'network') continue;
      final operation = event['operation'] ?? 'rss_feed';
      final provider = event['provider'] ?? 'publisher';
      final status = event['status'] ?? 0;
      final source = event['url'] ?? '';
      if (source is! String || source.length > 2000) continue;
      final key = '$operation|$provider|$status|$reason|$source';
      final count = additions[key]?['count'] as int? ?? 0;
      additions[key] = {
        'operation': operation, 'provider': provider, 'reason': reason,
        if (operation == 'rss_feed' && reason == '') 'successUtc': utc.millisecondsSinceEpoch,
        'status': status, if (source != '') 'source': source, 'count': count + 1,
      };
    }
    final feeds = events.where((e) => e['url'] is String && e['received'] is int);
    if (additions.isEmpty && feeds.isEmpty) return Future<void>.value();
    Map<String, Object?> merge(Map<String, Object?>? before) {
      final entries = Map<String, Object?>.from(before?['entries'] as Map? ?? {});
      for (final row in additions.entries) {
        final count = (entries[row.key] as Map?)?['count'] as int? ?? 0;
        if (count == 0 && entries.length >= 2000) continue;
        entries[row.key] = {
          ...row.value,
          'count': (count + (row.value['count'] as int)).clamp(0, 120000),
        };
      }
      // The upload contract reads only entries. Keep quality counters local,
      // on the same daily receipt with the same retention and write queue.
      final quality = Map<String, Object?>.from(before?['quality'] as Map? ?? {});
      for (final event in feeds) {
        final key = sha256.convert(utf8.encode(event['url']! as String)).toString();
        if (quality.length >= 1000 && !quality.containsKey(key)) continue;
        final counts = Map<String, Object?>.from(quality[key] as Map? ?? {});
        void add(String name, int value) {
          counts[name] = ((counts[name] as int? ?? 0) + value).clamp(0, 9999999);
        }
        for (final name in const ['received', 'accepted', 'imageRejected',
            'invalidHeadlines', 'shortDescriptions', 'duplicates']) {
          add(name, event[name] as int? ?? 0);
        }
        final reason = event['reason'];
        add('parseFailures', reason == 'invalid' ? 1 : 0);
        add('requestFailures', const {'network', 'timeout', 'http', 'blocked', 'rate_limited'}
            .contains(reason) ? 1 : 0);
        if (reason == '') counts['lastSuccessUtc'] = utc.millisecondsSinceEpoch;
        quality[key] = counts;
      }
      return {
        if (quality.isNotEmpty) 'quality': quality,
        'day': day, 'country': country,
        'receipt': before?['receipt'] ?? _id(), 'entries': entries,
      };
    }

    final write = _writes.then((_) async {
      final db = store;
      if (db is QuickiesStore) {
        await db.updateDocument(bucket, id, merge);
      } else {
        final previous = await db.get(bucket, id);
        await db.put(bucket, StoredDocument(id, merge(previous?.payload), utc));
      }
    });
    _writes = write.onError<Object>((_, _) {});
    return write;
  }

  static String _id() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> flush() async {
    if (_flushing || (_nextAttempt?.isAfter(DateTime.now()) ?? false)) return;
    _flushing = true;
    _nextAttempt = DateTime.now().add(const Duration(hours: 6));
    try {
      final now = DateTime.now().toUtc();
      final monday = DateTime.utc(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - DateTime.monday));
      final boundary = monday.toIso8601String().substring(0, 10);
      await store.prune(bucket, maxEntries: 180, before: now.subtract(const Duration(days: 28)));
      if (!enabled || !configured || Uri.tryParse(reporter)?.scheme != 'https') return;
      await _writes;
      final pending = (await store.read(bucket, limit: 180)).where(
        (row) => row.payload['day'] is String && row.payload['entries'] is Map &&
            (row.payload['entries']! as Map).isNotEmpty &&
            (row.payload['day']! as String).compareTo(boundary) < 0,
      ).toList();
      if (pending.isEmpty) return;
      final token = await appCheckToken();
      if (token == null) return;
      for (final row in pending.reversed) {
        await tech.run(Op.weekly, () => sendDay(row, token), source: Origin.internet);
      }
    } on Object catch (error, stack) {
      tech.event(Op.firebase, error: error, stack: stack);
      _ready = null;
    } finally {
      _flushing = false;
    }
  }

  // A failed acknowledgement leaves the original receipt and chunk order intact.
  Future<void> sendDay(StoredDocument row, String token) async {
    final entries = (row.payload['entries']! as Map).entries.toList()
      ..sort((a, b) => (a.key as String).compareTo(b.key as String));
    for (var i = 0; i < entries.length; i += 25) {
      final response = await http.get(
        Uri.parse(reporter),
        headers: {'X-Firebase-AppCheck': token},
        jsonQuery: {'data': {'summary': {
          'country': row.payload['country'],
          'day': row.payload['day'],
          'batch': "${row.payload['receipt']}-${i ~/ 25}",
          'entries': entries.skip(i).take(25).map((entry) => entry.value).toList(),
        }}},
        limit: 4096,
        deadline: const Duration(seconds: 6),
      );
      final acknowledgement = jsonDecode(utf8.decode(response.bytes));
      final result = acknowledgement is Map ? acknowledgement['result'] : null;
      if (result is! Map || result['ok'] != true) {
        throw const FormatException('The reporting endpoint did not acknowledge the batch');
      }
    }
    await store.delete(bucket, row.id);
  }
}
