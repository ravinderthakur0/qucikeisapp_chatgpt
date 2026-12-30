import 'audio_normalization.dart';
import 'radio_station.dart';
import 'spoken_show.dart';

/// A source's location takes precedence over language. Never infer a country
/// from a language or send a listener's location to a directory service.
class LocalAudio {
  LocalAudio(
    String code,
    Iterable<String> places,
    String? province, {
    String language = '',
  }) : country = code.trim().toUpperCase(),
       cities = _terms(places),
       region = _terms([province ?? '']),
       languages = _languages(code.toUpperCase(), province, language);

  final String country;
  final RegExp? cities, region;
  final List<String> languages;

  static RegExp? _terms(Iterable<String> values) {
    final words = values
        .map((s) => s.trim())
        .where((s) => s.length >= 3)
        .expand(
          (s) => [
            s,
            if (s == 'District of Columbia' ||
                s == 'Washington DC' ||
                s == 'Washington, DC') ...[
              'Washington DC',
              'Washington, DC',
              'Washington D.C.',
            ],
          ],
        )
        .map(RegExp.escape)
        .join('|');
    if (words.isEmpty) return null;
    return RegExp(
      r'(?:^|[^\p{L}\p{N}])(?:' + words + r')(?=$|[^\p{L}\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
  }

  static List<String> _languages(
    String country,
    String? region,
    String preferred,
  ) {
    final regional = switch (region?.toLowerCase().trim()) {
      'punjab' || 'chandigarh' => 'pa',
      'tamil nadu' || 'puducherry' => 'ta',
      'andhra pradesh' || 'telangana' => 'te',
      'kerala' => 'ml',
      'karnataka' => 'kn',
      'west bengal' || 'tripura' => 'bn',
      'gujarat' => 'gu',
      'maharashtra' => 'mr',
      'odisha' => 'or',
      'assam' => 'as',
      _ => '',
    };
    return {
      if (preferred.isNotEmpty) normalizeLanguageCode(preferred),
      if (country == 'IN' && regional.isNotEmpty) regional,
      if (country == 'IN') 'hi',
      'en',
    }.toList();
  }

  int rank(String code, String language, String metadata) {
    final origin = code.trim().toUpperCase();
    if (country.isEmpty) return 0;
    if (origin.isNotEmpty && origin != country) return 40;
    final level = cities?.hasMatch(metadata) == true
        ? 0
        : region?.hasMatch(metadata) == true
        ? 10
        : origin == country
        ? 20
        : 30;
    final codes = splitLanguageCodes(language);
    final hit = languages.indexWhere(codes.contains);
    return level +
        (hit >= 0
            ? hit
            : codes.isEmpty
            ? 6
            : 7);
  }

  int radio(RadioStation s) => rank(
    s.country,
    s.language,
    '${s.city} ${s.state} ${s.item.title} ${s.item.publisher}',
  );
  int spoken(SpokenShow s) =>
      rank(s.country, s.language, '${s.keywords} ${s.title} ${s.publisher}');

  // Group once at import time, preserving catalogue order within each tier.
  List<T> ordered<T>(List<T> items, int Function(T) score) {
    if (items.length < 2 || country.isEmpty) return items;
    final groups = <int, List<T>>{};
    for (final item in items) {
      (groups[score(item)] ??= []).add(item);
    }
    return [for (final key in groups.keys.toList()..sort()) ...groups[key]!];
  }
}
