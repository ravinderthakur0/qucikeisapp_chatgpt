import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/theme/quickies_theme.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/features/daily/data/daily_calendar.dart';
import 'package:quickies/features/daily/data/daily_repository.dart';
import 'package:quickies/features/daily/presentation/dashboard.dart';

class _Store extends Fake implements DocumentStore {
  final records = <String, StoredDocument>{};
  @override
  Future<StoredDocument?> get(String bucket, String id) async => records[id];
  @override
  Future<void> put(String bucket, StoredDocument document) async {
    records[document.id] = document;
  }
}

const halifax = LocationReading(
  latitude: 44.65,
  longitude: -63.59,
  country: 'CA',
  city: 'Halifax',
  region: 'Nova Scotia',
);

void main() {
  test('weather date stays short across the year boundary', () {
    expect(dailyDateLabel(DateTime(2026, 12, 31)), 'Thu, 31 Dec');
    expect(dailyDateLabel(DateTime(2027, 1, 1)), 'Fri, 01 Jan');
  });

  test('weekly forecast respects local day boundaries and limits to seven days', () {
    final week = forecastDays([
      for (var h=0; h<192; h++)
        WeatherHour(DateTime.utc(2026,12,30,19+h), (h%24).toDouble(), 'Clear', null),
    ], const Duration(hours:5,minutes:30));
    expect(week.length,7);
    expect(week.first.day,'Thu');
    expect(week.first.high,23);
    expect(week.first.low,0);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('Halifax winter daylight and polar night use the location', () {
    final day = DateTime.utc(2026, 12, 28, 16);
    final solar = solarDay(halifax, day);
    expect(
      solar.rise!
          .difference(DateTime.utc(2026, 12, 28, 11, 51))
          .inMinutes
          .abs(),
      lessThan(6),
    );
    expect(
      solar.set!.difference(DateTime.utc(2026, 12, 28, 20, 41)).inMinutes.abs(),
      lessThan(6),
    );
    expect(solar.day, isTrue);
    expect(
      solarDay(const LocationReading(latitude: 82, longitude: -62), day).rise,
      isNull,
    );
    expect(moonPhase(DateTime.utc(2000, 1, 6, 18, 14)), 'New · 0%');
  });

  test('local forecast failure uses MET, independently caches fresh nearby AQHI and hides missing data', () async {
    final now = DateTime.now().toUtc();
    Map<String, Object> station(double lat, int age, double value) => {
      'geometry': {
        'coordinates': [-63.59, lat],
      },
      'properties': {
        'aqhi': value,
        'observation_datetime': now
            .subtract(Duration(minutes: age))
            .toIso8601String(),
      },
    };
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (request.url.host == 'terminal.quickies.online') {
        return http.Response(
          jsonEncode({
            'properties': {
              'timeseries': [
                {
                  'time': now.toIso8601String(),
                  'data': {
                    'instant': {
                      'details': {'air_temperature': 2, 'wind_speed': 5},
                    },
                  },
                },
              ],
            },
          }),
          200,
        );
      }
      if (request.url.path.contains('aqhi')) {
        expect(request.url.queryParameters['latest'], 'true');
        return http.Response(
          jsonEncode({
            'features': [
              station(44.65, 250, 10),
              station(40, 10, 7),
              station(44.67, 13, 2.2),
              station(44.83, 10, 5),
            ],
          }),
          200,
        );
      }
      if (request.url.host == 'earthquake.usgs.gov') {
        return http.Response('{', 200);
      }
      return http.Response('', 503);
    });
    addTearDown(client.close);
    final repository = DailyRepository(
      BoundedHttp(client),
      _Store(),
      rootBundle,
    );
    final forecast = await repository.weather(halifax);
    expect(forecast?.temperature, 2);
    expect(forecast?.readings.wind, 18);
    final details = await repository.weatherDetails(halifax);
    expect(details.aqhi, 2);
    expect(details.kp, isNull);
    expect(details.quake, isNull);
    expect(details.tides, isEmpty);
    final before = calls;
    expect((await repository.weatherDetails(halifax)).aqhi, 2);
    // AQHI stays cached. Unavailable quake, Kp and coastal tide services retry.
    expect(calls - before, 3);
  });

  test('Commons filters unrelated, restricted and uncredited photos and caches the city query', () async {
    var calls = 0;
    Map<String, Object> entry(String city, String license, String artist) => {
      'title': 'File:$city harbour.jpg',
      'imageinfo': [
        {
          'width': 2400,
          'height': 1600,
          'mime': 'image/jpeg',
          'thumburl': 'https://thumb.wikimedia.org/sky.jpg',
          'descriptionurl': 'https://commons.wikimedia.org/wiki/File:sky.jpg',
          'extmetadata': {
            'Artist': {'value': artist},
            'LicenseShortName': {'value': license},
            'LicenseUrl': {
              'value': 'https://creativecommons.org/licenses/by/4.0/',
            },
          },
        },
      ],
    };
    final client = MockClient((request) async {
      calls++;
      final query=request.url.queryParameters;
      expect(query['gsrsearch'] ?? query['q'],contains('Halifax'));
      if(request.url.host=='api.openverse.org'){
        return http.Response('{"results":[]}',200);
      }
      expect(request.url.toString(), isNot(contains('44.65')));
      return http.Response(
        jsonEncode({
          'query': {
            'pages': [
              entry('Halifax portrait painting', 'Public domain', 'artist'),
              entry('Halifax', 'CC BY-NC 4.0', 'Alex'),
              entry('Other', 'CC0', ''),
              entry('Halifax', 'CC BY 4.0', ''),
              entry('Halifax', 'CC BY 4.0', '<b>Alex</b>'),
            ],
          },
        }),
        200,
      );
    });
    addTearDown(client.close);
    final repo = DailyRepository(BoundedHttp(client), _Store(), rootBundle);
    expect((await repo.photos(halifax)).single.artist, 'Alex');
    expect((await repo.photos(halifax)).single.license, 'CC BY 4.0');
    expect(calls, 3); // Two Commons searches and Openverse, all cached.
  });

  test(
    'regional and country photo searches use the selected area and weather',
    () async {
      final queries = <String>[];
      final client = MockClient((request) async {
        queries.add(
          request.url.queryParameters['gsrsearch'] ??
              request.url.queryParameters['q']!,
        );
        return http.Response('{}', 200);
      });
      addTearDown(client.close);
      final repo = DailyRepository(BoundedHttp(client), _Store(), rootBundle);
      for (final region in ['Punjab', 'Ontario', null]) {
        await repo.photos(
          LocationReading(
            latitude: 30,
            longitude: 75,
            region: region,
            country: region == 'Punjab' ? 'IN' : 'CA',
          ),
          conditions: 'snow',
        );
      }
      for (final place in ['Punjab India', 'Ontario Canada', 'Canada']) {
        expect(queries, contains('$place landscape snow filetype:bitmap'));
      }
      expect(queries, contains('Punjab India snow'));
    },
  );

  testWidgets(
    'compact dashboard leaves room for the daily briefing',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(384, 645));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        final font = FontLoader('Plus Jakarta Sans')
          ..addFont(rootBundle.load('assets/fonts/plus_jakarta_sans.ttf'));
        await font.load();
      });
      final batches = <int>[];
      final now = DateTime(2026, 12, 28, 4);
      await tester.pumpWidget(
        MaterialApp(
          theme: quickiesTheme(Brightness.dark),
          home: Scaffold(
            body: DailyCard(
              now: now,
              showWeather: true,
              weatherPrompt: const SizedBox.shrink(),
              data: DailyCardData(
                greeting: 'Good morning',
                dateLabel: 'Mon, 28 Dec',
                weather: DailyWeatherSlot(
                  temperature: -8,
                  morePhotos: (batch) async {
                    batches.add(batch);
                    return const [];
                  },
                  region: 'Alberta',
                  locationLabel: 'Calgary',
                  night: true,
                  scene: WeatherScene.night,
                  condition: 'Mainly Clear',
                  feelsLike: -11,
                  high: 3,
                  low: -9,
                  attribution: 'Environment and Climate Change Canada',
                  sunrise: DateTime(2026, 12, 28, 11, 41),
                  sunset: DateTime(2026, 12, 28, 19, 35),
                  readings: const WeatherReadings(
                    wind: 7,
                    humidity: 75,
                    pressure: 1019,
                  ),
                  details: const WeatherDetails(aqhi: 2, kp: 1.3),
                  hourly: [
                    for (var i = 1; i <= 4; i++)
                      DailyHourSlot(
                        time: now.add(Duration(hours: i)),
                        temperature: -9,
                        precipitationChance: 0,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('Calgary, Alberta')).dy,
        inInclusiveRange(8, 65),
      );
      final bottom = tester
          .getBottomLeft(find.text('Weather details & forecast'))
          .dy;
      expect(bottom, inInclusiveRange(290, 637));
      expect(find.byType(Image), findsOneWidget);
      expect(tester.getTopLeft(find.text('Good morning')).dy, lessThan(40));
      final dateY = tester.getCenter(find.text('Mon, 28 Dec')).dy;
      expect(tester.getCenter(find.text('Good morning')).dy, lessThan(dateY));
      expect(tester.getCenter(find.text('Calgary, Alberta')).dy, greaterThan(dateY));
      expect(find.text('High 3°C · Low -9°C'), findsOneWidget);
      expect(find.text('Geomagnetic'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Next local photo'));
        await tester.pump();
      }
      expect(batches, [1, 2]);
      expect(find.text('No new local photo available right now.'), findsOneWidget);
      expect(find.text('ECCC'), findsNothing);
      await tester.tap(find.text('Weather details & forecast'));
      await tester.pump();
      expect(find.text('ECCC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'weather respects reduced motion, visibility and app lifecycle',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Widget slide(bool enabled, {bool reduced=false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 600),
            disableAnimations: reduced,
          ),
          child: Scaffold(
            body: SizedBox(
              width: 320,
              child: TickerMode(
                enabled: enabled,
                child: DailyCard(
                  now: DateTime.utc(2026, 12, 28),
                  showWeather: true,
                  weatherPrompt: const SizedBox.shrink(),
                  data: DailyCardData(
                    quote: 'One line of text.\n' * 75,
                    weather: const DailyWeatherSlot(
                      temperature: -2,
                      locationLabel: 'Halifax',
                      scene: WeatherScene.snow,
                      alerts: ['Snow warning'],
                      readings: WeatherReadings(wind: 8, humidity: 85),
                      high: 1,
                      low: -4,
                      details: WeatherDetails(aqhi: 2, kp: 3.3),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(slide(true,reduced:true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount,0);
      expect(find.text('Snow warning'), findsWidgets);
      expect(find.text('Tonight’s Sky'),findsOneWidget);
      expect(find.text('2 · Low'), findsNothing);
      await tester.tap(find.text('Weather details & forecast'));
      await tester.pumpAndSettle();
      expect(find.text('2 · Low'), findsOneWidget);
      expect(find.text('Quiet · Kp 3.3'), findsOneWidget);
      await tester.tap(find.text('Humidity'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.pumpWidget(slide(true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('UV forecast'), findsNothing);
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(slide(false));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(slide(true));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.binding.transientCallbackCount, 0);
      scroll.jumpTo(0);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );
}
