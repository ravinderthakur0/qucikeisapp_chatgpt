import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/features/audio/data/quickies_audio_handler.dart';
import 'package:quickies/features/audio/data/audio_artwork_cache.dart';
import 'package:quickies/features/audio/domain/audio_filter_options.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/audio/presentation/audio_filter_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic recovery shares a bounded budget and skips duplicate URLs', () {
    final attempts = PlaybackAttempts();
    final first = Uri.parse('https://example.org/0');
    expect(attempts.take(first), isTrue);
    expect(attempts.take(first), isFalse);
    for (var i = 1; i < 5; i++) {
      expect(attempts.take(first.resolve('/$i')), isTrue);
    }
    expect(attempts.take(first.resolve('/6')), isFalse);
    attempts.reset();
    expect(attempts.take(first), isTrue);
  });

  test(
    'language filter options keep exact order and cover all required languages',
    () {
      expect(
        AudioFilterOptions.audioLanguages
            .map((AudioChoice c) => c.label)
            .toList(),
        const <String>[
          'All',
          'English',
          'French',
          'Arabic',
          'Bengali',
          'Cantonese',
          'Hindi',
          'Indonesian',
          'Italian',
          'Mandarin',
          'Portuguese',
          'Punjabi',
          'Spanish',
          'Tagalog',
        ],
      );
      expect(AudioFilterOptions.audioLanguages.first.code, isEmpty);
    },
  );

  testWidgets(
    'AudioFilterMenu opens anchored scrollable list and selects Cantonese',
    (WidgetTester tester) async {
      String selected = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) => Align(
                alignment: Alignment.topLeft,
                child: AudioFilterMenu(
                  selected: selected,
                  onChanged: (String value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Language: All'), findsOneWidget);
      expect(find.text('Country'), findsNothing);

      await tester.tap(find.text('Language: All'));
      await tester.pumpAndSettle();

      expect(find.text('Cantonese'), findsOneWidget);
      expect(find.text('Mandarin'), findsOneWidget);
      expect(find.text('Tagalog'), findsOneWidget);

      await tester.tap(find.text('Cantonese'));
      await tester.pumpAndSettle();

      expect(selected, 'yue');
      expect(find.text('Cantonese'), findsOneWidget);
    },
  );

  test('RadioFilter matches keywords and country together', () {
    final RadioStation punjabiStation = RadioStation(
      AudioItem(
        id: 'curated_ckyr',
        title: 'RED FM Calgary',
        publisher: 'RED FM',
        streams: <Uri>[Uri.parse('https://stream.example.com/ckyr')],
        live: true,
      ),
      country: 'CA',
      language: 'Punjabi',
    );
    expect(
      const RadioFilter(query: 'Punjabi Canada').matches(punjabiStation),
      isTrue,
    );
    expect(const RadioFilter(query: 'Canada').matches(punjabiStation), isTrue);
    expect(const RadioFilter(query: 'India').matches(punjabiStation), isFalse);
  });

  test(
    'AudioArtworkCache holds unapproved bundles and caches bounded downloads',
    () async {
      final AudioArtworkCache shared = AudioArtworkCache.instance;
      final bool verified = await shared.verifyBundledArtwork(rootBundle);
      expect(verified, isTrue);
      expect(shared.bundledCounts['radio'], 100);
      expect(shared.bundledCounts['news_briefs'], 100);
      expect(shared.bundledCounts['podcasts'], 100);

      expect(
        AudioArtworkCache.preferredArtworkUri(
          Uri.parse(
            'http://is1-ssl.mzstatic.com/image/thumb/Podcasts116/v4/cover/1400x1400bb.jpg',
          ),
        ).toString(),
        'https://is1-ssl.mzstatic.com/image/thumb/Podcasts116/v4/cover/100x100bb.jpg',
      );

      final Directory cacheDir = await Directory.systemTemp.createTemp(
        'quickies_art_cache_',
      );
      addTearDown(() => cacheDir.delete(recursive: true));

      int hits = 0;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src);
      final ui.Picture drawing = recorder.endRecording();
      final ui.Image image = await drawing.toImage(64, 64);
      final Uint8List fakeImage = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      image.dispose();
      drawing.dispose();
      final MockClient client = MockClient((http.Request req) async {
        hits++;
        if (req.url.path == '/show.xml') {
          return http.Response(
            '<rss xmlns:itunes="urn:itunes"><channel><itunes:image href="/logo.png"/><item><title>Episode</title></item></channel></rss>',
            200,
          );
        }
        if (req.url.path.contains('fail')) {
          return http.Response('Not found', 404);
        }
        return http.Response.bytes(
          fakeImage,
          200,
          headers: <String, String>{'content-type': 'image/webp'},
        );
      });

      final AudioArtworkCache cache = AudioArtworkCache.forTest(
        client: client,
        cacheDir: cacheDir,
      );
      addTearDown(cache.dispose);

      final Uri okUrl = Uri.parse('https://cdn.example.com/logo.png');
      final Uint8List? first = await cache.getOrFetchThumbnail(okUrl);
      final Uint8List? second = await cache.getOrFetchThumbnail(okUrl);
      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(hits, 1);

      final Uri badUrl = Uri.parse('https://cdn.example.com/fail.png');
      expect(await cache.getOrFetchThumbnail(badUrl), isNull);
      expect(await cache.getOrFetchThumbnail(badUrl), isNull);
      expect(hits, 2);

      final Uri feed = Uri.parse('https://cdn.example.com/show.xml');
      expect(await cache.getOrFetchThumbnail(feed, fromFeed: true), isNotNull);
      expect(hits, 3);
      final AudioArtworkCache reopened = AudioArtworkCache.forTest(
        client: client,
        cacheDir: cacheDir,
      );
      addTearDown(reopened.dispose);
      expect(
        await reopened.getOrFetchThumbnail(feed, fromFeed: true),
        isNotNull,
      );
      expect(await reopened.getOrFetchThumbnail(okUrl), first);
      expect(reopened.cachedMemoryThumbnail(feed, fromFeed: true), first);
      expect(hits, 3);
      expect(
        await reopened.getOrFetchThumbnail(
          Uri.parse('https://cdn.example.com/offscreen.png'),
          priority: () => 0,
        ),
        isNull,
      );
      expect(hits, 3);
    },
  );
}
