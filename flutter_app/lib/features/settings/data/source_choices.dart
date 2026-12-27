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
    offline = index == null;
    final previous = settings.sourcesFor(country);
    final sameArea = previous['area'] == area;
    if (previous['excluded'] case final List entries) {
      excluded.addAll(entries.whereType<String>());
    }
    for (final row in settings.importsFor(country)) {
      final url = sourceUri(row['url']);
      if (url == null || sources.denied(country, url)) continue;
      saved[url.toString()] = row;
      final key = keyFor(row);
      if (row['custom'] == true || offline) options[key] = row;
      if (row['custom'] == true || offline || sameArea || nearby(row)) {
        selected.add(key);
      }
    }
    for (final row in index ?? const <SourceRow>[]) {
      if (row['available'] == false) continue;
      final key = keyFor(row);
      options[key] = row;
      if (nearby(row)) {
        recommended.add(key);
        if (!sameArea && !excluded.contains(key)) selected.add(key);
      }
    }
    selected.retainAll(eligible);
  }

  String get area => [
    selection.region,
    ...([...selection.cities]..sort()),
  ].join('|');
  final excluded = <String>{}, recommended = <String>{};

  bool nearby(SourceRow row) =>
      row['province'] == '' ||
      NewsSources.matchesProvince(row, selection.region, selection.province) &&
          (row['city'] == '' || selection.cities.contains(row['city']));

  String keyFor(SourceRow row) {
    if (row['custom'] == true) return urlOf(row);
    final id = row['pack']! as String;
    if (row['ref'] case final String ref) return '$id:$ref';
    if (row['province'] == '') return id;
    return [id, row['province'], row['city']].join('|');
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
    final groups = <String, List<String>>{};
    for (final key in selected) {
      final option = options[key]!;
      final id = option['pack'] as String? ?? key;
      groups.putIfAbsent(id, () => []).add(key);
    }
    final keys = groups.keys.toList();
    final batches = List<List<SourceRow>?>.filled(keys.length, null);
    var next = 0;
    var failed = false;
    Future<void> worker() async {
      while (!failed && next < keys.length) {
        final i = next++;
        final id = keys[i];
        final choices = groups[id]!;
        final option = options[choices.first]!;
        if (option['custom'] == true) {
          batches[i] = [option];
          continue;
        }
        final pack = (id: id, name: option['publisher']! as String);
        final fresh = offline ? null : await catalogue.feeds(country, pack);
        final rows = fresh ?? saved.values.where((r) => r['pack'] == id);
        final batch = <SourceRow>[];
        final matched = <String>{};
        for (final row in rows) {
          final key = keyFor(row);
          // Old coverage indexes described a whole publisher area.
          final group = row['province'] == ''
              ? id
              : [id, row['province'], row['city']].join('|');
          final chosen = selected.contains(key) ? key : group;
          if (!selected.contains(chosen)) continue;
          final requested = options[chosen]!;
          if (requested['province'] != row['province'] ||
              requested['city'] != row['city'] ||
              requested['ref'] != null &&
                  requested['category'] != row['category']) {
            continue;
          }
          matched.add(chosen);
          if (sources.denied(country, Uri.parse(urlOf(row)))) continue;
          final item = {
            ...row,
            'additionalLocal': row['category'] == 'Local' && !nearby(row),
          };
          // Keep a legacy area selection grouped when its index has no feed references.
          if (requested['ref'] == null) item.remove('ref');
          if (NewsSources.eligible(item, selection)) batch.add(item);
        }
        if (fresh == null && !matched.containsAll(choices)) {
          failed = true;
          return;
        }
        batches[i] = batch;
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
    if (keys.isNotEmpty && byUrl.isEmpty) return false;
    picked
      ..clear()
      ..addAll(byUrl.values);
    return true;
  }

  SourceRow snapshot() => {
    'urls': picked.map(urlOf).toList(),
    'imports': picked.toList(),
    'area': area,
    'excluded': {...excluded, ...recommended}.difference(selected).toList(),
  };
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
  bool get hasSelection =>
      providers.isNotEmpty || rows.any((row) => selected(urlOf(row)));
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
