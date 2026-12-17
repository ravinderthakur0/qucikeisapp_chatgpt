import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../../news/data/news_sources.dart';
import '../../news/data/rss_decoder.dart';
import '../domain/radio_station.dart';
import '../domain/spoken_show.dart';
import 'published_audio.dart';

class SpokenDirectory {
  SpokenDirectory(this.http, this.store, this.assets, this.published);

  final BoundedHttp http;
  final DocumentStore store;
  final AssetBundle assets;
  final PublishedAudio published;
  Future<List<SpokenShow>>? _catalogue;
  DateTime? _lastAppleRequest;
  DateTime? _appleBackoff;

  Future<List<SpokenShow>> catalogue() => _catalogue ??= _readCatalogue();

  Future<List<SpokenShow>> _readCatalogue() async {
    final Object? bundled = jsonDecode(await assets.loadString('assets/audio/catalogue-v1.json'));
    final Object? popular = jsonDecode(await assets.loadString('assets/audio/popular-podcasts.json'));
    final Map<String, Object?> featured = asMap(asMap(popular)['featured']);
    final Object? records = asMap(bundled)['sources'];
    final Map<String, SpokenShow> shows = <String, SpokenShow>{};

    if (records is List<Object?>) {
      for (final Map<String, Object?> entry in records.whereType<Map<String, Object?>>()) {
        final Object? alias = featured[entry['title']];
        final List<Object?> values = alias is List<Object?> ? alias : <Object?>[];
        final SpokenShow? show = SpokenShow.fromJson(<String, Object?>{
          ...entry, if (values.length > 1) 'priority': values[1], if (values.isNotEmpty) 'featured': true,
        }, keywords: values.firstOrNull as String? ?? '');
        if (show != null) shows.putIfAbsent(show.id, () => show);
      }
    }

    final List<SpokenShow> result = shows.values.toList();
    result.sort((SpokenShow a, SpokenShow b) {
      if (a.featured != b.featured) return a.featured ? -1 : 1;
      final int priority = a.priority.compareTo(b.priority);
      return priority == 0 ? a.title.compareTo(b.title) : priority;
    });
    return result;
  }

  Future<List<SpokenShow>> search(String text, {required bool briefings, String country = '', String language = '', void Function(List<SpokenShow>)? onBundled}) async {
    final List<SpokenShow> bundled = await catalogue();
    List<SpokenShow> matching(Iterable<SpokenShow> shows) => shows.where((SpokenShow show) =>
      show.briefing == briefings &&
      (country.isEmpty || show.country.toUpperCase() == country.toUpperCase()) &&
      (language.isEmpty || show.language.split('-').first.toLowerCase() == language.toLowerCase()) &&
      _matchesShow(show, text)
    ).toList();
    if (onBundled != null) {
      final Set<String> knownBlocks = published.blocked(await published.cachedProviders());
      onBundled(matching(bundled.where((SpokenShow show) => !published.isBlocked(show, knownBlocks))));
    }
    final Future<Map<String, Object?>> settings = published.providers();
    final List<SpokenShow> configured = await published.sources();
    final Map<String, Object?> providers = await settings;
    final Set<String> blocked = published.blocked(providers);
    final List<SpokenShow> local = matching(<String, SpokenShow>{
      for (final SpokenShow show in bundled) show.id: show,
      for (final SpokenShow show in configured) show.id: show,
    }.values.where((SpokenShow show) => !published.isBlocked(show, blocked)));
    if (briefings || text.trim().length < 2 || providers['apple'] == false) return local;
    final List<SpokenShow> remote = await _apple(text, country.isNotEmpty ? country : 'US');
    return <String, SpokenShow>{
      for (final SpokenShow show in local) show.id: show,
      for (final SpokenShow show in matching(remote))
        if (!published.isBlocked(show, blocked) && !local.any((SpokenShow item) => item.id == show.id)) show.id: show,
    }.values.toList();
  }

  bool _matchesShow(SpokenShow show, String text) {
    final String key = radioSearchKey(text);
    if (key.isEmpty) return true;
    final String candidate = radioSearchKey('${show.title} ${show.publisher} ${show.keywords} ${show.category}');
    return key.split(' ').every(candidate.contains);
  }

