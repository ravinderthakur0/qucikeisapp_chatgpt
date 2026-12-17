import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('published catalogue uses a shared read and caches an enabled source', () async {
    sqfliteFfiInit();
    final QuickiesStore store = await QuickiesStore.open(factory: databaseFactoryFfi, filename: inMemoryDatabasePath);
    addTearDown(store.database.close);
    int queries = 0;
    final MockClient client = MockClient((http.Request request) async {
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/documents:runQuery'));
      final Map<String, Object?> body = jsonDecode(request.body) as Map<String, Object?>;
      final Map<String, Object?> query = body['structuredQuery']! as Map<String, Object?>;
      expect(query['limit'], 150);
      queries++;
      return http.Response(jsonEncode(<Object?>[
        <String, Object?>{'document': <String, Object?>{
          'name': 'projects/test/databases/test/documents/audio_sources/briefs_test',
          'fields': <String, Object?>{
            'kind': <String, String>{'stringValue': 'briefs'},
            'name': <String, String>{'stringValue': 'A bulletin'},
            'url': <String, String>{'stringValue': 'https://example.com/news.xml'},
            'enabled': <String, bool>{'booleanValue': true},
          },
        }},
      ]), 200);
    });
    addTearDown(client.close);
    final PublishedAudio directory = PublishedAudio(BoundedHttp(client), store);
    final List<List<SpokenShow>> results = await Future.wait(<Future<List<SpokenShow>>>[
      directory.sources(), directory.sources(),
    ]);
    expect(results.map((List<SpokenShow> shows) => shows.single.title), <String>['A bulletin', 'A bulletin']);
    expect((await directory.sources()).single.briefing, isTrue);
    expect(queries, 1);
  });
}
