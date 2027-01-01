import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../settings/data/reader_settings.dart';
import 'news_sources.dart';
import 'rss_health.dart';

const rssPushEnabled = bool.fromEnvironment('QUICKIES_RSS_PUSH');

Future<bool> applyRevision(
  Map<String, dynamic> data,
  ReaderSettings settings,
  NewsSources sources,
) async {
  final country = data['country'];
  final revision = int.tryParse(data['revision']?.toString() ?? '');
  if (data['kind'] != 'rss_revision' ||
      !settings.setupComplete ||
      country is! String ||
      !rssCountries.containsKey(country) ||
      country != settings.country ||
      revision == null ||
      revision < 1 ||
      await sources.localRevision(country) >= revision) {
    return false;
  }
  await sources.noteRevision(country, revision);
  if (data['patch'] case final String patch) {
    await sources.applyPatch(country, revision, patch);
  }
  await sources.priorityRows(country);
  // A request that predates this notification may have won the coalescing race.
  // The persisted revision hint lets the next refresh finish offline work.
  return settings.country == country &&
      await sources.localRevision(country) >= revision;
}

@pragma('vm:entry-point')
Future<void> handleBackgroundRssRevision(RemoteMessage message) async {
  if (!rssPushEnabled || !RssHealth.configured) return;
  final QuickiesStore store;
  try {
    await RssHealth.initialize();
    store = await QuickiesStore.open(background: true)
        .timeout(const Duration(seconds: 8));
  } on Object {
    return;
  }
  final client = http.Client();
  final settings = ReaderSettings(store);
  try {
    await settings.load(newsOnly: true);
    await applyRevision(
      message.data,
      settings,
      NewsSources(BoundedHttp(client), rootBundle, store),
    );
  } on Exception {
    // The next reader refresh can use the daily revision fallback.
  } finally {
    settings.dispose();
    client.close();
    await store.database.close();
  }
}

class RssRevisionSync {
  RssRevisionSync(this.settings, this.sources, this.onChanged);

  final ReaderSettings settings;
  final NewsSources sources;
  final void Function() onChanged;
  StreamSubscription<RemoteMessage>? _messages;
  StreamSubscription<String>? _registrations;
  Future<void> _topics = Future<void>.value();
  bool _disposed = false;
  bool _starting = false;
  String? _subscribed;
  bool _renew = true;

  Future<void> start() async {
    if (_disposed ||
        _starting ||
        _messages != null ||
        !rssPushEnabled ||
        !RssHealth.configured) {
      return;
    }
    _starting = true;
    try {
      await RssHealth.initialize();
      FirebaseMessaging.onBackgroundMessage(handleBackgroundRssRevision);
      final previous = await settings.store.get(
        Buckets.preferences,
        'rss-push-topic',
      );
      if (_disposed) return;
      _subscribed = previous?.payload['country'] as String?;
      _messages = FirebaseMessaging.onMessage.listen((message) {
        unawaited(_receive(message.data).onError<Object>((_, _) {}));
      });
      _registrations = FirebaseMessaging.instance.onRegistered.listen((_) {
        _syncTopic(renew: true);
      }, onError: (Object _) {});
      settings.addListener(_syncTopic);
      _syncTopic(renew: true);
    } on Object catch (error, stack) {
      tech.event(Op.firebase, error: error, stack: stack);
      // Registration can be retried on resume without blocking the reader.
    } finally {
      _starting = false;
    }
  }

  Future<void> _receive(Map<String, dynamic> data) async {
    if (await applyRevision(data, settings, sources) && !_disposed) {
      if (!_disposed && !settings.needsPreparation) onChanged();
    }
  }

  // A background isolate may already have updated SQLite. Reapply the cached
  // catalogue on resume and let the existing daily TTL decide network access.
  Future<void> resume() async {
    if (_disposed) return;
    if (_messages == null) {
      unawaited(start());
    } else {
      _syncTopic();
    }
    if (!settings.setupComplete || settings.needsPreparation) return;
    final country = settings.country;
    final before = sources.observedRevision(country);
    await tech.run(Op.sync, () => sources.priorityRows(country));
    final current = sources.observedRevision(country);
    if (_disposed || country != settings.country) return;
    if (current > before) onChanged();
  }

  void _syncTopic({bool renew = false}) {
    _topics = _topics
        .then((_) async {
          if (_disposed || !settings.setupComplete) return;
          final country = settings.country;
          if (!rssCountries.containsKey(country) ||
              !_renew && !renew && _subscribed == country) {
            return;
          }
          final messaging = FirebaseMessaging.instance;
          const wait = Duration(seconds: 8);
          if (Platform.isIOS &&
              await messaging.getAPNSToken().timeout(wait) == null) {
            return;
          }
          final previous = _subscribed;
          if (previous != null &&
              previous != country &&
              rssCountries.containsKey(previous)) {
            await messaging.unsubscribeFromTopic('rss-$previous').timeout(wait);
            _subscribed = null;
          }
          if (_disposed || settings.country != country) return;
          await messaging.subscribeToTopic('rss-$country').timeout(wait);
          _subscribed = country;
          _renew = false;
          if (previous != country) {
            await settings.store.put(
              Buckets.preferences,
              StoredDocument('rss-push-topic', {
                'country': country,
              }, DateTime.now()),
            );
          }
        })
        .onError<Object>((error, stack) { tech.event(Op.firebase, error: error, stack: stack); });
  }

  void dispose() {
    _disposed = true;
    settings.removeListener(_syncTopic);
    unawaited(_messages?.cancel());
    unawaited(_registrations?.cancel());
  }
}
