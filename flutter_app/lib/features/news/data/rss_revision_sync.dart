import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../settings/data/reader_settings.dart';
import 'news_sources.dart';

const _enabled = bool.fromEnvironment('QUICKIES_RSS_PUSH');
const _firebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment('QUICKIES_FIREBASE_API_KEY'),
  appId: String.fromEnvironment('QUICKIES_FIREBASE_APP_ID'),
  messagingSenderId: String.fromEnvironment('QUICKIES_FIREBASE_SENDER_ID'),
  projectId: 'quickiesnewsapp',
);

Future<bool> _initializeMessaging() async {
  if (!_enabled || _firebaseOptions.appId.isEmpty) return false;
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: _firebaseOptions);
  }
  return Firebase.app().options.projectId == _firebaseOptions.projectId;
}

Future<void> _applyRevision(
  RemoteMessage message,
  ReaderSettings settings,
  NewsSources sources,
) async {
  final country = message.data['country'];
  final revision = int.tryParse(message.data['revision']?.toString() ?? '');
  if (message.data['kind'] != 'rss_revision' ||
      !settings.setupComplete ||
      settings.needsPreparation ||
      country is! String ||
      country != settings.country ||
      revision == null ||
      revision < 1) {
    return;
  }
  await sources.noteRevision(country, revision);
  await sources.priorityRows(country);
}

@pragma('vm:entry-point')
Future<void> handleBackgroundRssRevision(RemoteMessage message) async {
  if (!await _initializeMessaging()) return;
  final store = await QuickiesStore.open(background: true);
  final client = http.Client();
  final settings = ReaderSettings(store);
  try {
    await settings.load();
    await _applyRevision(
      message, settings, NewsSources(BoundedHttp(client), rootBundle, store),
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
  RssRevisionSync(this.settings, this.sources);

  final ReaderSettings settings;
  final NewsSources sources;
  StreamSubscription<RemoteMessage>? _messages;
  Future<void> _topics = Future<void>.value();
  bool _disposed = false;
  String? _subscribed;

  Future<void> start() async {
    try {
      if (!await _initializeMessaging() || _disposed) return;
      FirebaseMessaging.onBackgroundMessage(handleBackgroundRssRevision);
      _messages = FirebaseMessaging.onMessage.listen((message) {
        unawaited(_applyRevision(message, settings, sources).onError<Object>((_, _) {}));
      });
      _subscribed = (await settings.store.get(
        Buckets.preferences, 'rss-push-topic',
      ))?.payload['country'] as String?;
      if (_disposed) return;
      settings.addListener(_syncTopic);
      _syncTopic();
    } on Exception {
      // A build without a registered Firebase app still uses the daily check.
    }
  }

  void _syncTopic() {
    _topics = _topics.then((_) async {
      if (_disposed || !settings.setupComplete) return;
      final country = settings.country;
      if (!rssCountries.containsKey(country) || _subscribed == country) return;
      final messaging = FirebaseMessaging.instance;
      if (_subscribed case final String previous) {
        await messaging.unsubscribeFromTopic('rss-$previous');
      }
      await messaging.subscribeToTopic('rss-$country');
      _subscribed = country;
      await settings.store.put(Buckets.preferences, StoredDocument(
        'rss-push-topic', {'country': country}, DateTime.now(),
      ));
    }).onError<Object>((_, _) {});
  }

  void dispose() {
    _disposed = true;
    settings.removeListener(_syncTopic);
    unawaited(_messages?.cancel());
  }
}
