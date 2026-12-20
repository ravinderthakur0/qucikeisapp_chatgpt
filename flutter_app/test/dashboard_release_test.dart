import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/news/ads/demo_feed_ad.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/domain/story_cluster.dart';
import 'package:quickies/features/news/presentation/story_reading_card.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/daily/presentation/dashboard.dart';
import 'package:quickies/features/daily/data/daily_repository.dart';
import 'package:quickies/features/daily/data/economy_repository.dart';
import 'package:quickies/features/research/data/research_prompt.dart';
import 'package:quickies/features/research/presentation/research_button.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Platform extends MethodChannelPlatformServices {
  Uri? opened;
  String? copied;
  @override
  Future<void> openLink(Uri url) async {
    opened = url;
  }

  @override
  Future<void> copyText(String text) async {
    copied = text;
  }
}

void main() {
  test('Global weather uses timestamped forecasts and an attribution', () {
    final now = DateTime.utc(2026, 12, 19, 12);
    final weather = DailyRepository.parseGlobalForecast(
      {
        'properties': {
          'timeseries': [
            {
              'time': now.toIso8601String(),
              'data': {
                'instant': {'details': {'air_temperature': 7}},
                'next_1_hours': {'summary': {'symbol_code': 'rain'}},
              },
            },
          ],
        },
      },
      const LocationReading(latitude: 51.5, longitude: -.12, city: 'London'),
      now,
    );
    expect(weather?.temperature, 7);
    expect(weather?.condition, 'Rain');
    expect(weather?.attribution, contains('MET Norway'));
  });

  test('only ready ad slots count, after complete story intervals', () {
    expect(feedAdSlots(15, 1, 5, {5: 'first', 10: 'second', 15: 'end'}), {
      6: 'first',
      12: 'second',
    });
    expect(feedAdSlots(13, 0, 6, {12: 'second'}), {12: 'second'});
    expect(feedAdSlots(12, 1, 0, {5: 'disabled'}), isEmpty);
  });
  test('country tabs stay scoped and Local remains regional', () {
    const plan = NewsSelection(region: 'NS');
    expect(plan.scopes('US'), {'US'});
    expect(plan.includes('US', 'Politics', 'US'), isTrue);
    expect(plan.includes('Canada', 'US', 'US'), isFalse);
    expect(plan.includes('My Feed', 'US', 'US'), isFalse);
    expect(plan.includes('Local', 'Canada', 'NS'), isTrue);
  });
  testWidgets(
    'dashboard renders each scene, night precipitation and hidden weather',
    (tester) async {
      final now = DateTime(2026, 12, 16);
      for (final scene in WeatherScene.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 350,
                child: DailyCard(
                  now: now,
                  showWeather: true,
                  weatherPrompt: const Text('Enable Location Access'),
                  data: DailyCardData(
                    weather: DailyWeatherSlot(
                      scene: scene,
                      night: true,
                      temperature: 3,
                      locationLabel: 'Halifax',
                      hourly: List.generate(
                        4,
                        (i) => DailyHourSlot(
                          time: now.add(Duration(hours: i)),
                          temperature: 3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Halifax'), findsOneWidget);
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Halifax'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      for (final show in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DailyCard(
                now: now,
                showWeather: show,
                weatherPrompt: const Text('Enable Location Access'),
                data: const DailyCardData(),
              ),
            ),
          ),
        );
        expect(
          find.text('Enable Location Access'),
          show ? findsOneWidget : findsNothing,
        );
      }
    },
  );
  testWidgets('Around you leads directly into holidays and the quote', (
    tester,
  ) async {
    DailyNewsSlot? opened;
    const headline = DailyNewsSlot(id: 'local-1', headline: 'Halifax headline');
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: DailyCard(
              now: DateTime(2026, 12, 18),
              showWeather: false,
              weatherPrompt: const SizedBox.shrink(),
              onStoryTap: (story) => opened = story,
              data: const DailyCardData(
                regionLabel: 'Nova Scotia',
                localStories: [headline],
                holidays: [DailyHolidaySlot(label: 'Christmas Day')],
                quote: 'Make time for what matters.',
              ),
            ),
          ),
        ),
      );
      final local = find.text('Halifax headline');
      final holiday = find.text('Christmas Day');
      final quote = find.text('Make time for what matters.');
      expect(find.text('Around you'), findsOneWidget);
      expect(
        tester.getBottomLeft(local).dy,
        lessThan(tester.getTopLeft(holiday).dy),
      );
      expect(
        tester.getBottomLeft(holiday).dy,
        lessThan(tester.getTopLeft(quote).dy),
      );
      expect(find.text('Economy at a Glance'), findsNothing);
      expect(find.text('Travel & Transit'), findsNothing);
      await tester.tap(local);
      expect(opened, same(headline));
      expect(tester.takeException(), isNull);
    }
    expect(dailySections, isNot(contains('Economy at a Glance')));
    expect(dailySections, isNot(contains('Travel & Transit')));
  });

  testWidgets('provider popup routes the current story and dismisses', (
    tester,
  ) async {
    final platform = _Platform();
    final article = NewsArticle(
      id: 'a',
      headline: 'Testing headlines',
      summary: 'Details',
      publisher: 'Publisher',
      category: 'Canada',
      url: Uri.parse('https://example.org/story'),
      publishedAt: DateTime.utc(2026),
    );
    final story = StoryCluster('a', article, []);
    var narrated = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 440,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 440),
                  textScaler: TextScaler.linear(2),
                ),
                child: StoryReadingCard(
                  heroImage: const ColoredBox(color: Colors.black),
                  story: story,
                  saved: false,
                  onBookmark: () {},
                  onShare: () {},
                  onOriginal: () {},
                  onNarrate: () => narrated++,
                  onAction: (_) {},
                  researchButton: ResearchButton(
                    story: story,
                    instructions: const ResearchInstructions({}, 'Research'),
                    platform: platform,
                    visible: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final capsule = find.text('AI Insights');
    final audio = find.byTooltip('Read aloud');
    expect(capsule, findsOneWidget);
    expect(tester.getRect(audio).right, lessThan(tester.getRect(capsule).left));
    await tester.tap(audio);
    expect(narrated, 1);
    for (final provider in ResearchProvider.values) {
      await tester.tap(capsule);
      await tester.pumpAndSettle();
      await tester.tap(find.text(provider.label));
      await tester.pumpAndSettle();
      expect(platform.opened?.host, provider.host);
      expect(
        platform.opened?.queryParameters['q'] ?? platform.copied,
        contains('Testing headlines'),
      );
      expect(find.text(provider.label), findsNothing);
    }
  });
  test(
    'Canada economy uses dated observations and calculates the inverse rate',
    () {
      final rates = EconomyRepository.parseRates({
        'observations': [
          {
            'd': '2026-12-16',
            'FXUSDCAD': {'v': '1.40'},
            'FXINRCAD': {'v': '0.02'},
            'V39079': {'v': '2.75'},
          },
        ],
      });
      expect(rates.map((row) => row.value), [
        '1.4000 CAD per USD',
        '50.00 INR per CAD',
        '2.75%',
      ]);
      expect(EconomyRepository.parseRates({'observations': []}), isEmpty);
    },
  );

  test('selected city and its coordinates survive a restart', () async {
    sqfliteFfiInit();
    final store = await QuickiesStore.open(
      factory: databaseFactoryFfi,
      filename: inMemoryDatabasePath,
    );
    addTearDown(store.database.close);
    final settings = ReaderSettings(store);
    await settings.chooseRegion(
      const NewsRegion('CA-NS', 'Nova Scotia', 'CA'),
      location: const LocationReading(
        country: 'CA',
        region: 'Nova Scotia',
        city: 'Halifax',
        latitude: 44.65,
        longitude: -63.58,
      ),
    );
    final restored = ReaderSettings(store);
    await restored.load();
    expect(restored.regionLabel, 'Nova Scotia');
    expect(restored.savedLocation?.city, 'Halifax');
    expect(restored.savedLocation?.longitude, -63.58);
    expect(restored.usesManualLocation, isTrue);
  });
}
