import 'source_fixtures.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickies/core/data/bounded_http.dart';
import 'package:quickies/core/data/quickies_store.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/core/platform/platform_services.dart';
import 'package:quickies/features/audio/data/published_audio.dart';
import 'package:quickies/features/audio/data/radio_directory.dart';
import 'package:quickies/features/audio/data/spoken_directory.dart';
import 'package:quickies/features/audio/domain/radio_station.dart';
import 'package:quickies/features/news/data/news_sources.dart';
import 'package:quickies/features/settings/data/community_catalogue.dart';
import 'package:quickies/features/settings/data/reader_settings.dart';
import 'package:quickies/features/settings/data/source_choices.dart';
import 'package:quickies/features/settings/presentation/source_picker.dart';

class _Links extends Fake implements PlatformServices {
  Uri? opened;
  @override
  Future<void> openLink(Uri url) async {
    opened = url;
  }
}

class _Memory extends Fake implements DocumentStore {
  final data = <String, StoredDocument>{};
  @override
  Future<StoredDocument?> get(String bucket, String id) async =>
      data['$bucket/$id'];
  @override
  Future<void> put(String bucket, StoredDocument doc) async {
    data['$bucket/${doc.id}'] = doc;
  }

  @override
  Future<List<StoredDocument>> read(String bucket, {int? limit}) async => data
      .entries
      .where((e) => e.key.startsWith('$bucket/'))
      .map((e) => e.value)
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const granted = {'appImportAllowed': true, 'rightsStatus': 'approved'};
  const pack = (id: 'cbc-news', name: 'CBC News');
  const selection = NewsSelection(
    country: 'CA',
    scoped: true,
    region: 'NS',
    province: 'Nova Scotia',
    cities: ['Halifax'],
    categories: ['My Feed', 'National', 'Local'],
  );
  const place = NewsRegion('NS', 'Nova Scotia', 'CA');
  late _Memory store;
  late ReaderSettings prefs;
  late BoundedHttp httpClient;
  late NewsSources sources;
  late CommunityCatalogue community;
  late RadioDirectory radio;
  late SpokenDirectory spoken;
  final calls = <String>[];
  final replies = <String, Object>{};
  setUp(() {
    calls.clear();
    replies.clear();
    store = _Memory();
    prefs = ReaderSettings(store);
    final client = MockClient((request) async {
      final path = request.url.path.split('/main/').last;
      calls.add(path);
      final reply = replies[path];
      return reply == null
          ? http.Response('', 404)
          : http.Response(jsonEncode(reply), 200);
    });
    addTearDown(client.close);
    httpClient = BoundedHttp(client);
    community = CommunityCatalogue(httpClient, store);
    sources = NewsSources(httpClient, rootBundle, store, requireApproved: true);
    final published = PublishedAudio(httpClient, store);
    radio = RadioDirectory(httpClient, store, rootBundle, published);
    spoken = SpokenDirectory(httpClient, store, rootBundle, published);
  });

