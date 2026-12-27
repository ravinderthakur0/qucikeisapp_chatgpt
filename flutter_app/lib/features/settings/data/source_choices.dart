import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/data/spoken_directory.dart';
import '../../audio/domain/spoken_show.dart';
import '../../news/data/news_sources.dart';
import 'community_catalogue.dart';
import 'reader_settings.dart';

class NewsChoices {
  NewsChoices(
    this.sources,
    this.selection,
    this.base,
    ReaderSettings settings,
  ) {
    final old = settings.chosenFor(selection.country);
    selected.addAll(
      old ??
          (settings.setupComplete && settings.country == selection.country
              ? eligible.map(urlOf)
              : const <String>[]),
    );
    for (final row in settings.importsFor(selection.country)) {
      final uri = sourceUri(row['url']);
      if (uri != null && !sources.managed(selection.country, uri)) {
        extras[urlOf(row)] = row;
      }
    }
  }
  final NewsSources sources;
  final NewsSelection selection;
  final List<SourceRow> base;
  final extras = <String, SourceRow>{};
  final selected = <String>{};
  String get country => selection.country;

  // Keep each outlet's original attribution in the feed. Group regional
  // editions under the same publisher names used by the Canadian index.
  String publisher(SourceRow row) {
    final name = (row['publisher']! as String).trim();
    if (country == 'CA' && row['custom'] != true) {
      for (final brand in const [
        'CBC News',
        'Global News',
        'CityNews',
        'CTV News',
      ]) {
        if (name.startsWith('$brand ')) return brand;
      }
    }
    return name;
  }

  Iterable<SourceRow> get eligible => base
      .followedBy(extras.values)
      .where((row) => NewsSources.eligible(row, selection));
  Iterable<SourceRow> get picked =>
      eligible.where((row) => selected.contains(row['url']));
  SourceRow snapshot() => {
    'urls': selected.toList(),
    'imports': extras.values.where((r) => selected.contains(r['url'])).toList(),
  };
  bool add(SourceRow row) {
    final uri = sourceUri(row['url']);
    if (uri == null ||
        sources.managed(country, uri) ||
        base.any((r) => sourceUri(r['url']) == uri) ||
        extras.containsKey(uri.toString())) {
      return false;
    }
    extras[uri.toString()] = row;
    return true;
  }

  void reconcile(String pack, List<SourceRow> rows) {
    final valid = rows.map(urlOf).toSet();
    extras.removeWhere((key, row) {
      if (row['pack'] != pack || valid.contains(key)) return false;
      selected.remove(key);
      return true;
    });
    for (final row in rows) {
      if (extras[urlOf(row)]?['pack'] == pack) extras[urlOf(row)] = row;
      if (NewsSources.eligible(row, selection)) add(row);
    }
  }
}

String urlOf(SourceRow row) => row['url']! as String;

class AudioChoices {
  AudioChoices(this.settings, this.radio, this.spoken) {
    final saved = settings.audioChoices;
    if (saved['disabled'] case final List list) {
      disabled.addAll(list.whereType<String>());
    }
    if (saved['imports'] case final List list) {
      for (final row in list.whereType<SourceRow>()) {
        if (sourceUri(row['url']) != null) imports[urlOf(row)] = row;
      }
    }
  }
  final ReaderSettings settings;
  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final disabled = <String>{};
  final blocked = <String>{};
  final defaults = <String, SourceRow>{};
  final imports = <String, SourceRow>{};
  final offered = <String, SourceRow>{};
  final aliases = <String, List<String>>{};

  bool allowed(Uri uri) => !blocked.contains(articleId(uri));
  String key(Uri uri) => canonicalArticleUri(uri).toString();
  Iterable<SourceRow> get rows => {
    ...offered,
    ...imports,
    ...defaults,
  }.values.where((r) => allowed(Uri.parse(urlOf(r))));
  bool selected(String url) =>
      !disabled.contains(url) &&
      (defaults.containsKey(url) || imports.containsKey(url));

  Future<void> local() async {
    final published = radio.published;
    final (providers, radioConfig, cached, manual, stations, shows) = await (
      published.cachedProviders(),
      published.cached('radio'),
      published.cached('sources'),
      radio.local(Buckets.manualStations),
      radio.loadBundled().onError<Object>((_, _) => []),
      spoken.catalogue().onError<Object>((_, _) => []),
    ).wait;
    blocked.addAll(published.blocked(providers));
    blocked.addAll(published.disabledStations(radioConfig));
    for (final station in [
      ...manual,
      ...stations,
      ...published.stationRows(radioConfig),
    ]) {
      final urls = station.item.streams;
      if (urls.isEmpty || !urls.every(allowed)) continue;
      final url = key(urls.first);
      aliases[url] = urls.map(key).toList();
      defaults[url] = {'kind': 'radio', 'name': station.item.title, 'url': url};
    }
    final configured = <SpokenShow>[];
    if (cached['sources'] case final List list) {
      for (final row in list.whereType<SourceRow>()) {
        try {
          final show = SpokenShow.fromJson(row);
          if (show != null) configured.add(show);
        } on Object {
          continue;
        }
      }
    }
    for (final show in [...shows, ...configured]) {
      final url = key(show.feed);
      defaults[url] = {
        'kind': show.briefing ? 'brief' : 'podcast',
        'name': show.title,
        'url': url,
      };
    }
    imports.removeWhere((url, _) => defaults.containsKey(url));
  }

  void reconcile(List<SourceRow> rows) {
    offered.clear();
    for (final row in rows) {
      offered[urlOf(row)] = row;
    }
    imports.removeWhere((url, r) {
      if (r['community'] != true || offered[url]?['kind'] == r['kind']) {
        return false;
      }
      disabled.add(url);
      return true;
    });
    imports.updateAll((url, r) => r['community'] == true ? offered[url]! : r);
  }

  void toggle(SourceRow row, bool enable) {
    final url = urlOf(row);
    final keys = aliases[url] ?? [url];
    if (enable) {
      disabled.removeAll(keys);
      if (!defaults.containsKey(url)) imports[url] = row;
    } else {
      disabled.addAll(keys);
      imports.remove(url);
    }
  }

  Future<void> save() async {
    await settings.saveAudio({
      'disabled': disabled.toList(),
      'imports': imports.values
          .where((row) => allowed(Uri.parse(urlOf(row))))
          .toList(),
      'revision': DateTime.now().microsecondsSinceEpoch,
    });
    radio.published.setChoices(settings.audioChoices);
    spoken.published.setChoices(settings.audioChoices);
    spoken.resetPreparedDefaults();
  }
}
