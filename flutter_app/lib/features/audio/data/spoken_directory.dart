import 'package:quickies/core/data/technical_log.dart';

import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/rss_health.dart';
import '../../news/data/rss_decoder.dart';
import '../domain/audio_filter_options.dart';
import '../domain/audio_normalization.dart';
import '../domain/spoken_search.dart';
import '../domain/spoken_show.dart';
import 'published_audio.dart';

class SpokenFeed {
  const SpokenFeed(this.show, this.episodes);

  final SpokenShow show;
  final List<SpokenEpisode> episodes;
}

class SpokenPage {
  const SpokenPage(this.shows, {this.hasMore = false, this.broadened = false});

  final List<SpokenShow> shows;
  final bool hasMore;
  final bool broadened;
}

class SpokenDirectory {
  SpokenDirectory(
    this.http,
    this.store,
    this.assets,
    this.published, {
    this.filters,
    this.health,
  });

  final BoundedHttp http;
  final RssHealth? health;
  final DocumentStore store;
  final AssetBundle assets;
  final PublishedAudio published;
  final AudioFilterOptions? filters;
  static const int _pageSize = 10;

  final Map<String, (SpokenFeed, DateTime)> _feedMemory =
      <String, (SpokenFeed, DateTime)>{};
  final Map<String, Future<SpokenFeed>> _pendingFeeds =
      <String, Future<SpokenFeed>>{};
  final Map<String, SpokenShow> _enriched = <String, SpokenShow>{};

  SpokenShow enriched(SpokenShow show) => _enriched[show.id] ?? show;
  SpokenFeed? cachedFeed(SpokenShow show) => _feedMemory[show.id]?.$1;

  String preferredCountry = '';
  Future<List<SpokenShow>> _selected(bool briefings) async {
    await published.loaded;
    final blocks=published.blocked(await published.cachedProviders());
    // The source selection already guarantees unique canonical URLs.
    return published.importedShows.where((show)=>
      show.briefing==briefings&&!published.isBlocked(show,blocks)).toList();
  }

  Future<SpokenPage> prepareDefault({required bool briefings,required String country}) async {
    return SpokenPage(await _selected(briefings));
  }

  Future<AudioFilterOptions> filterOptions({
    required bool briefings,
    required AudioFilterOptions base,
  }) async {
    await published.loaded;
    final Set<String> countries = <String>{};
    final Set<String> languages = <String>{};
    for (final SpokenShow show in published.importedShows) {
      if (show.briefing != briefings) continue;
      if (show.country.isNotEmpty) countries.add(show.country.toUpperCase());
      final String lang = normalizeLanguageCode(show.language);
      if (lang.isNotEmpty) languages.add(lang);
    }
    return base.filtered(
      allowedCountries: countries,
      allowedLanguages: languages,
    );
  }

  Future<SpokenPage> searchPage(
    String text, {
    required bool briefings,
    String category = '',
    String country = '',
    String language = '',
    int page = 0,
    void Function(List<SpokenShow>)? onBundled,
    bool Function()? shouldFetchRemote,
    Future<void>? cancellation,
  }) async {
    final filtered = await _searchPage(text,
      briefings: briefings, category: category, country: country, language: language,
      page: page, onBundled: onBundled, shouldFetchRemote: shouldFetchRemote,
      cancellation: cancellation,
    );
    if (filtered.shows.isNotEmpty || text.trim().isEmpty || page > 0) return filtered;
    if (category.isEmpty && country.isEmpty && language.isEmpty) return filtered;
    final broader = await _searchPage(text, briefings: briefings,
      shouldFetchRemote: shouldFetchRemote, cancellation: cancellation,
    );
    return SpokenPage(broader.shows, broadened: broader.shows.isNotEmpty);
  }