  test('index → selected pack only, approved region, cache, duplicate, article and rollback', () async {
    replies['catalogue.json'] = {
      'schemaVersion': 1,
      'countries': [
        {'code': 'CA', 'file': 'countries/CA/publishers.json'},
      ],
    };
    replies['countries/CA/publishers.json'] = {
      'schemaVersion': 1,
      'country': 'CA',
      'publishers': [
        {
          'id': pack.id,
          'name': pack.name,
          'file': 'countries/CA/cbc-news.json',
          'coverage': [
            ['', '', true],
          ],
        },
        {
          'id': 'other',
          'name': 'Other',
          'coverage': [
            ['', '', false],
          ],
          'file': 'countries/CA/other.json',
        },
      ],
    };
    const url = 'https://publisher.org/news';
    const feed = {...granted, 'url': url, 'category': 'National'};
    replies['countries/CA/cbc-news.json'] = {
      'schemaVersion': 1,
      'country': 'CA',
      'publisher': pack.name,
      'id': pack.id,
      'feeds': [
        feed,
        {...feed, 'url': '$url?utm_source=rss'},
        {
          ...feed,
          'url': '$url/local',
          'category': 'Local',
          'region': 'Ontario',
        },
        {...feed, 'url': '$url/no', 'appImportAllowed': false},
        {...feed, 'url': '$url/no2', 'rightsStatus': 'unverified'},
        {...feed, 'url': 'http://localhost/private'},
      ],
    };
    final index = (await community.publishers('CA'))!;
    expect(index.first, pack);
    final rows = (await community.feeds('CA', index.first))!;
    expect(rows.length, 2);
    expect((await community.feeds('CA', pack))!.length, 2);
    expect(calls, [
      'catalogue.json',
      'countries/CA/publishers.json',
      'countries/CA/cbc-news.json',
    ]);
    final draft = NewsChoices(
      sources,
      selection,
      await community.directory('CA'),
      prefs,
    );
    expect(draft.eligible, [pack.id]);
    expect(draft.selected, isEmpty);
    draft.selected.add(pack.id);
    expect(await draft.prepare(community), isTrue);
    expect(draft.picked.map(urlOf), [url]);
    await prefs.saveSetup(
      place,
      ['National'],
      [],
      null,
      sources: draft.snapshot(),
    );
    await prefs.finishPreparation(['National']);
    final saved = ReaderSettings(store);
    await saved.load();
    final plan = NewsSelection(
      scoped: true,
      region: 'NS',
      country: 'CA',
      categories: saved.categories,
      chosenUrls: saved.chosenFor('CA'),
      imports: saved.importsFor('CA'),
    );
    expect(
      (await sources.selected(
        plan,
        'My Feed',
        force: false,
      )).single.url.toString(),
      url,
    );
    expect(plan.accepts('rss-CA:$url'), isTrue);
    expect(plan.accepts('rss-CA:https://publisher.org/other'), isFalse);
    draft.selected.clear();
    await draft.prepare(community);
    expect(draft.picked, isEmpty);
    await saved.saveSetup(
      place,
      ['National'],
      [],
      null,
      sources: draft.snapshot(),
    );
    expect(saved.chosenFor('CA'), isEmpty);
    await saved.restoreSetup();
    expect(saved.chosenFor('CA'), {url});
  });