  Future<List<SpokenShow>> _apple(String text, String country) async {
    final Uri url = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': text, 'country': country.toLowerCase(), 'media': 'podcast', 'entity': 'podcast', 'limit': '60',
    });
    final String key = 'podcasts:$url';
    final DateTime now = DateTime.now();
    final StoredDocument? prior = await store.get(Buckets.providerCache, key);
    Object? response = prior?.payload['apple'];
    if ((prior == null || now.difference(prior.updatedAt) > const Duration(minutes: 10)) &&
        (_lastAppleRequest == null || now.difference(_lastAppleRequest!).inSeconds >= 4) &&
        (_appleBackoff == null || now.isAfter(_appleBackoff!))) {
      _lastAppleRequest = now;
      try {
        response = await http.json(url, limit: 1500000);
        await store.put(Buckets.providerCache, StoredDocument(key, <String, Object?>{'apple': response}, now));
      } on Exception {
        _appleBackoff = now.add(const Duration(minutes: 1));
      }
    }
    final Object? rows = asMap(response)['results'];
    if (rows is! List<Object?>) return <SpokenShow>[];
    return rows.whereType<Map<String, Object?>>().map((Map<String, Object?> row) =>
      SpokenShow.fromJson(<String, Object?>{
        'feed': row['feedUrl'], 'title': row['collectionName'], 'publisher': row['artistName'],
        'artwork': row['artworkUrl100'], 'category': row['primaryGenreName'], 'country': row['country'] ?? country,
      }),
    ).whereType<SpokenShow>().toList();
  }

  Future<List<SpokenEpisode>> episodes(SpokenShow show) async {
    final String bucketKey = 'episodes:${show.id}';
    final DateTime now = DateTime.now();
    final StoredDocument? cache = await store.get(Buckets.providerCache, bucketKey);
    String? xml = cache?.payload['rss'] as String?;
    if (cache == null || now.difference(cache.updatedAt) > const Duration(minutes: 10)) {
      try {
        final String fresh = await http.text(show.feed);
        XmlDocument.parse(fresh);
        xml = fresh;
        await store.put(Buckets.providerCache, StoredDocument(bucketKey, <String, Object?>{'rss': fresh}, now));
      } on Exception {
        if (xml == null) return <SpokenEpisode>[];
      }
    }
    if (xml == null) return <SpokenEpisode>[];
    final XmlDocument document = XmlDocument.parse(xml);
    final Set<Uri> used = <Uri>{};
    final List<SpokenEpisode> episodes = <SpokenEpisode>[];
    final Iterable<XmlElement> items = document.descendants.whereType<XmlElement>()
        .where((XmlElement node) => node.name.local == 'item' || node.name.local == 'entry');
    for (final XmlElement item in items.take(400)) {
      final Uri? audio = _enclosure(item, show.feed);
      final String title = cleanFeedText(_text(item, 'title'));
      if (audio == null || title.isEmpty || !used.add(audio)) continue;
      final DateTime? published = feedDate(_text(item, 'pubDate').isEmpty ? _text(item, 'published') : _text(item, 'pubDate'));
      final String id = _text(item, 'guid');
      final String key = id.isEmpty ? articleId(audio) : '${show.id}:$id';
      episodes.add(SpokenEpisode(
        AudioItem(
          id: key, title: title, publisher: show.publisher.isEmpty ? show.title : show.publisher,
          streams: <Uri>[audio], live: false, artwork: show.artwork, duration: _duration(_text(item, 'duration')),
        ),
        published,
        cleanFeedText(_text(item, 'description')),
      ));
    }
    episodes.sort((SpokenEpisode a, SpokenEpisode b) =>
      (b.published?.millisecondsSinceEpoch ?? 0).compareTo(a.published?.millisecondsSinceEpoch ?? 0));
    return episodes;
  }

  Future<List<AudioItem>> latest(List<SpokenShow> sources) async {
    final DateTime cutoff = DateTime.now().subtract(const Duration(hours: 72));
    final List<AudioItem> result = <AudioItem>[];
    final Set<Uri> seen = <Uri>{};
    final Set<String> blocked = published.blocked(await published.providers());
    for (final SpokenShow show in sources.take(8)) {
      if (!show.briefing || published.isBlocked(show, blocked)) continue;
      try {
        final List<SpokenEpisode> items = await episodes(show);
        final SpokenEpisode? latest = items.where((SpokenEpisode item) => item.published?.isAfter(cutoff) == true).firstOrNull;
        if (latest != null && seen.add(latest.item.streams.first)) result.add(latest.item);
      } on Exception {
        continue;
      }
    }
    return result;
  }

  Future<List<SpokenShow>> favorites() async => (await store.read(Buckets.showFavorites))
      .map((StoredDocument row) => SpokenShow.fromJson(row.payload)).whereType<SpokenShow>().toList();

  Future<void> toggleFavorite(SpokenShow show) async {
    if (await store.get(Buckets.showFavorites, show.id) != null) {
      await store.delete(Buckets.showFavorites, show.id);
    } else {
      await store.put(Buckets.showFavorites, StoredDocument(show.id, show.toJson(), DateTime.now()));
    }
  }

  Uri? _enclosure(XmlElement item, Uri feed) {
    for (final XmlElement element in item.childElements) {
      final bool linked = element.name.local == 'link' && element.getAttribute('rel') == 'enclosure';
      if (!linked && element.name.local != 'enclosure') continue;
      final String? value = element.getAttribute(linked ? 'href' : 'url');
      if (value == null) continue;
      final Uri? audio = parseWebUri(feed.resolve(value).toString());
      if (audio?.scheme == 'https') return audio;
    }
    return null;
  }

  String _text(XmlElement item, String name) =>
      item.childElements.where((XmlElement entry) => entry.name.local == name).firstOrNull?.innerText.trim() ?? '';

  Duration? _duration(String value) {
    if (value.isEmpty) return null;
    int seconds = 0;
    for (final String part in value.split(':')) {
      final int? number = int.tryParse(part);
      if (number == null || number < 0) return null;
      seconds = seconds * 60 + number;
    }
    return Duration(seconds: seconds);
  }
}