  Future<SpokenPage> _searchPage(
    String text, {
    required bool briefings,
    String category = '',
    String country = '',
    String language = '',
    int page = 0,
    void Function(List<SpokenShow>)? onBundled,
    bool Function()? shouldFetchRemote,
    Future<void>? cancellation,
  }) async {
    if (text.trim().isEmpty && category.isEmpty && language.isEmpty) {
      final defaults = await _selected(briefings);
      final offset = page == 0 ? 0 : 12 + (page - 1) * _pageSize;
      final count = page == 0 ? 12 : _pageSize;
      final rows = defaults.skip(offset).take(count).toList();
      if (page == 0) onBundled?.call(rows);
      return SpokenPage(rows, hasMore: defaults.length > offset + count);
    }
    final AudioFilterOptions effectiveFilters =
        filters ??
        const AudioFilterOptions(
          <String, List<AudioChoice>>{},
          <String, List<AudioChoice>>{},
        );
    await published.loaded;
    final List<SpokenShow> chosen = published.importedShows;
    final ParsedAudioQuery parsed = parseAudioQuery(text, effectiveFilters);
    final String effectiveCountry = country.isNotEmpty
        ? country
        : parsed.inferredCountry;
    final String effectiveLanguage = language.isNotEmpty
        ? language
        : parsed.inferredLanguage;
    final String searchText = parsed.tokens.isNotEmpty
        ? parsed.tokens.join(' ')
        : (effectiveCountry.isEmpty && effectiveLanguage.isEmpty ? text : '');
    final SpokenSearch search = SpokenSearch(searchText);

    bool matchesCat(SpokenShow show) =>
        category.isEmpty ||
        show.category.toLowerCase() == category.toLowerCase() ||
        show.category.toLowerCase().contains(category.toLowerCase());

    Future<List<SpokenShow>> matching(Iterable<SpokenShow> shows) async {
      var checked = 0;
      final List<(SpokenShow, int)> found = <(SpokenShow, int)>[];
      for (final SpokenShow show in shows) {
        if (++checked % 128 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (shouldFetchRemote?.call() == false && cancellation != null) return [];
        }
        if (!matchesSpokenFilter(
          show,
          briefings: briefings,
          country: effectiveCountry,
          language: effectiveLanguage,
        )) {
          continue;
        }
        if (!matchesCat(show)) continue;
        final int score = search.relevance(show);
        if (score > 0) found.add((show, score));
      }
      found.sort(((SpokenShow, int) a, (SpokenShow, int) b) {
        if (!briefings &&
            text.trim().isEmpty &&
            category.isEmpty &&
            preferredCountry.isNotEmpty) {
          final localA = a.$1.country.toUpperCase() == preferredCountry;
          final localB = b.$1.country.toUpperCase() == preferredCountry;
          if (localA != localB) return localA ? -1 : 1;
        }
        final int relevance = b.$2.compareTo(a.$2);
        if (relevance != 0) return relevance;
        if (a.$1.featured != b.$1.featured) return a.$1.featured ? -1 : 1;
        final int priority = a.$1.priority.compareTo(b.$1.priority);
        return priority != 0 ? priority : a.$1.title.compareTo(b.$1.title);
      });
      return found.map(((SpokenShow, int) row) => row.$1).toList();
    }

    final blocked=published.blocked(await published.cachedProviders());
    final rows=await matching(chosen.where((show)=>!published.isBlocked(show,blocked)));
    final offset=page*_pageSize;
    final results=rows.skip(offset).take(_pageSize).toList();
    if(page==0) onBundled?.call(results);
    return SpokenPage(results,hasMore:rows.length>offset+results.length);
  }

