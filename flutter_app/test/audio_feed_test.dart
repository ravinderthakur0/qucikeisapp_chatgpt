import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/data/spoken_directory.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:quickies/features/audio/data/quickies_audio_handler.dart';

void main() {
  test('only confirmed missing streams make a station offline', () async {
    var status = 410;
    final client = MockClient((request) async => http.Response(
      '', request.url.path == '/primary' ? 404 : status,
    ));
    addTearDown(client.close);
    final network = BoundedHttp(client);
    final streams = [
      Uri.parse('https://radio.example.com/primary'),
      Uri.parse('https://radio.example.com/backup'),
    ];
    expect(await stationStreamsOffline(network, streams), isTrue);
    for (final other in [200, 403, 503]) {
      status = other;
      expect(await stationStreamsOffline(network, streams), isFalse);
    }
  });


  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('parseFeedXml extracts channel artwork, http/bbc enclosures, media:content, and duration', () async {
    final QuickiesStore store = await QuickiesStore.open(factory: databaseFactoryFfi, filename: inMemoryDatabasePath);
    addTearDown(store.database.close);
    final BoundedHttp httpClient = BoundedHttp(MockClient((_) async => http.Response('', 200)));
    final SpokenDirectory directory = SpokenDirectory(
      httpClient,
      store,
      rootBundle,
      PublishedAudio(httpClient, store),
    );
    final SpokenShow show = SpokenShow(
      feed: Uri.parse('https://example.com/feed.xml'),
      title: 'Test Podcast',
    );
    const String xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:media="http://search.yahoo.com/mrss/">
  <channel>
    <title>Test Podcast</title>
    <itunes:image href="https://example.com/cover.jpg" />
    <item>
      <title>Episode 1</title>
      <guid>ep-1</guid>
      <pubDate>Wed, 16 Dec 2026 10:00:00 +0000</pubDate>
      <itunes:duration>12:30</itunes:duration>
      <enclosure url="http://open.live.bbc.co.uk/mediaselector/6/redir/version/2.0/mediaset/audio-nondrm-download/proto/http/vpid/abc.mp3" type="audio/mpeg" />
    </item>
    <item>
      <title>Episode 2</title>
      <guid>ep-2</guid>
      <pubDate>Tue, 15 Dec 2026 10:00:00 +0000</pubDate>
      <itunes:duration>3600</itunes:duration>
      <media:content url="http://cdn.example.com/ep2.mp3" type="audio/mpeg" />
    </item>
  </channel>
</rss>
''';

    final SpokenFeed parsed = directory.parseFeedXml(xml, show);
    expect(parsed.show.artwork, Uri.parse('https://example.com/cover.jpg'));
    expect(parsed.episodes.length, 2);
    expect(parsed.episodes[0].item.streams.first.scheme, 'https');
    expect(parsed.episodes[0].item.duration, const Duration(minutes: 12, seconds: 30));
    expect(parsed.episodes[1].item.streams.first.toString(), 'http://cdn.example.com/ep2.mp3');
    expect(parsed.episodes[1].item.duration, const Duration(hours: 1));
  });

  test('deduplicateStations merges streams and RadioFilter matches language and country', () {
    final RadioStation a = RadioStation(
      AudioItem(
        id: 'cbc',
        title: 'CBC Radio One',
        publisher: 'CBC',
        streams: <Uri>[Uri.parse('https://stream1.example.com/cbc')],
        live: true,
      ),
      city: 'Halifax',
      country: 'CA',
      genre: 'News',
      language: 'English',
    );
    final RadioStation b = RadioStation(
      AudioItem(
        id: 'cbc_dup',
        title: 'CBC Radio One',
        publisher: 'CBC',
        streams: <Uri>[Uri.parse('https://stream2.example.com/cbc')],
        live: true,
      ),
      city: 'Halifax',
      country: 'CA',
      genre: 'News',
      language: 'English',
    );

    final List<RadioStation> deduped = deduplicateStations(<RadioStation>[a, b]);
    expect(deduped.length, 1);
    expect(deduped.first.item.streams.length, 2);
    expect(const RadioFilter(country: 'CA', language: 'English').matches(deduped.first), isTrue);
    expect(const RadioFilter(country: 'US').matches(deduped.first), isFalse);
  });
}