  test('public links are individually staged by area, with vetoes and one pack read', () async {
    const public = {
      'access': 'public',
      'appImportAllowed': true,
      'rightsStatus': 'unverified',
    };
    final rows = [
      for (final (id, category, region, city) in [
        ('country', 'National', '', ''),
        ('world', 'World', '', ''),
        ('province', 'Local', 'Nova Scotia', ''),
        ('city', 'Local', 'Nova Scotia', 'Halifax'),
        ('other', 'Local', 'Ontario', 'Toronto'),
        ('other-city', 'Local', 'Nova Scotia', 'Sydney'),
      ])
        {
          ...public,
          'url': 'https://example.org/$id',
          'category': category,
          'region': region,
          'city': city,
        },
    ];
    replies['catalogue.json'] = {
      'schemaVersion': 1,
      'countries': [
        {'code': 'CA', 'file': 'countries/CA/publishers.json'},
      ],
    };
    replies['countries/CA/publishers.json'] = {
      'schemaVersion': 1,
      'country': 'CA',
      'publishers': [
        {
          'id': pack.id,
          'name': pack.name,
          'file': 'countries/CA/cbc-news.json',
          'choices': [
            for (final row in rows)
              [
                feedReference(row['url'] as String),
                row['category'],
                row['region'],
                row['city'],
              ],
          ],
        },
      ],
    };
    replies['countries/CA/cbc-news.json'] = {
      'schemaVersion': 1,
      'country': 'CA',
      'publisher': pack.name,
      'id': pack.id,
      'feeds': [
        ...rows,
        for (final restriction in [
          {'private': true},
          {'access': 'private'},
          {'rightsStatus': 'restricted'},
          {'usagePermission': 'denied'},
          {'appImportAllowed': false},
          {'authorized': false},
          {'removed': true},
          {'blocked': true},
        ])
          {
            ...rows.first,
            ...restriction,
            'url': 'https://example.org/forbidden',
          },
      ],
    };
    final index = await community.directory('CA');
    final draft = NewsChoices(sources, selection, index, prefs);
    expect(draft.options, hasLength(6));
    expect(draft.selected, isEmpty);
    draft.selected.addAll(draft.eligible.where((key) => draft.nearby(draft.options[key]!)));
    expect(calls, hasLength(2));
    expect(prefs.chosenFor('CA'), isEmpty);
    String key(String id) =>
        'cbc-news:${feedReference("https://example.org/$id")}';
    draft.selected.remove(key('world'));
    draft.selected.add(key('other'));
    expect(await draft.prepare(community), isTrue);
    expect(
      draft.picked.map(urlOf),
      unorderedEquals([
        for (final id in ['country', 'province', 'city', 'other'])
          'https://example.org/$id',
      ]),
    );
    expect((await community.feeds('CA', pack))!, hasLength(6));
    expect(calls, hasLength(3));
    expect(prefs.chosenFor('CA'), isEmpty);
    await prefs.saveSetup(
      place,
      ['National', 'Local'],
      ['Halifax'],
      null,
      sources: draft.snapshot(),
    );
    final reopened = NewsChoices(sources, selection, index, prefs);
    expect(reopened.selected, draft.selected);
    final plan = NewsSelection(
      country: 'CA',
      scoped: true,
      region: 'NS',
      province: 'Nova Scotia',
      cities: ['Halifax'],
      categories: ['My Feed', 'Local', 'National'],
      chosenUrls: prefs.chosenFor('CA'),
      imports: prefs.importsFor('CA'),
    );
    final local = await sources.selected(plan, 'Local', force: false);
    expect(local, hasLength(3));
    expect(local.singleWhere((s) => s.city == 'Toronto').region, 'Ontario');
    expect(plan.includes('My Feed', 'Local', 'Ontario', 'Toronto'), isTrue);
    expect(plan.includes('My Feed', 'Local', 'Ontario', 'Ottawa'), isFalse);
    final offline = NewsChoices(sources, selection, null, prefs);
    expect(await offline.prepare(community), isTrue);
    expect(offline.picked, hasLength(4));
  });

  test('disabled or removed administrator feeds cannot be imported over the catalogue', () async {
    const url = 'https://publisher.org/removed';
    const row = {
      'url': url,
      'country': 'CA',
      'publisher': 'Removed',
      'category': 'National',
      'city': '',
      'province': '',
      'grade': 'B',
      'low': false,
      'enabled': false,
    };
    await store.put(
      Buckets.providerCache,
      StoredDocument('published-news:rss-CA', {
        'sources': [row],
        'revision': 9,
      }, DateTime.now()),
    );
    final base = await sources.priorityRows('CA', localOnly: true);
    expect(base, isEmpty);
    expect(
      NewsChoices(
        sources,
        selection,
        base,
        prefs,
      ).add({...row, 'enabled': true}),
      isFalse,
    );
    expect(sources.allowsArticle('CA', 'rss-CA:$url', [row]), isFalse);
    for (final invalid in [
      'https://user:pass@example.org/rss',
      'https://127.0.0.1/feed',
      'https://site.org/?token=secret',
      'file:///test',
    ]) {
      expect(sourceUri(invalid), isNull);
    }
  });

