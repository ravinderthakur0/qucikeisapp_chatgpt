import '../../../core/data/quickies_store.dart';
import '../../../core/models/news_article.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/data/spoken_directory.dart';
import '../../news/data/news_sources.dart';
import 'community_catalogue.dart';
import 'reader_settings.dart';

String urlOf(SourceRow row) => row['url']! as String;

class NewsChoices {
  NewsChoices(
    this.sources,
    this.selection,
    List<SourceRow>? index,
    ReaderSettings settings,
  ) {
    for (final row in settings.importsFor(country)) {
      final url = sourceUri(row['url']);
      if (url == null || sources.denied(country, url)) continue;
      if (row['custom'] == true || row['pack'] is String) {
        saved[url.toString()] = row;
        if (NewsSources.eligible(row, selection)) {
          final id = row['pack'] as String? ?? url.toString();
          if (row['custom'] == true || index == null) options[id] = row;
          selected.add(id);
        }
      }
    }
    offline = index == null;
    for (final row in index ?? const <SourceRow>[]) {
      final id = row['pack']! as String;
      if (row['province'] != '' &&
          (!NewsSources.matchesProvince(
                row,
                selection.region,
                selection.province,
              ) ||
              row['city'] != '' && !selection.cities.contains(row['city']))) {
        continue;
      }
      if (options[id]?['available'] != true) options[id] = row;
    }
    selected.retainAll(eligible);
  }

  final NewsSources sources;
  final NewsSelection selection;
  final options = <String, SourceRow>{};
  final selected = <String>{};
  final saved = <String, SourceRow>{};
  final picked = <SourceRow>[];
  late final bool offline;
  String get country => selection.country;
  Iterable<String> get eligible =>
      options.keys.where((key) => options[key]!['available'] != false);

  bool add(SourceRow row) {
    final uri = sourceUri(row['url']);
    if (uri == null ||
        sources.denied(country, uri) ||
        options.containsKey(uri.toString()) ||
        saved.containsKey(uri.toString())) {
      return false;
    }
    options[uri.toString()] = row;
    selected.add(uri.toString());
    return true;
  }

  // Stage every selected pack before touching the previous configuration.
  Future<bool> prepare(CommunityCatalogue catalogue) async {
    final keys = selected.toList();
    final batches = List<List<SourceRow>?>.filled(keys.length, null);
    var next = 0;
    var failed = false;
    Future<void> worker() async {
      while (!failed && next < keys.length) {
        final i = next++;
        final key = keys[i];
        final option = options[key]!;
        if (option['custom'] == true) {
          batches[i] = [option];
          continue;
        }
        final pack = (id: key, name: option['publisher']! as String);
        final prior = saved.values
            .where(
              (r) => r['pack'] == key && NewsSources.eligible(r, selection),
            )
            .toList();
        final fresh = offline ? null : await catalogue.feeds(country, pack);
        if (fresh == null && prior.isEmpty) {
          failed = true;
          return;
        }
        batches[i] = (fresh ?? prior)
            .where(
              (r) =>
                  NewsSources.eligible(r, selection) &&
                  !sources.denied(country, Uri.parse(urlOf(r))),
            )
            .toList();
      }
    }

    await Future.wait(List.generate(keys.length.clamp(0, 6), (_) => worker()));
    if (failed) return false;
    final byUrl = <String, SourceRow>{};
    for (final batch in batches) {
      for (final row in batch!) {
        byUrl.putIfAbsent(urlOf(row), () => row);
      }
    }
    picked
      ..clear()
      ..addAll(byUrl.values);
    return true;
  }

  SourceRow snapshot() {
    final imports = <String, SourceRow>{
      for (final row in saved.values)
        if (!NewsSources.eligible(row, selection)) urlOf(row): row,
      for (final row in picked) urlOf(row): row,
    };
    return {'urls': imports.keys.toList(), 'imports': imports.values.toList()};
  }
}

