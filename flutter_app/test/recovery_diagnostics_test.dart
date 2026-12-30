import 'package:quickies/features/audio/domain/local_audio.dart';
import 'source_fixtures.dart';
import 'package:quickies/features/news/data/rss_decoder.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';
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

  test('selected city, province and language precede national and international sources', () async {
    final area = LocalAudio('IN',['Ludhiana'],'Punjab');
    expect(area.rank('IN','en','Ludhiana'),lessThan(area.rank('IN','pa','Punjab')));
    expect(area.rank('IN','en','Punjab'),lessThan(area.rank('IN','pa','News')));
    expect(area.rank('IN','punjabi','News'),lessThan(area.rank('IN','hi','News')));
    expect(area.rank('IN','hi','News'),lessThan(area.rank('IN','en','News')));
    expect(area.rank('CA','pa','Punjab'),greaterThan(area.rank('IN','en','News')));
    expect(LocalAudio('IN',[],'Tamil Nadu').rank('IN','tamil',''),20);
    expect(LocalAudio('AU',[],'Victoria').rank('AU','en',''),20);
    expect(LocalAudio('US',['Washington DC'],'District of Columbia').rank('US','en','Washington, DC News'),0);
    expect(LocalAudio('US',['New York'],'New York').rank('US','en','New Yorker'),20);
    final client=MockClient((_)async=>throw StateError('unexpected request'));
    addTearDown(client.close);
    final published=PublishedAudio(BoundedHttp(client),_Storage());
    final choices={'revision':1,'imports':[
      for(final kind in ['radio','brief','podcast'])
        for(final code in ['CA','IN'])
          {'name':code,'url':'https://example.org/$kind/$code','kind':kind,'community':true,
           'country':code,'city':code=='IN'?'Ludhiana':'Halifax','state':code=='IN'?'Punjab':'Nova Scotia'}
    ]};
    published.setLocation(choices,'IN',['Ludhiana'],'Punjab');
    await published.loaded;
    expect(published.importedRadio.first.city,'Ludhiana');
    expect(published.importedShows.first.country,'IN');
    published.setLocation(choices,'CA',['Halifax'],'Nova Scotia');
    await published.loaded;
    expect(published.importedRadio.first.city,'Halifax');
    expect(published.importedShows.first.country,'CA');
    expect(published.importedShows.length,4);
  });

  test('live CBC and BBC timestamp formats retain UTC ordering', () {
    expect(feedDate('Thu, 24 Dec 2026 10:10:00 EST'), DateTime.utc(2026,12,24,15,10));
    expect(feedDate('Fri, 25 Dec 2026 03:06:00 UT'), DateTime.utc(2026,12,25,3,6));
    expect(feedDate('Thu, 24 Dec 2026 10:10:00 XYZ'), isNull);
  });

  test('Daily uses local, then national and world, without filtering global shows', () {
    int rank(String title) => SpokenDirectory.briefingRank(
      SpokenShow(title:title,country:title.startsWith('CBC')?'CA':'', feed:Uri.https('example.org','/rss'), briefing:true),
      'CA','en',['Halifax'],province:'Nova Scotia');
    expect(rank('Halifax News'), lessThan(rank('Nova Scotia News')));
    expect(rank('Nova Scotia News'), lessThan(rank('CBC World Report')));
    expect(rank('Halifax News'), lessThan(rank('CBC World Report')));
    expect(rank('CBC World Report'), lessThan(rank('BBC News')));
  });

  test('diagnostics keep source stage and counts while excluding private inputs', () async {
    final log = TechnicalLog();
    await log.setDetailed(true);
    log.event(Op.feed, category:'World', sourceKey:'1a2b3c4d5e6f',
        stage:Stage.recovered, received:12,accepted:4,attempt:2);
    log.event(Op.feed, category:'private area', sourceKey:'private url with credentials',
        stage:Stage.fetch, error:const FormatException('private data'));
    final rows = await log.recent();
    final recovered = rows.singleWhere((row) => row['stage']=='recovered');
    expect(recovered['accepted'],4);
    expect(recovered['category'],'World');
    expect(recovered['attempt'],2);
    expect(jsonEncode(rows),isNot(contains('private')));
  });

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
    expect(await sources.priorityRows('CA', localOnly: true), isEmpty);
    final published = PublishedAudio(network, storage);
    final radio = RadioDirectory(network, storage, rootBundle, published);
    expect((await radio.search(const RadioFilter(),0)).stations,isEmpty);
    published.setChoices({'imports':audioImports});
    final spoken = SpokenDirectory(network, storage, rootBundle, published);
    for (final country in ['CA', 'IN', 'NZ', 'CA']) {
      expect(
        (await radio.search(const RadioFilter(), 0)).stations,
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
    expect(await sources.priorityRows('CA'), isEmpty);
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