  test(
    'global community audio, opt-in, removal and offline last good JSON',
    () async {
      const url = 'https://publisher.org/audio';
      replies['audio/catalogue.json'] = {
        'schemaVersion': 1,
        'sources': [
          for (final kind in audioKinds.keys)
            {
              ...granted,
              'kind': kind,
              'url': '$url/$kind',
              'name': 'New $kind',
            },
          {
            ...granted,
            'kind': 'radio',
            'url': '$url/radio',
            'name': 'New radio',
          },
          {
            ...granted,
            'kind': 'radio',
            'url': '$url/no',
            'name': 'No',
            'enabled': false,
          },
        ],
      };
      final rows = (await community.audio())!;
      expect(rows.length, 3);
      final old = store.data.values.single;
      await store.put(
        Buckets.providerCache,
        StoredDocument(old.id, old.payload, DateTime(2020)),
      );
      replies['audio/catalogue.json'] = {'schemaVersion': 2};
      expect(await community.audio(), rows);
      expect(community.offline, isTrue);
      final draft = AudioChoices(prefs, radio, spoken);
      await draft.local();
      draft.reconcile(rows);
      expect(draft.selected('$url/radio'), isFalse);
      for (final row in rows) {
        draft.toggle(row, true);
      }
      await draft.save();
      expect(
        (await radio.search(const RadioFilter(), 0)).stations.first.item.title,
        'New radio',
      );
      for (final brief in [true, false]) {
        final page = await spoken.searchPage(
          '',
          briefings: brief,
          country: 'IN',
        );
        expect(
          page.shows.first.feed.toString(),
          brief ? '$url/brief' : '$url/podcast',
        );
      }
      final favorite = radio.published.importedShows.first;
      await spoken.toggleFavorite(favorite);
      for (final row in rows) {
        draft.toggle(row, false);
      }
      await draft.save();
      expect(
        (await spoken.searchPage(
          '',
          briefings: true,
        )).shows.any((s) => s.feed == favorite.feed),
        isFalse,
      );
      expect(await store.get(Buckets.showFavorites, favorite.id), isNotNull);
      expect(radio.published.importedRadio, isEmpty);
      final reopened = ReaderSettings(store);
      await reopened.load();
      expect(
        AudioChoices(reopened, radio, spoken).selected('$url/radio'),
        isFalse,
      );
      expect(draft.allowed(Uri.parse(url)), isTrue);
      draft.blocked.add(articleId(Uri.parse(url)));
      expect(draft.allowed(Uri.parse(url)), isFalse);
    },
  );

