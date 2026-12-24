import 'dart:convert';

import '../models/catalogue.dart';
import '../models/news_article.dart';
import '../platform/platform_services.dart';
import '../../features/audio/domain/spoken_show.dart';
import '../../features/news/data/news_sources.dart';
import 'quickies_store.dart';

class LegacyImport {
  const LegacyImport(this.destination, this.platform);

  final DocumentStore destination;
  final PlatformServices platform;

  Future<int> copyExistingData() async {
    if (await destination.get(Buckets.importMarkers, 'native-v1') != null) {
      return 0;
    }
    final Map<String, Object?>? legacy = await platform.legacySnapshot().timeout(const Duration(seconds: 4));
    if (legacy == null) return 0;
    final DateTime now = DateTime.now();
    int imported = 0;
    for (final (String name, String bucket) in <(String, String)>[
      ('bookmarks', Buckets.bookmarks),
      ('articles', Buckets.articles),
    ]) {
      final Object? rows = legacy[name];
      if (rows is! List<Object?>) continue;
      final List<StoredDocument> decoded = <StoredDocument>[];
      for (final Object? value in rows) {
        final Map<String, Object?> entry = _legacyMap(value);
        final Uri? origin = parseWebUri(entry['originalUrl'] ?? entry['url']);
        final String? headline =
            (entry['headline'] ?? entry['title']) as String?;
        if (origin == null || headline == null || headline.isEmpty) continue;
        final DateTime published = entry['publishedAtMs'] is int
            ? DateTime.fromMillisecondsSinceEpoch(
                entry['publishedAtMs']! as int,
                isUtc: true,
              )
            : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        final NewsArticle article = NewsArticle(
          id: articleId(origin),
          headline: headline,
          url: origin,
          publishedAt: published,
          summary: entry['summary'] as String? ?? '',
          publisher: entry['publisher'] as String? ?? '',
          category: entry['category'] as String? ?? 'World',
          imageUrl: parseWebUri(entry['imageUrl'] ?? entry['image']),
          author: entry['author'] as String?,
          credit: entry['creditText'] as String?,
          feedId: entry['feedId'] as String?,
        );
        if (await destination.get(bucket, article.id) != null) continue;
        final Object? savedAt = entry['savedAtMs'];
        decoded.add(
          StoredDocument(
            article.id,
            article.toJson(),
            bucket == Buckets.bookmarks
                ? (savedAt is int
                      ? DateTime.fromMillisecondsSinceEpoch(savedAt)
                      : now)
                : published,
          ),
        );
      }
      await destination.putMany(bucket, decoded);
      imported += decoded.length;
    }

    final Map<String, Object?> reader = _legacyMap(legacy['preferences']);
    final Map<String, Object?> daily = _legacyMap(legacy['daily']);
    final Map<String, Object?> positions = _legacyMap(legacy['audioPositions']);
    if (await destination.get(Buckets.preferences, 'reader') == null) {
      await destination.put(
        Buckets.preferences,
        StoredDocument('reader', <String, Object?>{
          'region': reader['local_region'] ?? reader['quickies_region'],
          'darkReading':
              reader['dark_reading'] ?? reader['quickies_dark_theme'],
          'research': reader['custom_ai_prompt'],
          if (reader['additional_news_regions']
              case final List<Object?> regions)
            'additionalRegions': regions.whereType<String>().toList(),
          if (reader['feed_category_order'] case final String order)
            'categoryOrder': order.split('|'),
          'hiddenCategories': switch (reader['feed_category_hidden']) {
            final String encoded => encoded.split('|'),
            final List<Object?> values => values.whereType<String>().toList(),
            _ => const <String>[],
          },
          'automaticWeather': daily['automatic_weather'] == true,
          'dailyDisabled': <String>[
            for (final MapEntry<String, Object?> item in daily.entries)
              if (item.key.startsWith('section_') && item.value == false)
                item.key.substring(8),
            if (reader['quickies_daily_disabled'] case final String list)
              ...list.split('|'),
          ],
        }, now),
      );
    }
    for (final MapEntry<String, Object?> entry in positions.entries) {
      if (entry.value is int &&
          await destination.get(Buckets.playbackPositions, entry.key) == null) {
        await destination.put(
          Buckets.playbackPositions,
          StoredDocument(entry.key, <String, Object?>{'ms': entry.value}, now),
        );
      }
    }
    await _stations(legacy['stations'], Buckets.stations, now);
    await _stations(
      _decodeRows(reader['manual_radio_stations']),
      Buckets.manualStations,
      now,
    );
    await _stations(
      _decodeRows(reader['recent_radio_stations']),
      Buckets.recentStations,
      now,
    );
    final Map<String, Object?> spoken = _legacyMap(legacy['spokenFavorites']);
    for (final Object? row in _decodeRows(spoken['items'])) {
      final SpokenShow? show = SpokenShow.fromJson(_legacyMap(row));
      if (show == null ||
          await destination.get(Buckets.showFavorites, show.id) != null) {
        continue;
      }
      await destination.put(
        Buckets.showFavorites,
        StoredDocument(show.id, show.toJson(), now),
      );
    }
    await destination.put(
      Buckets.importMarkers,
      StoredDocument('native-v1', <String, Object?>{'records': imported}, now),
    );
    return imported;
  }

  Future<void> _stations(Object? source, String bucket, DateTime now) async {
    if (source is! List<Object?>) return;
    for (final Object? item in source) {
      final Map<String, Object?> row = _legacyMap(item);
      final String? id = (row['stationUuid'] ?? row['id']) as String?;
      final Uri? url = parseWebUri(row['streamUrl'] ?? row['url']);
      final String? title = row['name'] as String?;
      if (id == null ||
          url == null ||
          title == null ||
          await destination.get(bucket, id) != null) {
        continue;
      }
      final AudioItem audio = AudioItem(
        id: id,
        title: title,
        publisher: title,
        streams: <Uri>[url],
        live: true,
        artwork: parseWebUri(row['favicon']),
      );
      await destination.put(
        bucket,
        StoredDocument(id, <String, Object?>{
          ...audio.toJson(),
          'country': row['countryCode'] ?? row['country'],
          'state': row['state'],
          'city': row['city'],
          'genre': row['genre'] ?? row['tags'],
          'language': row['language'],
        }, now),
      );
    }
  }

  List<Object?> _decodeRows(Object? value) {
    if (value is! String || value.isEmpty) return const <Object?>[];
    try {
      final Object? decoded = jsonDecode(value);
      return decoded is List<Object?> ? decoded : const <Object?>[];
    } on FormatException {
      return const <Object?>[];
    }
  }

  Map<String, Object?> _legacyMap(Object? value) =>
      value is Map<Object?, Object?>
      ? value.map(
          (Object? key, Object? value) =>
              MapEntry<String, Object?>(key.toString(), value),
        )
      : asMap(value);
}