  List<SpokenShow> _dedupeShows(Iterable<SpokenShow> shows) {
    final Map<String, SpokenShow> byId = <String, SpokenShow>{};
    for (final SpokenShow show in shows) {
      final SpokenShow? existing = byId[show.id];
      if (existing == null) {
        byId[show.id] = show;
      } else {
        byId[show.id] = SpokenShow(
          feed: existing.feed,
          title: existing.title,
          publisher: existing.publisher.isNotEmpty
              ? existing.publisher
              : show.publisher,
          language: existing.language.isNotEmpty
              ? existing.language
              : show.language,
          country: existing.country.isNotEmpty
              ? existing.country
              : show.country,
          category: existing.category.isNotEmpty
              ? existing.category
              : show.category,
          artwork: existing.artwork ?? show.artwork,
          alternateArtwork: (<Uri>{
            ?show.artwork,
            ...existing.alternateArtwork,
            ...show.alternateArtwork,
          }..remove(existing.artwork ?? show.artwork)).take(3).toList(),
          briefing: existing.briefing,
          featured: existing.featured || show.featured,
          priority: existing.priority,
          keywords: existing.keywords.isNotEmpty
              ? existing.keywords
              : show.keywords,
          description: existing.description.isNotEmpty
              ? existing.description
              : show.description,
        );
      }
    }
    return byId.values.toList();
  }

  Future<List<SpokenShow>> search(
    String text, {
    required bool briefings,
    String country = '',
    String language = '',
    void Function(List<SpokenShow>)? onBundled,
  }) async => (await searchPage(
    text,
    briefings: briefings,
    country: country,
    language: language,
    onBundled: onBundled,
  )).shows;

  // Location is only used to rank existing metadata. Never send it to discovery.
  static int briefingRank(SpokenShow show, String country, String language,
      Iterable<String> places, {String? province}) {
    final code=show.country;
    final metadata = [show.title, show.publisher, show.keywords].join(' ').toLowerCase();
    bool matches(String name) {
      final term = name.trim().toLowerCase();
      return term.length >= 3 && (code.isEmpty || code == country) &&
        RegExp(r'(?:^|[^a-z0-9])' + RegExp.escape(term) + r'(?:$|[^a-z0-9])').hasMatch(metadata);
    }
    final local = places.any(matches);
    final regional = province != null && matches(province);
    final lang = show.language.isEmpty
        ? ''
        : normalizeLanguageCode(show.language);
    final national = country.isNotEmpty && code == country;
    return (local ? 0 : regional ? 10 : national ? 20 : 30) +
        (show.category.toLowerCase() == 'headlines' ? 0 : 4) +
        (lang == language ? 0 : lang.isEmpty ? 1 : 2);
  }

  Future<List<AudioItem>> latestForLocale({
    required String country,
    required String language,
    Iterable<String> places = const [], String? province,
  }) async {
    final (defaults, saved) = await (_selected(true), favorites()).wait;
    final all = _dedupeShows(defaults);
    final favoritesIds = saved.map((show) => show.id).toSet();
    final ranks = {for (final show in all) show.id:
        briefingRank(show, country, language, places, province: province) * 2 +
          (favoritesIds.contains(show.id) ? 0 : 1)};
    all.sort((a,b) => ranks[a.id]!.compareTo(ranks[b.id]!));
    final candidates = <SpokenShow>[];
    for (var level = 0; level < 4; level++) {
      candidates.addAll(all.where((show) => ranks[show.id]! ~/ 20 == level).take(3));
    }
    final result = <AudioItem>[];
    for (var i = 0; i < candidates.length && result.isEmpty; i += 3) {
      result.addAll(await latest(candidates.skip(i).take(3).toList()));
    }
    return result;
  }

  Future<List<SpokenEpisode>> episodes(SpokenShow show) async =>
      (await episodeFeed(show)).episodes;

  Future<SpokenFeed> episodeFeed(SpokenShow show) {
    final (SpokenFeed, DateTime)? mem = _feedMemory[show.id];
    final Duration maxAge = show.briefing
        ? const Duration(minutes: 5)
        : const Duration(minutes: 45);
    if (mem != null && DateTime.now().difference(mem.$2) < maxAge) {
      return Future<SpokenFeed>.value(mem.$1);
    }
    return _pendingFeeds.putIfAbsent(show.id, () async {
      try {
        final SpokenFeed feed = await _loadFeed(show, maxAge);
        if (feed.episodes.isNotEmpty) _feedMemory[show.id] = (feed, DateTime.now());
        _enriched[show.id] = feed.show;
        return feed;
      } finally {
        _pendingFeeds.remove(show.id);
      }
    });
  }

