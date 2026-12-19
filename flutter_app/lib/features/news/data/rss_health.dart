import 'dart:async';
import 'dart:math';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';

class RssHealth {
  RssHealth(this.store, this.http);
  final DocumentStore store;
  final BoundedHttp http;
  static const bucket = 'rss-outbox';
  static const enabled = bool.fromEnvironment('QUICKIES_RSS_REPORTS');
  static Future<void>? _ready;
  static bool _flushing = false;
  final _recent = <String, DateTime>{};
  String country = 'CA';

  void failure(String operation, String provider, Object error) {
    if (!enabled) return;
    final status = error is HttpFailure ? error.status : 0;
    final reason = switch (error) {
      TimeoutException() => 'timeout',
      HttpFailure(status: 429) => 'rate_limited',
      HttpFailure() => 'http',
      FormatException() => 'invalid',
      _ => 'unavailable',
    };
    final now = DateTime.now();
    final key = '$operation/$provider/$reason/$status';
    if (_recent[key]?.isAfter(now) ?? false) return;
    _recent.removeWhere((_, until) => !until.isAfter(now));
    _recent[key] = now.add(const Duration(minutes: 10));
    unawaited(() async {
      try {
        await enqueue(country, [], failure: {
          'operation': operation,
          'provider': provider,
          'reason': reason,
          'status': status,
        });
        await flush();
      } on Exception {
        // Diagnostics are independent of the reader and player.
      }
    }());
  }
  static Future<void> _activate() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: String.fromEnvironment('QUICKIES_FIREBASE_API_KEY'),
          appId: String.fromEnvironment('QUICKIES_FIREBASE_APP_ID'),
          messagingSenderId: String.fromEnvironment(
            'QUICKIES_FIREBASE_SENDER_ID',
          ),
          projectId: 'quickiesnewsapp',
        ),
      );
    }
    if (Firebase.app().options.projectId != 'quickiesnewsapp') {
      throw const FormatException();
    }
    await FirebaseAppCheck.instance.activate();
  }

  Future<void> enqueue(
    String country,
    List<Map<String, Object?>> events, {
    Map<String, Object?>? failure,
  }) async {
    if (!enabled || events.isEmpty && failure == null) return;
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await store.put(
      bucket,
      StoredDocument(id, {
        'batch': id,
        'country': country,
        if (failure == null) 'events': events,
        if (failure != null) 'failure': failure,
      }, DateTime.now()),
    );
    await store.prune(
      bucket,
      maxEntries: 100,
      before: DateTime.now().subtract(const Duration(days: 7)),
    );
  }

  Future<void> flush() async {
    if (!enabled || _flushing) return;
    _flushing = true;
    try {
      final pending = await store.read(bucket, limit: 16);
      if (pending.isEmpty) return;
      await (_ready ??= _activate()).timeout(const Duration(seconds: 8));
      final token = await FirebaseAppCheck.instance.getToken().timeout(
        const Duration(seconds: 6),
      );
      if (token == null) return;
      for (final row in pending.reversed) {
        await http.get(
          Uri.https(
            'us-central1-quickiesnewsapp.cloudfunctions.net',
            '/reportRssHealth',
          ),
          headers: {'X-Firebase-AppCheck': token},
          jsonQuery: {'data': row.payload},
          limit: 4096,
          deadline: const Duration(seconds: 6),
        );
        await store.delete(bucket, row.id);
      }
    } on Exception {
      _ready = null;
    } finally {
      _flushing = false;
    }
  }
}
