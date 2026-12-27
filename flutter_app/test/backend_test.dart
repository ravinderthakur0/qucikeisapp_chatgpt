import 'source_fixtures.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/news/data/published_reader.dart';
import 'package:quickies/features/news/data/rss_health.dart';
import 'package:quickies/features/news/data/rss_revision_sync.dart';
import 'package:quickies/features/settings/data/backend_diagnostics.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late QuickiesStore db;
  setUp(() async {
    db = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(db.database.close);
  });

  test('optional missing editorial coalesces requests and preserves the cache', () async {
    final cached = DateTime.now().subtract(const Duration(hours: 1));
    await db.put(Buckets.providerCache, StoredDocument(
      'published-reader:editorial', {'adFrequency': 9}, cached,
    ));
    var reads = 0;
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/public_config/editorial'));
      reads++;
      return http.Response('', 404);
    });
    addTearDown(client.close);
    final reader = PublishedReader(BoundedHttp(client), db);
    final results = await Future.wait([reader.editorial(), reader.editorial()]);
    expect(results.map((row) => row['adFrequency']), [9, 9]);
    expect((await reader.editorial())['adFrequency'], 9);
    expect(reads, 1);
    expect((await db.get(Buckets.providerCache, 'published-reader:editorial'))
        ?.updatedAt.millisecondsSinceEpoch, cached.millisecondsSinceEpoch);
  });

  test('country hints refresh one catalogue, reject stale data and recover offline', () async {
    final prefs = ReaderSettings(db);
    addTearDown(prefs.dispose);
    await prefs.saveSetup(
      const NewsRegion('NS', 'Nova Scotia', 'CA'),
      ['World'],
      [],
      null,
      selectAll: true,
      sources:{'imports':[{...feed('https://example.org/rss','Science'),'pack':'example'}]},
    );
    await prefs.finishPreparation([]);
    var server = 2, reads = 0;
    final client = MockClient((r) async {
      if (r.url.path == '/health') {
        return http.Response('{"status":"importing"}', 503);
      }
      if (r.url.path == '/v1/weather') {
        return http.Response('{"properties":{"timeseries":[{}]}}', 200);
      }
      if (r.url.path == '/v1/search') {
        return http.Response('{"items":[{}]}', 200);
      }
      expect(r.url.path, endsWith('/public_config/rss-CA'));
      reads++;
      if (server == 0) return http.Response('', 503);
      final row = {
        'url': 'https://example.org/rss',
        'category': 'Science',
        'publisher': 'Publisher',
        'province': '',
        'city': '',
        'country': 'CA',
        'grade': 'A',
        'usagePermission': 'approved',
      };
      return http.Response(
        jsonEncode({
          'fields': {
            'revision': {'integerValue': '$server'},
            if (r.url.query.isEmpty)
              'sources': {
                'arrayValue': {
                  'values': [
                    {
                      'mapValue': {
                        'fields': {
                          for (final e in row.entries)
                            e.key: {'stringValue': e.value},
                          'low': {'booleanValue': false},
                          'enabled': {'booleanValue': true},
                        },
                      },
                    },
                  ],
                },
              },
          },
        }),
        200,
      );
    });
    addTearDown(client.close);
    final sources = NewsSources(
      BoundedHttp(client),
      rootBundle,
      db,
      requireApproved: true,
    )..onCatalogue = prefs.updateCatalogue;
    Future<bool> hint(String country, int rev) => applyRevision(
      {'kind': 'rss_revision', 'country': country, 'revision': '$rev'},
      prefs,
      sources,
    );
    expect(await hint('IN', 2), isFalse);
    expect(await hint('CA', 2), isTrue);
    expect(await hint('CA', 2), isFalse);
    expect(await hint('CA', 1), isFalse);
    expect(reads, 1);
    expect(prefs.categories, ['My Feed', 'Science']);
    server = 0;
    expect(await hint('CA', 3), isFalse);
    expect(await sources.localRevision('CA'), 2);
    expect(prefs.categories, ['My Feed', 'Science']);
    server = 3;
    final next = NewsSources(BoundedHttp(client), rootBundle, db);
    await next.priorityRows('CA');
    expect(await next.localRevision('CA'), 3);
    final report = await backendReport(prefs, next);
    expect(report, contains('1 active'));
    expect(report, contains('server revision 3'));
    expect(report, contains('HTTP 503'));
    expect(report, contains('Weather · OK'));
    expect(report, isNot(contains('example.org')));
    expect(report, isNot(contains('Nova Scotia')));
    final before = reads;
    expect(await applyRevision({
      'kind': 'rss_revision', 'country': 'CA', 'revision': '4',
      'patch': jsonEncode({'base': 3, 'start': 0, 'remove': 1, 'rows': []}),
    }, prefs, next), isTrue);
    expect(next.allowsArticle('CA', 'rss-CA:https://example.org/rss'), isFalse);
    expect(reads, before);
  });

  test('daily failures aggregate, retry the same receipt and clear only after acknowledgement', () async {
    var attempts = 0;
    String? receipt;
    final client = MockClient((r) async {
      expect(r.headers['X-Firebase-AppCheck'], 'fixture');
      final body = jsonDecode(r.body) as Map;
      final summary = (body['data'] as Map)['summary'] as Map;
      receipt ??= summary['batch'] as String;
      expect(summary['batch'], receipt);
      final entries = summary['entries'] as List;
      expect(entries, hasLength(3));
      expect(
        entries.whereType<Map>().firstWhere(
          (e) => e['provider'] == 'radio_stream',
        )['count'],
        2,
      );
      expect(r.body, isNot(contains('quality')));
      return http.Response(
        ++attempts == 1 ? '{"result":{"ok":false}}' : '{"result":{"ok":true}}',
        200,
      );
    });
    addTearDown(client.close);
    final health = RssHealth(db, BoundedHttp(client));
    await health.enqueue('CA', [
      for (var i = 0; i < 2; i++)
        {
          'operation': 'playback',
          'provider': 'radio_stream',
          'reason': 'timeout',
          'status': 0,
        },
      {
        'operation': 'podcast_feed',
        'provider': 'podcast_publisher',
        'reason': 'invalid',
        'status': 0,
      },
      {
        'url': 'https://example.org/rss',
        'status': 503,
        'reason': 'http',
        'received': 0,
      },
    ]);
    final day = (await db.read(RssHealth.bucket)).single;
    await expectLater(health.sendDay(day, 'fixture'), throwsFormatException);
    expect(await db.read(RssHealth.bucket), hasLength(1));
    await health.sendDay(day, 'fixture');
    expect(await db.read(RssHealth.bucket), isEmpty);
  });
}
