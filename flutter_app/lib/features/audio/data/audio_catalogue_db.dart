import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/audio_filter_options.dart';
import '../domain/audio_normalization.dart';
import '../domain/radio_station.dart';
import '../domain/spoken_show.dart';

class AudioCatalogueStats {
  const AudioCatalogueStats({
    required this.radioCount,
    required this.podcastCount,
    required this.briefingCount,
    required this.indexCount,
  });

  final int radioCount;
  final int podcastCount;
  final int briefingCount;
  final int indexCount;

  int get totalRecords => radioCount + podcastCount + briefingCount;
}

class AudioCatalogueDb {
  AudioCatalogueDb._(this.database);

  static const String _assetPath = 'assets/audio/quickies_audio.db.gz';
  static const String _dbFilename = 'quickies_audio.db';
  static const String versionMarker = '2026-12-17-v1';

  static const List<String> _requiredIndexes = <String>[
    'idx_radio_name',
    'idx_radio_country',
    'idx_radio_language',
    'idx_podcast_title',
    'idx_podcast_language',
    'idx_podcast_category',
    'idx_news_country',
    'idx_news_language',
    'idx_news_category',
  ];

  final Database database;

  static Future<bool> isBundledReady() async {
    try {
      final String dir = await getDatabasesPath();
      final String dbPath = p.join(dir, _dbFilename);
      final File dbFile = File(dbPath);
      final File versionFile = File('$dbPath.version');
      return dbFile.existsSync() &&
          dbFile.lengthSync() > 1024 * 1024 &&
          versionFile.existsSync() &&
          versionFile.readAsStringSync().trim() == versionMarker;
    } on Object {
      return false;
    }
  }

  static Future<AudioCatalogueDb?> openBundled(
    AssetBundle assets, {
    void Function(double progress, String status, String subtitle)? onProgress,
  }) async {
    try {
      final String dir = await getDatabasesPath();
      final String dbPath = p.join(dir, _dbFilename);
      final File dbFile = File(dbPath);
      final File versionFile = File('$dbPath.version');

      for (int attempt = 0; attempt < 2; attempt++) {
        final bool ready =
            attempt == 0 &&
            dbFile.existsSync() &&
            dbFile.lengthSync() > 1024 * 1024 &&
            versionFile.existsSync() &&
            versionFile.readAsStringSync().trim() == versionMarker;
        if (!ready) {
          onProgress?.call(
            0.10,
            'Preparing your audio experience...',
            'Listen to free worldwide radio, news & podcasts.',
          );
          final ByteData compressed = await assets.load(_assetPath);
          final Uint8List rawCompressed = compressed.buffer.asUint8List(
            compressed.offsetInBytes,
            compressed.lengthInBytes,
          );
          onProgress?.call(
            0.28,
            'Loading worldwide radio stations...',
            'Discover radio stations from around the world.',
          );
          await Isolate.run<void>(() async {
            final File tempFile = File('$dbPath.tmp');
            await tempFile.parent.create(recursive: true);
            final IOSink sink = tempFile.openWrite();
            try {
              await sink.addStream(
                Stream<List<int>>.fromIterable(
                  Iterable<List<int>>.generate(
                    (rawCompressed.length + 65535) ~/ 65536,
                    (int index) {
                      final int start = index * 65536;
                      final int end = start + 65536;
                      return Uint8List.sublistView(
                        rawCompressed,
                        start,
                        end < rawCompressed.length ? end : rawCompressed.length,
                      );
                    },
                  ),
                ).transform(gzip.decoder),
              );
            } finally {
              await sink.close();
            }
          });
          final File tempFile = File('$dbPath.tmp');
          if (dbFile.existsSync()) await dbFile.delete();
          await tempFile.rename(dbPath);
        }

        Database? db;
        try {
          db = await openDatabase(dbPath, readOnly: true);
          final AudioCatalogueDb instance = AudioCatalogueDb._(db);
          onProgress?.call(0.90, 'Opening catalogue index…', '');
          if (ready) {
            await db.rawQuery('SELECT stationuuid FROM radio LIMIT 1');
            await db.rawQuery('SELECT url FROM podcasts LIMIT 1');
            await db.rawQuery('SELECT url FROM news_briefs LIMIT 1');
            return instance;
          }
          if (await instance.verifyIntegrity() != null) {
            await versionFile.writeAsString(versionMarker, flush: true);
            return instance;
          }
        } on Exception {
          // Retry unreadable extracted data from the bundled asset.
        }
        await db?.close();
        if (dbFile.existsSync()) await dbFile.delete();
        if (versionFile.existsSync()) await versionFile.delete();
      }
      return null;
    } on Object {
      return null;
    }
  }

