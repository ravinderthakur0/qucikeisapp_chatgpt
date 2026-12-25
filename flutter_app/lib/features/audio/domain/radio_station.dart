import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import 'audio_normalization.dart';

class RadioStation {
  const RadioStation(
    this.item, {
    this.city = '',
    this.state = '',
    this.country = '',
    this.genre = '',
    this.language = '',
    this.site,
    this.alternateArtwork = const <Uri>[],
  });

  factory RadioStation.fromJson(Map<String, Object?> json) => RadioStation(
    AudioItem.fromJson(json),
    city: json['city'] as String? ?? '',
    state: json['state'] as String? ?? '',
    country: json['country'] as String? ?? '',
    genre: json['genre'] as String? ?? '',
    language: json['language'] as String? ?? '',
    site: parseWebUri(json['site']),
    alternateArtwork:
        (json['alternateArtwork'] as List<Object?>? ?? const <Object?>[])
            .map(parseWebUri)
            .whereType<Uri>()
            .take(3)
            .toList(),
  );

  final AudioItem item;
  final String city;
  final String state;
  final String country;
  final String genre;
  final String language;
  final Uri? site;
  final List<Uri> alternateArtwork;

  AudioItem get playbackItem => AudioItem(
    id: item.id,
    favoriteSource: toJson(),
    title: item.title,
    publisher: item.publisher,
    streams: item.streams,
    live: item.live,
    artwork: item.artwork,
    subtitle: [city, state.isEmpty ? country : state]
        .where((part) => part.isNotEmpty).toSet().join(', '),
  );

  String get subtitle => <String>[
    <String>[
      city.isNotEmpty ? city : state,
      country,
    ].where((String value) => value.isNotEmpty).join(' '),
    genre,
    language,
  ].where((String value) => value.isNotEmpty).join('  |  ');

  Map<String, Object?> toJson() => <String, Object?>{
    ...item.toJson(),
    'city': city,
    'state': state,
    'country': country,
    'genre': genre,
    'language': language,
    'site': site?.toString(),
    if (alternateArtwork.isNotEmpty)
      'alternateArtwork': alternateArtwork
          .map((Uri url) => url.toString())
          .toList(),
  };

  RadioStation mergingStreams(RadioStation other) => RadioStation(
    AudioItem(
      id: item.id,
      title: item.title,
      publisher: item.publisher,
      live: true,
      streams: <Uri>{...item.streams, ...other.item.streams}.take(5).toList(),
      artwork: item.artwork ?? other.item.artwork,
    ),
    city: city.isEmpty ? other.city : city,
    state: state.isEmpty ? other.state : state,
    country: country.isEmpty ? other.country : country,
    genre: genre.isEmpty ? other.genre : genre,
    language: language.isEmpty ? other.language : language,
    site: site ?? other.site,
    alternateArtwork: (<Uri>{
      ?other.item.artwork,
      ...alternateArtwork,
      ...other.alternateArtwork,
    }..remove(item.artwork ?? other.item.artwork)).take(3).toList(),
  );
}

class RadioFilter {
  const RadioFilter({
    this.query = '',
    this.category = '',
    this.language = '',
    this.country = '',
    this.languageCode = '',
  });

  final String query;
  final String languageCode;
  final String category;
  final String language;
  final String country;

  bool matches(RadioStation station) {
    final String all = radioSearchKey(
      '${station.item.title} ${station.subtitle} ${station.state}',
    );
    final String rawWords = radioSearchKey(query);
    if (rawWords.isNotEmpty) {
      final List<String> words = rawWords
          .split(' ')
          .where((String w) => w.isNotEmpty)
          .toList();
      for (final String word in words) {
        if ((word == 'radio' || word == 'podcast' || word == 'podcasts') &&
            words.length > 1) {
          continue;
        }
        final String? inferredCountry = countryCodeFromWord(word);
        if (inferredCountry != null) {
          if (station.country.toUpperCase() != inferredCountry &&
              !all.contains(word)) {
            return false;
          }
          continue;
        }
        final String inferredLang = normalizeLanguageCode(word);
        if (inferredLang.isNotEmpty &&
            languageAliasesFor(inferredLang).contains(word)) {
          final List<String> stLangs = station.language
              .toLowerCase()
              .split(RegExp(r'[,; /-]+'))
              .toList();
          if (!stLangs.any(languageAliasesFor(inferredLang).contains) &&
              !all.contains(word)) {
            return false;
          }
          continue;
        }
        if (!all.contains(word)) return false;
      }
    }
    if (category.isNotEmpty &&
        !radioSearchKey(station.genre).contains(radioSearchKey(category))) {
      return false;
    }
    if (country.isNotEmpty &&
        station.country.toUpperCase() != country.toUpperCase()) {
      return false;
    }
    if (language.isEmpty && languageCode.isEmpty) return true;
    final List<String> tokens = station.language
        .toLowerCase()
        .split(RegExp(r'[,; /-]+'))
        .where((String s) => s.isNotEmpty)
        .toList();
    if (language.isNotEmpty &&
        radioSearchKey(station.language).contains(radioSearchKey(language))) {
      return true;
    }
    if (languageCode.isNotEmpty) {
      final List<String> aliases = languageAliasesFor(languageCode);
      if (tokens.any(aliases.contains)) return true;
    }
    return false;
  }
}

String radioSearchKey(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

List<RadioStation> deduplicateStations(Iterable<RadioStation> rows) {
  final List<RadioStation> found = <RadioStation>[];
  final Map<String, int> keys = <String, int>{};
  for (final RadioStation row in rows) {
    final Set<String> aliases = <String>{
      for (final Uri uri in row.item.streams)
        'url:${uri.host}${uri.path}${uri.query}',
      'id:${row.item.id}',
      if (row.country.isNotEmpty &&
          (row.state.isNotEmpty || row.city.isNotEmpty))
        'place:${radioSearchKey('${row.item.title} ${row.country} ${row.state} ${row.city}')}',
    };
    final int index =
        aliases.map((String it) => keys[it]).whereType<int>().firstOrNull ??
        found.length;
    if (index == found.length) {
      found.add(row);
    } else {
      found[index] = found[index].mergingStreams(row);
    }
    for (final String alias in aliases) {
      keys[alias] = index;
    }
  }
  return found;
}
