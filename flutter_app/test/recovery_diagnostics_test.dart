import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/data/technical_log.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/data/radio_directory.dart';
import 'package:quickies/features/audio/data/spoken_directory.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';

class _Storage extends Fake implements DocumentStore {
  StoredDocument? reader;
  bool locked = true;

  @override
  Future<StoredDocument?> get(String bucket, String id) async {
    if (locked) throw StateError('busy');
    return reader;
  }

  @override
  Future<List<StoredDocument>> read(String bucket, {int? limit}) async =>
      throw StateError('busy');

  @override
  Future<void> put(String bucket, StoredDocument document) async {
    if (locked) throw StateError('busy');
    reader = document;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('offline catalogue and repeated global audio loads survive failed SQLite reads', () async {
    final storage = _Storage();
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('', 503);
    });
    addTearDown(client.close);
    final network = BoundedHttp(client);
    final sources = NewsSources(
      network,
      rootBundle,
      storage,
      requireApproved: true,
    );
    expect(await sources.priorityRows('CA', localOnly: true), isNotEmpty);
    final published = PublishedAudio(network, storage);
    final radio = RadioDirectory(network, storage, rootBundle, published)
      ..localRevision = 1;
    final spoken = SpokenDirectory(network, storage, rootBundle, published);
    for (final country in ['CA', 'IN', 'NZ', 'CA']) {
      expect(
        (await radio.search(RadioFilter(country: country), 0)).stations,
        isNotEmpty,
      );
      for (final brief in [true, false]) {
        final page = await spoken.searchPage(
          '',
          briefings: brief,
          country: country,
        );
        expect(page.shows, isNotEmpty);
      }
    }
    expect(requests, 0);
    expect(await sources.priorityRows('CA'), isNotEmpty);
    expect(requests, 1);
  });

  test(
    'failed and overlapping settings writes retain the last prepared selection',
    () async {
      final storage = _Storage()..locked = false;
      final settings = ReaderSettings(storage);
      addTearDown(settings.dispose);
      const ca = NewsRegion('NS', 'Nova Scotia', 'CA');
      const au = NewsRegion('AU-NSW', 'New South Wales', 'AU');
      await settings.saveSetup(ca, ['World'], [], null);
      await settings.finishPreparation(['World']);
      storage.locked = true;
      await expectLater(
        settings.saveSetup(au, ['Local'], [], null),
        throwsStateError,
      );
      expect(settings.country, 'CA');
      storage.locked = false;
      final revision = settings.rssRevision;
      await Future.wait([
        settings.saveSetup(au, ['Local'], [], null),
        settings.finishPreparation([], revision: revision),
        settings.setDarkReading(true),
      ]);
      final resumed = ReaderSettings(storage);
      addTearDown(resumed.dispose);
      await resumed.load();
      expect(resumed.needsPreparation, isTrue);
      expect(resumed.country, 'AU');
      expect(resumed.categories, ['My Feed', 'Local']);
      await resumed.restoreSetup();
      expect(resumed.country, 'CA');
      expect(resumed.darkReading, isTrue);
      expect(resumed.categories, ['My Feed', 'World']);
      expect(resumed.needsPreparation, isFalse);
    },
  );

  test(
    'bounded logs aggregate, redact, retain errors and expire old files',
    () async {
      final dir = await Directory.systemTemp.createTemp('diagnostics');
      addTearDown(() => dir.delete(recursive: true));
      final expired = File('${dir.path}/1');
      await expired.writeAsString('expired');
      final log = TechnicalLog();
      await log.start(directory: dir);
      await log.setDetailed(false);
      log.event(Op.navigation);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          log.run<void>(Op.audioSearch, () async {
            throw const FormatException('private-password-token');
          }),
          throwsFormatException,
        );
      }
      final rows = await log.recent();
      expect(rows.single['count'], 2);
      expect(rows.single['result'], 'format');
      expect(jsonEncode(rows), isNot(contains('private-password-token')));
      expect(await expired.exists(), isFalse);
      final reopened = TechnicalLog();
      await reopened.start(directory: dir);
      expect(reopened.detailed, isFalse);
      expect((await reopened.recent()).single['operation'], 'audioSearch');
    },
  );
}