  Future<AudioCatalogueStats?> verifyIntegrity() async {
    try {
      final List<Map<String, Object?>> check = await database.rawQuery(
        'PRAGMA quick_check',
      );
      final String status =
          (check.firstOrNull?.values.firstOrNull as String? ?? '')
              .toLowerCase();
      if (status != 'ok') return null;

      final List<Map<String, Object?>> master = await database.rawQuery(
        "SELECT name, type FROM sqlite_master WHERE type IN ('index', 'view')",
      );
      final Set<String> indexes = <String>{};
      bool hasView = false;
      for (final Map<String, Object?> row in master) {
        final String name = (row['name'] as String? ?? '').trim();
        final String type = (row['type'] as String? ?? '').trim();
        if (type == 'index') indexes.add(name);
        if (type == 'view' && name == 'catalogue_filters') hasView = true;
      }
      if (!hasView || !_requiredIndexes.every(indexes.contains)) return null;

      final int radioCount =
          Sqflite.firstIntValue(
            await database.rawQuery('SELECT COUNT(*) FROM radio'),
          ) ??
          0;
      final int podcastCount =
          Sqflite.firstIntValue(
            await database.rawQuery('SELECT COUNT(*) FROM podcasts'),
          ) ??
          0;
      final int briefingCount =
          Sqflite.firstIntValue(
            await database.rawQuery('SELECT COUNT(*) FROM news_briefs'),
          ) ??
          0;
      if (radioCount <= 0 || podcastCount <= 0 || briefingCount <= 0) {
        return null;
      }

      return AudioCatalogueStats(
        radioCount: radioCount,
        podcastCount: podcastCount,
        briefingCount: briefingCount,
        indexCount: indexes.length,
      );
    } on Object {
      return null;
    }
  }

  static Future<AudioCatalogueDb> openFile(
    String path, {
    DatabaseFactory? factory,
  }) async {
    final DatabaseFactory engine = factory ?? databaseFactory;
    final Database db = await engine.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    return AudioCatalogueDb._(db);
  }

  Future<void> close() => database.close();