  Future<SpokenFeed> _loadFeed(SpokenShow show, Duration maxAge) async {
    final String bucketKey = 'episodes:${show.id}';
    final DateTime now = DateTime.now();
    StoredDocument? cache;
    try {
      cache = await store.get(Buckets.providerCache, bucketKey).timeout(const Duration(milliseconds: 500));
    } on Object {
      cache = null;
    }
    final stored = cache?.payload['rss'];
    final xml = stored is String ? stored : null;
    final watch = Stopwatch()..start();
    final op = show.briefing ? Op.briefs : Op.podcasts;
    final sourceKey = articleId(show.feed).substring(0, 12);
    final stale = xml == null || cache == null || now.difference(cache.updatedAt) > maxAge;
    if (stale) {
      try {
        final String fresh = await http.text(
          show.feed,
          limit: 12 * 1024 * 1024,
          deadline: Duration(seconds: show.briefing ? 3 : 6),
        );
        final parsed = parseFeedXml(fresh, show);
        if (parsed.episodes.isEmpty) throw const FormatException();
        tech.event(op, sourceKey: sourceKey, stage: Stage.completed, source: Origin.internet,
            received: parsed.episodes.length, ms: watch.elapsedMilliseconds);
        health?.success('podcast_feed', 'podcast_publisher');
        if (fresh.length < 750000) {
          try {
            await store.put(
              Buckets.providerCache,
              StoredDocument(bucketKey, <String, Object?>{'rss': fresh}, now),
            );
          } on Object {
            // Ignore cache write errors so episode loading succeeds.
          }
        }
        return parsed;
      } on Object catch (error) {
        tech.event(op, sourceKey: sourceKey, stage: Stage.fetch, source: Origin.internet,
            error: error, status: error is HttpFailure ? error.status : 0, ms: watch.elapsedMilliseconds);
        health?.failure('podcast_feed', 'podcast_publisher', error);
        if (xml == null) return SpokenFeed(show, const <SpokenEpisode>[]);
      }
    }
    try {
      final parsed = parseFeedXml(xml, show);
      tech.event(op, sourceKey: sourceKey, source: Origin.cache,
          stage: stale ? Stage.recovered : Stage.cached,
          received: parsed.episodes.length);
      return parsed;
    } on Object {
      return SpokenFeed(show, const <SpokenEpisode>[]);
    }
  }