  testWidgets('empty catalogue shows the inline warning and can continue', (tester) async {
    prefs = ReaderSettings(store);
    final news = NewsChoices(sources, selection, [], prefs);
    final audio = AudioChoices(prefs, radio, spoken);
    var confirmations = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ContentSources(
          news: news,
          audio: audio,
          platform: _Links(),
          onChange: () {},
          onConfirm: () => confirmations++,
          busy: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final check = find.byType(CheckboxListTile);
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('No sources selected.\nNews, radio and podcasts will be unavailable'), findsOneWidget);
    expect(confirmations, 0);
    expect(prefs.sourceTermsAccepted, isFalse);
    await tester.tap(find.text('Continue without sources'));
    await tester.pumpAndSettle();
    expect(confirmations, 1);
    expect(prefs.sourceTermsAccepted, isTrue);
    expect(news.selected, isEmpty);
    expect(audio.imports, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'terms are collapsed, directory link opens and consent cannot confirm an empty draft',
    (tester) async {
      final links = _Links();
      var confirmations = 0;
      final draft = NewsChoices(sources, selection, [], prefs);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourcePicker(
              news: draft,
              platform: links,
              onChange: () {},
              onConfirm: () {
                confirmations++;
              },
            ),
          ),
        ),
      );
      const title = 'Source Terms & Conditions';
      expect(find.text(sourceTerms), findsNothing);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text(sourceTerms), findsOneWidget);
      final directory = find.text('GitHub community directory');
      await tester.ensureVisible(directory);
      await tester.pumpAndSettle();
      await tester.tap(directory);
      expect(links.opened.toString(), communityHome);
      final consent = find.text(
        'I agree to the source terms for all four services.',
      );
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Download Selected Sources'),
            )
            .onPressed,
        isNull,
      );
      expect(confirmations, 0);
      expect(calls, isEmpty);
    },
  );

  testWidgets(
    'Select All and Deselect All ignore search and skip pending packs',
    (tester) async {
      final rows = [
        for (var i = 0; i < 22; i++)
          {
            'pack': 'pub$i',
            'publisher': 'Publisher $i',
            'available': i != 21,
            'country': 'CA',
            'city': '',
            'province': '',
          },
      ];
      final draft = NewsChoices(sources, selection, rows, prefs);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourcePicker(
              news: draft,
              platform: const MethodChannelPlatformServices(),
              onChange: () {},
            ),
          ),
        ),
      );
      expect(draft.selected, isEmpty);
      await tester.enterText(find.byType(TextField), 'Publisher 19');
      await tester.pumpAndSettle();
      expect(find.text('Publisher 1'), findsNothing);
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(draft.selected.length, 21);
      expect(draft.selected, isNot(contains('pub21')));
      expect(calls, isEmpty);
      await tester.tap(find.text('Deselect All'));
      await tester.pumpAndSettle();
      expect(draft.selected, isEmpty);
      await tester.tap(find.widgetWithText(ListTile, 'Publisher 19'));
      await tester.pumpAndSettle();
      expect(draft.selected, {'pub19'});
      expect(calls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'audio selection ignores search, respects kind and leaves pending rows off',
    (tester) async {
      await store.put(
        Buckets.providerCache,
        StoredDocument('community:v3:audio/catalogue.json', {
          'schemaVersion': 1,
          'sources': [
            for (final row in audioImports) {...row, ...granted},
            {
              'kind': 'radio',
              'name': 'Pending',
              'url': 'https://example.org/no',
              'rightsStatus': 'unverified',
              'appImportAllowed': false,
            },
          ],
        }, DateTime.now()),
      );
      final draft = AudioChoices(prefs, radio, spoken);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourcePicker(
              audio: draft,
              platform: const MethodChannelPlatformServices(),
              onChange: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(draft.imports, isEmpty);
      await tester.enterText(find.byType(TextField), 'Toronto');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(draft.imports.length, 3);
      expect(draft.snapshot().containsKey('providers'), isFalse);
      await tester.tap(find.widgetWithText(ListTile, 'Toronto'));
      await tester.pumpAndSettle();
      expect(draft.imports.length, 2);
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(draft.imports.length, 3);
      await tester.tap(find.text('Deselect All'));
      await tester.pumpAndSettle();
      expect(draft.imports, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'area bulk action leaves optional provinces off and info does not change selection',
    (tester) async {
      final links = _Links();
      final draft = NewsChoices(sources, selection, [
        for (final (province, city) in [
          ('Nova Scotia', 'Halifax'),
          ('Alberta', 'Calgary'),
        ])
          {
            'publisher': city,
            'category': 'Local',
            'pack': city,
            'province': province,
            'city': city,
            'country': 'CA',
            'url': 'https://example.org/$city',
          },
      ], prefs);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourcePicker(news: draft, platform: links, onChange: () {}),
          ),
        ),
      );
      expect(draft.selected, isEmpty);
      expect(find.text('Calgary'), findsNothing);
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(draft.selected, {'Halifax|Nova Scotia|Halifax'});
      await tester.tap(find.text('Local News'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Source information'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.tap(find.text('Open link'));
      expect(links.opened.toString(), 'https://example.org/Halifax');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(draft.selected, hasLength(1));
      await tester.tap(find.text('Other provinces'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select Alberta'));
      await tester.pumpAndSettle();
      expect(draft.selected, hasLength(2));
      expect(calls, isEmpty);
    },
  );

  test(
    'audio packs stay independent and large selections reopen offline',
    () async {
      replies['audio/catalogue.json'] = {
        'schemaVersion': 1,
        'sources': [],
        'packs': {'radio': 'audio/radio.json', 'brief': 'audio/brief.json'},
      };
      for (final kind in ['radio', 'brief']) {
        replies['audio/$kind.json'] = {
          'schemaVersion': 1,
          'kind': kind,
          'sources': [
            for (var i = 0; i < 125; i++)
              {
                ...granted,
                'kind': kind,
                'name': '$kind $i',
                'url': 'https://example.org/$kind/$i',
                'artwork': 'https://example.org/image.jpg',
              },
          ],
        };
      }
      final choices = AudioChoices(prefs, radio, spoken);
      for (final kind in ['radio', 'brief']) {
        final rows = (await community.audio(kind))!;
        choices.reconcile(rows, kind: kind);
        for (final row in rows) {
          choices.toggle(row, true);
        }
      }
      expect(choices.imports, hasLength(250));
      expect(calls, [
        'audio/catalogue.json',
        'audio/radio.json',
        'audio/brief.json',
      ]);
      await choices.save();
      expect(
        radio.published.importedRadio.first.item.artwork.toString(),
        'https://example.org/image.jpg',
      );
      final reopened = ReaderSettings(store);
      await reopened.load();
      expect(reopened.audioChoices['imports'], hasLength(250));
      expect(
        (await radio.search(const RadioFilter(query: 'radio'), 0)).hasMore,
        isTrue,
      );
      expect(
        (await spoken.searchPage('brief', briefings: true)).hasMore,
        isTrue,
      );
      expect(calls, hasLength(3));
    },
  );

  test('only verified pages are cached and a missing page preserves previous imports', () async {
    final part = {
      'schemaVersion': 1,
      'kind': 'radio',
      'sources': [
        {
          ...granted,
          'kind': 'radio',
          'name': 'North',
          'url': 'https://example.org/north',
        },
      ],
    };
    final hash = sha256.convert(utf8.encode(jsonEncode(part))).toString();
    replies['audio/catalogue.json'] = {
      'schemaVersion': 1,
      'sources': [],
      'pages': {
        'radio': {'000': hash, '001': hash},
      },
    };
    replies['audio/radio/000.json'] = part;
    replies['audio/radio/001.json'] = {...part, 'sources': []};
    final rows = await community.audio('radio');
    expect(rows!.single['name'], 'North');
    expect(community.partialAudio, isTrue);
    calls.clear();
    await community.audio('radio');
    expect(calls, ['audio/radio/001.json']);
    final draft = AudioChoices(prefs, radio, spoken);
    draft.toggle(rows.single, true);
    draft.reconcile([], kind: 'radio', partial: true);
    expect(draft.imports, hasLength(1));
  });

  test(
    'saving one audio tab leaves other saved kinds and unsaved drafts alone',
    () async {
      final draft = AudioChoices(prefs, radio, spoken);
      for (final kind in audioKinds.keys) {
        draft.toggle({
          'name': kind,
          'kind': kind,
          'url': 'https://example.org/$kind',
          'custom': true,
        }, true);
      }
      await draft.save(kind: 'brief');
      expect((prefs.audioChoices['imports'] as List).whereType<SourceRow>().single['kind'], 'brief');
      await draft.save(kind: 'radio');
      expect((prefs.audioChoices['imports'] as List).whereType<SourceRow>().map((r) => r['kind']), [
        'brief',
        'radio',
      ]);
      expect(draft.imports, hasLength(3));
    },
  );

  test('publisher pack imports run concurrently with a six request ceiling and use cache', () async {
    int active = 0, peak = 0, reads = 0;
    final client = MockClient((request) async {
      final id = request.url.pathSegments.last.split('.').first;
      reads++;
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      active--;
      return http.Response(
        jsonEncode({
          'schemaVersion': 1,
          'id': id,
          'publisher': id,
          'country': 'CA',
          'feeds': [
            {
              ...granted,
              'category': 'National',
              'url': 'https://publisher.org/$id',
            },
          ],
        }),
        200,
      );
    });
    addTearDown(client.close);
    final directory = CommunityCatalogue(BoundedHttp(client), store);
    final rows = [
      for (var i = 0; i < 14; i++)
        {
          'pack': 'pub$i',
          'publisher': 'pub$i',
          'available': true,
          'province': '',
          'city': '',
        },
    ];
    final draft = NewsChoices(sources, selection, rows, prefs);
    draft.selected.addAll(draft.eligible);
    expect(await draft.prepare(directory), isTrue);
    expect(draft.picked.length, 14);
    expect(peak, inInclusiveRange(2, 6));
    expect(await draft.prepare(directory), isTrue);
    expect(reads, 14);
    await prefs.saveSetup(
      place,
      ['National'],
      [],
      null,
      sources: draft.snapshot(),
    );
    final offline = NewsChoices(sources, selection, null, prefs);
    expect(await offline.prepare(community), isTrue);
    expect(offline.picked.length, 14);
    expect(calls, isEmpty);
  });

  test('legacy subscriptions need review, custom additions and favourites survive migration', () async {
    const url = 'https://example.org/custom';
    await store.put(
      Buckets.preferences,
      StoredDocument('reader', {
        'rssSetup': true,
        'country': 'CA',
        'region': 'NS',
        'darkReading': true,
        'newsChoices': {
          'CA': {
            'urls': ['https://example.org/legacy', url],
            'imports': [
              {...feed(url, 'World'), 'custom': true},
            ],
          },
        },
      }, DateTime.now()),
    );
    await store.put(
      Buckets.stations,
      StoredDocument('favourite', {}, DateTime.now()),
    );
    await prefs.load();
    expect(prefs.needsSourceReview, isTrue);
    expect(prefs.chosenFor('CA'), {url});
    final draft = NewsChoices(sources, selection, null, prefs);
    await draft.prepare(community);
    await prefs.saveSetup(
      place,
      ['World'],
      [],
      null,
      sources: draft.snapshot(),
      audio: {},
    );
    final loaded = ReaderSettings(store);
    await loaded.load();
    expect(loaded.darkReading, isTrue);
    expect(loaded.needsSourceReview, isFalse);
    expect(loaded.chosenFor('CA'), {url});
    expect(await store.get(Buckets.stations, 'favourite'), isNotNull);
  });

  test('legacy provider flags do not cause remote discovery', () async {
    radio.published.setChoices({
      'providers': ['radio', 'apple', 'icecast', 'brief', 'podcast'],
    });
    expect(
      (await radio.search(const RadioFilter(query: 'news'), 0)).stations,
      isEmpty,
    );
    expect((await spoken.searchPage('news', briefings: true)).shows, isEmpty);
    expect((await spoken.searchPage('news', briefings: false)).shows, isEmpty);
    expect(calls, isEmpty);
  });

  testWidgets(
    'compact audio manager handles missing catalogue and custom RSS',
    (tester) async {
      tester.view.physicalSize = const Size(360, 660);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // Create the settings write queue in the widget test's clock.
      prefs = ReaderSettings(store);
      final draft = AudioChoices(prefs, radio, spoken);
      await tester.pumpWidget(
        MaterialApp(
          home: const Scaffold(),
          initialRoute: '/sources',
          routes: {
            '/sources': (_) => AudioSourcesPage(
              choices: draft,
              platform: const MethodChannelPlatformServices(),
            ),
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.textContaining('Catalogue offline'), findsOneWidget);
      for (final label in ['News Briefs', 'Podcasts']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 9));
        await tester.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Add Custom Audio Source'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, 'Own show');
      await tester.enterText(fields.last, 'https://publisher.org/custom');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(draft.imports.values.map((row) => row['kind']), ['podcast']);
      final button = find.widgetWithText(FilledButton, 'Save Changes');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(prefs.audioChoices, isEmpty);
      final check = find.byType(CheckboxListTile);
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save Changes'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(prefs.audioChoices['imports'], isNotEmpty);
      expect(radio.published.importedShows.map((s) => s.title), ['Own show']);
      expect(tester.takeException(), isNull);
    },
  );
}