const audioProviders = {
  'radio': {
    'radio': 'Quickies audio directory',
    'radioBrowser': 'Radio Browser',
    'onlineRadios': 'Online Radio',
    'icecast': 'Icecast',
  },
  'brief': {'brief': 'Quickies audio directory'},
  'podcast': {'podcast': 'Quickies audio directory', 'apple': 'Apple Podcasts'},
};

class AudioChoices {
  AudioChoices(this.settings, this.radio, this.spoken) {
    final prefs = settings.audioChoices;
    if (prefs['disabled'] case final List list) {
      disabled.addAll(list.whereType<String>());
    }
    if (prefs['providers'] case final List list) {
      providers.addAll(
        list.whereType<String>().where(
          (key) =>
              audioProviders.values.any((choices) => choices.containsKey(key)),
        ),
      );
    }
    if (prefs['imports'] case final List list) {
      for (final row in list.whereType<SourceRow>()) {
        if (sourceUri(row['url']) != null &&
            (row['custom'] == true || row['community'] == true)) {
          imports[urlOf(row)] = row;
          offered[urlOf(row)] = row;
        }
      }
    }
  }
  final ReaderSettings settings;
  final RadioDirectory radio;
  final SpokenDirectory spoken;
  final disabled = <String>{}, blocked = <String>{}, providers = <String>{};
  final imports = <String, SourceRow>{}, offered = <String, SourceRow>{};
  final manual = <String>{};
  bool allowed(Uri uri) => !blocked.contains(articleId(uri));
  Iterable<SourceRow> get rows =>
      offered.values.where((r) => allowed(Uri.parse(urlOf(r))));
  bool selected(String url) =>
      !disabled.contains(url) &&
      (imports.containsKey(url) || manual.contains(url));

  Future<void> local() async {
    final published = radio.published;
    final (config, stations, added) = await (
      published.cachedProviders(),
      published.cached('radio'),
      radio.local(Buckets.manualStations),
    ).wait;
    blocked.addAll(published.blocked(config));
    blocked.addAll(published.disabledStations(stations));
    for (final station in added) {
      final uri = station.item.streams.firstOrNull;
      if (uri == null || !allowed(uri)) continue;
      final url = canonicalArticleUri(uri).toString();
      manual.add(url);
      offered[url] = {
        'name': station.item.title,
        'kind': 'radio',
        'url': url,
        'custom': true,
      };
      imports.remove(url);
    }
  }

  void reconcile(List<SourceRow> rows) {
    final current = {for (final row in rows) urlOf(row): row};
    offered.removeWhere(
      (_, r) => r['community'] == true || r['available'] == false,
    );
    imports.removeWhere((url, r) {
      if (r['community'] != true) return false;
      final replacement = current[url];
      if (replacement != null &&
          replacement['available'] != false &&
          replacement['kind'] == r['kind']) {
        return false;
      }
      disabled.add(url);
      return true;
    });
    imports.updateAll((url, r) => r['community'] == true ? current[url]! : r);
    for (final row in rows) {
      offered.putIfAbsent(urlOf(row), () => row);
    }
  }

  void toggle(SourceRow row, bool enable) {
    final url = urlOf(row);
    if (row['available'] == false || !allowed(Uri.parse(url))) return;
    offered[url] = row;
    if (enable) {
      disabled.remove(url);
      if (!manual.contains(url)) imports[url] = row;
    } else {
      disabled.add(url);
      imports.remove(url);
    }
  }

  SourceRow snapshot() => {
    'providers': providers.toList(),
    'disabled': disabled.toList(),
    'imports': imports.values
        .where((r) => allowed(Uri.parse(urlOf(r))))
        .toList(),
    'revision': DateTime.now().microsecondsSinceEpoch,
  };

  void apply() {
    radio.published.setChoices(settings.audioChoices);
    if (!identical(radio.published, spoken.published)) {
      spoken.published.setChoices(settings.audioChoices);
    }
  }

  Future<void> save() async {
    await settings.saveAudio(snapshot());
    apply();
  }
}