  SpokenFeed parseFeedXml(String xml, SpokenShow source) {
    final XmlDocument document = XmlDocument.parse(xml);
    final XmlElement? root = document.children
        .whereType<XmlElement>()
        .where(
          (XmlElement e) => e.name.local == 'rss' || e.name.local == 'feed',
        )
        .firstOrNull;
    final XmlElement channel =
        root?.childElements
            .where((XmlElement e) => e.name.local == 'channel')
            .firstOrNull ??
        root ??
        document.rootElement;

    final Uri? art = _channelArtwork(channel, source.feed);
    final String channelTitle = cleanFeedText(_text(channel, 'title'));
    final String channelAuthor = cleanFeedText(_text(channel, 'author'));
    final SpokenShow show = SpokenShow(
      feed: source.feed,
      title: source.title.isNotEmpty ? source.title : channelTitle,
      publisher: source.publisher.isNotEmpty ? source.publisher : channelAuthor,
      language: source.language.isNotEmpty
          ? source.language
          : _text(channel, 'language'),
      country: source.country,
      category: source.category,
      artwork: source.artwork ?? art,
      alternateArtwork: (<Uri>{
        ?art,
        ...source.alternateArtwork,
      }..remove(source.artwork ?? art)).take(3).toList(),
      briefing: source.briefing,
      featured: source.featured,
      priority: source.priority,
      keywords: source.keywords,
      description: source.description.isNotEmpty
          ? source.description
          : cleanFeedText(
              _textAny(channel, const <String>[
                'description',
                'subtitle',
                'summary',
              ]),
            ),
    );

    final Set<Uri> used = <Uri>{};
    final List<SpokenEpisode> episodes = <SpokenEpisode>[];
    final Iterable<XmlElement> items = channel.childElements.where(
      (XmlElement node) =>
          node.name.local == 'item' || node.name.local == 'entry',
    );
    final Iterable<XmlElement> fallbackItems = items.isNotEmpty
        ? items
        : document.descendants.whereType<XmlElement>().where(
            (XmlElement node) =>
                node.name.local == 'item' || node.name.local == 'entry',
          );
    for (final XmlElement item in fallbackItems.take(400)) {
      final Uri? audio = _enclosure(item, source.feed);
      final String title = cleanFeedText(_text(item, 'title'));
      if (audio == null || title.isEmpty || !used.add(audio)) continue;
      final String rawDate = _textAny(item, const <String>[
        'pubDate',
        'published',
        'updated',
        'date',
      ]);
      final DateTime? published = feedDate(rawDate);
      final String id = _textAny(item, const <String>['guid', 'id']);
      final String key = id.isEmpty ? articleId(audio) : '${show.id}:$id';
      final String summary = cleanFeedText(
        _textAny(item, const <String>[
          'description',
          'summary',
          'subtitle',
          'encoded',
        ]),
      );
      episodes.add(
        SpokenEpisode(
          AudioItem(
            id: key,
            sourceId: show.id,
            favoriteSource: show.toJson(),
            briefing: show.briefing,
            subtitle: show.title,
            title: title,
            publisher: show.publisher.isEmpty ? show.title : show.publisher,
            streams: <Uri>[audio],
            live: false,
            artwork: show.artwork ?? _itemArtwork(item, source.feed),
            duration: _duration(_text(item, 'duration')),
          ),
          published,
          summary,
        ),
      );
    }
    episodes.sort(
      (SpokenEpisode a, SpokenEpisode b) =>
          (b.published?.millisecondsSinceEpoch ?? 0).compareTo(
            a.published?.millisecondsSinceEpoch ?? 0,
          ),
    );
    return SpokenFeed(show, episodes);
  }

  Future<List<AudioItem>> latest(List<SpokenShow> sources) async {
    final DateTime cutoff = DateTime.now().subtract(const Duration(hours: 72));
    final Set<String> blocked = published.blocked(await published.cachedProviders());
    final List<SpokenShow> eligible = sources
        .where(
          (SpokenShow show) =>
              show.briefing && !published.isBlocked(show, blocked),
        )
        .take(10)
        .toList();
    final List<SpokenFeed?> feeds = await Future.wait(
      eligible.map((SpokenShow show) async {
        try {
          return await episodeFeed(show).timeout(const Duration(seconds: 4));
        } on Object {
          return null;
        }
      }),
    );
    final List<AudioItem> result = <AudioItem>[];
    final Set<Uri> seen = <Uri>{};
    for (final SpokenFeed? feed in feeds) {
      if (feed == null) continue;
      final SpokenEpisode? item =
          feed.episodes
              .where((SpokenEpisode e) => e.published?.isAfter(cutoff) == true &&
                  !e.published!.isAfter(DateTime.now().add(const Duration(minutes: 15))))
              .firstOrNull;
      if (item != null && item.item.streams.isNotEmpty && seen.add(item.item.streams.first)) {
        result.add(item.item);
      }
    }
    return result;
  }

  Future<List<SpokenShow>> favorites() => audioCache(() async {
    final favorites = <SpokenShow>[];
    final blocked = published.blocked(await published.cachedProviders());
    for (final row in await store.read(Buckets.showFavorites)) {
      try {
        final show = SpokenShow.fromJson(row.payload);
        if (show != null && !published.isBlocked(show,blocked)) favorites.add(show);
      } on Object catch (error, stack) {
        tech.event(Op.podcasts, source: Origin.cache, error: error, stack: stack);
      }
    }
    return favorites;
  }, <SpokenShow>[]);