  Future<List<RadioStation>> searchRadio({
    required AudioFilterOptions filters,
    String query = '',
    String category = '',
    String language = '',
    String country = '',
    int limit = 40,
    int offset = 0,
  }) async {
    final ParsedAudioQuery parsed = parseAudioQuery(query, filters);
    final String effectiveCountry = country.isNotEmpty
        ? country
        : parsed.inferredCountry;
    final String effectiveLanguage = language.isNotEmpty
        ? language
        : parsed.inferredLanguage;

    final List<String> where = <String>[
      "(url_resolved <> '' OR url <> '')",
      "name <> ''",
    ];
    final List<Object?> args = <Object?>[];

    if (effectiveCountry.isNotEmpty) {
      where.add('UPPER(countrycode) = ?');
      args.add(effectiveCountry.toUpperCase());
    }
    if (effectiveLanguage.isNotEmpty) {
      final List<String> aliases = languageAliasesFor(effectiveLanguage);
      final List<String> langClauses = <String>[];
      for (final String alias in aliases) {
        langClauses.add("',' || LOWER(languagecodes) || ',' LIKE ?");
        args.add('%,$alias,%');
        if (alias.length > 3) {
          langClauses.add('LOWER(language) LIKE ?');
          args.add('%$alias%');
        } else {
          langClauses.add(
            "',' || LOWER(REPLACE(language, ' ', '')) || ',' LIKE ?",
          );
          args.add('%,$alias,%');
        }
      }
      where.add('(${langClauses.join(' OR ')})');
    }
    if (category.isNotEmpty) {
      where.add('(LOWER(tags) LIKE ? OR LOWER(name) LIKE ?)');
      final String cat = '%${category.toLowerCase()}%';
      args.add(cat);
      args.add(cat);
    }
    for (final String token in parsed.tokens) {
      final String like = '%$token%';
      where.add(
        '(LOWER(name) LIKE ? OR LOWER(state) LIKE ? OR LOWER(tags) LIKE ? OR LOWER(countrycode) LIKE ? OR LOWER(language) LIKE ?)',
      );
      args.addAll(<Object?>[like, like, like, like, like]);
    }

    final List<Map<String, Object?>> rows = await database.rawQuery(
      '''
      SELECT stationuuid, name, countrycode, languagecodes, language, state, url_resolved, url, favicon, tags
      FROM radio
      WHERE ${where.join(' AND ')}
      ORDER BY CAST(votes AS INTEGER) DESC, name ASC, stationuuid ASC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[...args, limit, offset],
    );

    final List<RadioStation> stations = <RadioStation>[];
    for (final Map<String, Object?> row in rows) {
      final String id = (row['stationuuid'] as String? ?? '').trim();
      final String name = (row['name'] as String? ?? '').trim();
      if (id.isEmpty || name.isEmpty) continue;
      final List<Uri> streams = <Uri>{
        ?parseWebUri(row['url_resolved']),
        ?parseWebUri(row['url']),
      }.toList();
      if (streams.isEmpty) continue;
      final String rawLang =
          (row['languagecodes'] as String? ?? '').trim().isNotEmpty
          ? (row['languagecodes'] as String)
          : (row['language'] as String? ?? '');
      final List<String> langNames = splitLanguageCodes(rawLang)
          .map((String code) => filters.languageLabel(code))
          .where((String label) => label.isNotEmpty)
          .toList();
      stations.add(
        RadioStation(
          AudioItem(
            id: id,
            title: name,
            publisher: name,
            streams: streams,
            live: true,
            artwork: parseWebUri(row['favicon']),
          ),
          state: (row['state'] as String? ?? '').trim(),
          country: (row['countrycode'] as String? ?? '').trim().toUpperCase(),
          genre: (row['tags'] as String? ?? '').trim(),
          language: langNames.isNotEmpty
              ? langNames.join(', ')
              : (row['language'] as String? ?? '').trim(),
        ),
      );
    }
    return stations;
  }

  Future<List<SpokenShow>> searchPodcasts({
    required AudioFilterOptions filters,
    String query = '',
    String category = '',
    String language = '',
    String country = '',
    int limit = 40,
    int offset = 0,
  }) async {
    if (country.isNotEmpty) {
      // Podcast Index rows do not carry a country column; records without country
      // are shown under All Countries.
      return const <SpokenShow>[];
    }
    final ParsedAudioQuery parsed = parseAudioQuery(query, filters);
    final String effectiveLanguage = language.isNotEmpty
        ? language
        : parsed.inferredLanguage;

    final List<String> where = <String>["url <> ''", "title <> ''"];
    final List<Object?> args = <Object?>[];

    if (effectiveLanguage.isNotEmpty) {
      final List<String> aliases = languageAliasesFor(effectiveLanguage);
      final List<String> langClauses = <String>[];
      for (final String alias in aliases) {
        langClauses.add('LOWER(language) = ?');
        args.add(alias);
        if (alias.length <= 3) {
          langClauses.add('LOWER(language) LIKE ?');
          args.add('$alias-%');
        }
      }
      where.add('(${langClauses.join(' OR ')})');
    }
    if (category.isNotEmpty) {
      final List<String> keywords = podcastCategoryKeywords(category);
      final List<String> catClauses = <String>[];
      for (final String kw in keywords) {
        catClauses.add('LOWER(category1) LIKE ?');
        args.add('%$kw%');
        catClauses.add('LOWER(category2) LIKE ?');
        args.add('%$kw%');
      }
      where.add('(${catClauses.join(' OR ')})');
    }
    if (parsed.inferredCountry.isNotEmpty) {
      final List<String> cAliases = countryAliasesFor(parsed.inferredCountry)
          .where((String a) => a.length > 2)
          .toList();
      if (cAliases.isNotEmpty) {
        final List<String> cClauses = <String>[];
        for (final String ca in cAliases) {
          final String like = '%$ca%';
          cClauses.add(
            '(LOWER(title) LIKE ? OR LOWER(author) LIKE ? OR LOWER(description) LIKE ?)',
          );
          args.addAll(<Object?>[like, like, like]);
        }
        where.add('(${cClauses.join(' OR ')})');
      }
    }
    for (final String token in parsed.tokens) {
      final String like = '%$token%';
      where.add(
        '(LOWER(title) LIKE ? OR LOWER(author) LIKE ? OR LOWER(category1) LIKE ? OR LOWER(description) LIKE ?)',
      );
      args.addAll(<Object?>[like, like, like, like]);
    }

    final List<Map<String, Object?>> rows = await database.rawQuery(
      '''
      SELECT title, url, author, artwork, language, category1, description
      FROM podcasts
      WHERE ${where.join(' AND ')}
      ORDER BY CAST(popularityScore AS INTEGER) DESC, CAST(episodeCount AS INTEGER) DESC, title ASC, url ASC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[...args, limit, offset],
    );

    final List<SpokenShow> shows = <SpokenShow>[];
    for (final Map<String, Object?> row in rows) {
      final Uri? feed = parseWebUri(row['url']);
      final String title = (row['title'] as String? ?? '').trim();
      if (feed == null || title.isEmpty) continue;
      final String rawCat = (row['category1'] as String? ?? '').trim();
      shows.add(
        SpokenShow(
          feed: feed,
          title: title,
          publisher: (row['author'] as String? ?? '').trim(),
          language: normalizeLanguageCode(row['language'] as String? ?? ''),
          category: normalizePodcastCategory(rawCat),
          artwork: parseWebUri(row['artwork']),
          briefing: false,
          description: (row['description'] as String? ?? '').trim(),
        ),
      );
    }
    return shows;
  }