  Future<void> toggleFavorite(SpokenShow show) async {
    if (await store.get(Buckets.showFavorites, show.id) != null) {
      await store.delete(Buckets.showFavorites, show.id);
    } else {
      await store.put(
        Buckets.showFavorites,
        StoredDocument(show.id, show.toJson(), DateTime.now()),
      );
    }
  }

  Uri? _channelArtwork(XmlElement channel, Uri feed) {
    for (final XmlElement element in channel.childElements) {
      if (element.name.local == 'image') {
        final String? href = element.getAttribute('href');
        if (href != null && href.trim().isNotEmpty) {
          final Uri? parsed = parseWebUri(feed.resolve(href.trim()).toString());
          if (parsed != null) return parsed;
        }
        final String nestedUrl = _text(element, 'url');
        if (nestedUrl.isNotEmpty) {
          final Uri? parsed = parseWebUri(
            feed.resolve(nestedUrl.trim()).toString(),
          );
          if (parsed != null) return parsed;
        }
      }
    }
    return null;
  }

  Uri? _itemArtwork(XmlElement item, Uri feed) {
    for (final XmlElement element in item.childElements) {
      if (element.name.local == 'image') {
        final String? href = element.getAttribute('href');
        if (href != null && href.trim().isNotEmpty) {
          final Uri? parsed = parseWebUri(feed.resolve(href.trim()).toString());
          if (parsed != null) return parsed;
        }
      }
    }
    return null;
  }

  Uri? _enclosure(XmlElement item, Uri feed) {
    for (final XmlElement element in item.childElements) {
      final String local = element.name.local;
      final bool isEnclosure = local == 'enclosure';
      final bool isLinkEnclosure =
          local == 'link' && element.getAttribute('rel') == 'enclosure';
      final bool isMediaContent =
          local == 'content' && element.name.prefix == 'media';
      if (!isEnclosure && !isLinkEnclosure && !isMediaContent) continue;
      final String type = (element.getAttribute('type') ?? '')
          .trim()
          .toLowerCase();
      if (type.isNotEmpty &&
          !type.startsWith('audio/') &&
          type != 'application/octet-stream') {
        continue;
      }
      final String? raw = element.getAttribute(
        isLinkEnclosure ? 'href' : 'url',
      );
      if (raw == null || raw.trim().isEmpty) continue;
      Uri? audio = parseWebUri(feed.resolve(raw.trim()).toString());
      if (audio == null) continue;
      if (audio.host == 'open.live.bbc.co.uk' &&
          audio.path.startsWith('/mediaselector/') &&
          audio.path.contains('/proto/http/')) {
        audio = audio.replace(
          scheme: 'https',
          port: 443,
          path: audio.path.replaceFirst('/proto/http/', '/proto/https/'),
        );
      }
      return audio;
    }
    return null;
  }

  String _text(XmlElement item, String name) =>
      item.childElements
          .where((XmlElement entry) => entry.name.local == name)
          .firstOrNull
          ?.innerText
          .trim() ??
      '';

  String _textAny(XmlElement item, List<String> names) {
    for (final String name in names) {
      final String value = _text(item, name);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  Duration? _duration(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final double? plainSeconds = double.tryParse(trimmed);
    if (plainSeconds != null && plainSeconds >= 0) {
      return Duration(seconds: plainSeconds.round());
    }
    int seconds = 0;
    for (final String part in trimmed.split(':')) {
      final int? number = int.tryParse(part.trim());
      if (number == null || number < 0) return null;
      seconds = seconds * 60 + number;
    }
    return Duration(seconds: seconds);
  }
}

bool matchesSpokenFilter(
  SpokenShow show, {
  required bool briefings,
  String country = '',
  String language = '',
}) {
  if (show.briefing != briefings) return false;
  if (country.isNotEmpty &&
      show.country.toUpperCase() != country.toUpperCase()) {
    return false;
  }
  if (language.isEmpty) return true;
  final String showLang = show.language.trim().toLowerCase();
  if (showLang.isEmpty) return false;
  final List<String> aliases = languageAliasesFor(language);
  final String base = showLang.split('-').first;
  return aliases.contains(showLang) || aliases.contains(base);
}