  Future<List<SpokenShow>> searchNewsBriefs({
    required AudioFilterOptions filters,
    String query = '',
    String category = '',
    String language = '',
    String country = '',
    int limit = 40,
    int offset = 0,
  }) async {
    final ParsedAudioQuery parsed = parseAudioQuery(query, filters);
    final String effectiveCountry = country.isNotEmpty
        ? country
        : parsed.inferredCountry;
    final String effectiveLanguage = language.isNotEmpty
        ? language
        : parsed.inferredLanguage;

    final List<String> where = <String>[
      "health = 'Active'",
      "url <> ''",
      "title <> ''",
    ];
    final List<Object?> args = <Object?>[];

    if (effectiveCountry.isNotEmpty) {
      where.add('UPPER(country) = ?');
      args.add(effectiveCountry.toUpperCase());
    }
    if (effectiveLanguage.isNotEmpty) {
      final List<String> aliases = languageAliasesFor(effectiveLanguage);
      final List<String> langClauses = <String>[];
      for (final String alias in aliases) {
        langClauses.add('LOWER(language) = ?');
        args.add(alias);
        if (alias.length <= 3) {
          langClauses.add('LOWER(language) LIKE ?');
          args.add('$alias-%');
        }
      }
      where.add('(${langClauses.join(' OR ')})');
    }
    if (category.isNotEmpty) {
      where.add('LOWER(category) = ?');
      args.add(category.toLowerCase());
    }
    for (final String token in parsed.tokens) {
      final String like = '%$token%';
      if (token == 'news') {
        where.add(
          "(LOWER(title) LIKE ? OR LOWER(publisher) LIKE ? OR LOWER(category) LIKE ? OR LOWER(category) = 'headlines' OR LOWER(country) LIKE ?)",
        );
      } else {
        where.add(
          '(LOWER(title) LIKE ? OR LOWER(publisher) LIKE ? OR LOWER(category) LIKE ? OR LOWER(country) LIKE ?)',
        );
      }
      args.addAll(<Object?>[like, like, like, like]);
    }

    final List<Map<String, Object?>> rows = await database.rawQuery(
      '''
      SELECT title, publisher, url, language, country, artwork, category
      FROM news_briefs
      WHERE ${where.join(' AND ')}
      ORDER BY CASE WHEN age_days IS NULL THEN 9999 ELSE age_days END ASC, title ASC, url ASC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[...args, limit, offset],
    );

    final List<SpokenShow> shows = <SpokenShow>[];
    for (final Map<String, Object?> row in rows) {
      final Uri? feed = parseWebUri(row['url']);
      final String title = (row['title'] as String? ?? '').trim();
      if (feed == null || title.isEmpty) continue;
      shows.add(
        SpokenShow(
          feed: feed,
          title: title,
          publisher: (row['publisher'] as String? ?? '').trim(),
          language: normalizeLanguageCode(row['language'] as String? ?? ''),
          country: (row['country'] as String? ?? '').trim().toUpperCase(),
          category: normalizeNewsBriefCategory(
            row['category'] as String? ?? '',
          ),
          artwork: parseWebUri(row['artwork']),
          briefing: true,
        ),
      );
    }
    return shows;
  }

  Future<({Set<String> countries, Set<String> languages})> availableFilters(
    String section,
  ) async {
    final Set<String> countries = <String>{};
    final Set<String> languages = <String>{};
    final List<Map<String, Object?>> rows = await database.rawQuery(
      'SELECT filter, value FROM catalogue_filters WHERE section = ?',
      <Object?>[section],
    );
    for (final Map<String, Object?> row in rows) {
      final String filter = (row['filter'] as String? ?? '').trim();
      final String value = (row['value'] as String? ?? '').trim();
      if (value.isEmpty) continue;
      if (filter == 'country') {
        countries.add(value.toUpperCase());
      } else if (filter == 'language') {
        final String norm = normalizeLanguageCode(value);
        if (norm.isNotEmpty) languages.add(norm);
      }
    }
    if (section == 'radio') {
      final List<Map<String, Object?>> langRows = await database.rawQuery(
        "SELECT DISTINCT languagecodes FROM radio WHERE languagecodes <> '' LIMIT 500",
      );
      for (final Map<String, Object?> row in langRows) {
        languages.addAll(
          splitLanguageCodes(row['languagecodes'] as String? ?? ''),
        );
      }
    }
    return (countries: countries, languages: languages);
  }
}
