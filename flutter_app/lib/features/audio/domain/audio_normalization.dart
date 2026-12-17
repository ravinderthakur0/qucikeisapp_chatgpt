import 'audio_filter_options.dart';

const List<String> newsBriefCategories = <String>[
  '',
  'Headlines',
  'Business',
  'Sports',
  'Weather',
  'More',
];

const Map<String, String> _languageNameToCode = <String, String>{
  'english': 'en',
  'french': 'fr',
  'francais': 'fr',
  'spanish': 'es',
  'espanol': 'es',
  'hindi': 'hi',
  'punjabi': 'pa',
  'panjabi': 'pa',
  'german': 'de',
  'deutsch': 'de',
  'italian': 'it',
  'italiano': 'it',
  'portuguese': 'pt',
  'portugues': 'pt',
  'dutch': 'nl',
  'nederlands': 'nl',
  'chinese': 'zh',
  'mandarin': 'cmn',
  'cantonese': 'yue',
  'japanese': 'ja',
  'korean': 'ko',
  'arabic': 'ar',
  'russian': 'ru',
  'turkish': 'tr',
  'polish': 'pl',
  'swedish': 'sv',
  'norwegian': 'no',
  'danish': 'da',
  'finnish': 'fi',
  'greek': 'el',
  'ukrainian': 'uk',
  'urdu': 'ur',
  'bengali': 'bn',
  'bangla': 'bn',
  'tamil': 'ta',
  'telugu': 'te',
  'marathi': 'mr',
  'gujarati': 'gu',
  'malayalam': 'ml',
  'kannada': 'kn',
  'persian': 'fa',
  'farsi': 'fa',
  'vietnamese': 'vi',
  'thai': 'th',
  'indonesian': 'id',
  'malay': 'ms',
  'afrikaans': 'af',
  'swahili': 'sw',
  'tagalog': 'tl',
  'filipino': 'tl',
};

const Map<String, List<String>> _languageAliases = <String, List<String>>{
  'en': <String>['en', 'eng', 'english'],
  'fr': <String>['fr', 'fra', 'fre', 'french', 'francais'],
  'es': <String>['es', 'spa', 'spanish', 'espanol'],
  'hi': <String>['hi', 'hin', 'hindi'],
  'pa': <String>['pa', 'pan', 'punjabi', 'panjabi'],
  'de': <String>['de', 'deu', 'ger', 'german', 'deutsch'],
  'it': <String>['it', 'ita', 'italian', 'italiano'],
  'pt': <String>['pt', 'por', 'portuguese', 'portugues'],
  'nl': <String>['nl', 'nld', 'dut', 'dutch'],
  'yue': <String>['yue', 'zh-hk', 'zh_hk', 'cantonese'],
  'cmn': <String>[
    'cmn',
    'zh',
    'zh-cn',
    'zh-hans',
    'zh-tw',
    'zh-hant',
    'zho',
    'chi',
    'mandarin',
    'chinese',
  ],
  'zh': <String>[
    'zh',
    'chi',
    'zho',
    'cmn',
    'zh-cn',
    'zh-hans',
    'zh-tw',
    'zh-hant',
    'chinese',
    'mandarin',
  ],
  'ja': <String>['ja', 'jpn', 'japanese'],
  'ko': <String>['ko', 'kor', 'korean'],
  'ar': <String>['ar', 'ara', 'arabic'],
  'ru': <String>['ru', 'rus', 'russian'],
  'tr': <String>['tr', 'tur', 'turkish'],
  'pl': <String>['pl', 'pol', 'polish'],
  'sv': <String>['sv', 'swe', 'swedish'],
  'no': <String>['no', 'nor', 'nb', 'nn', 'norwegian'],
  'da': <String>['da', 'dan', 'danish'],
  'fi': <String>['fi', 'fin', 'finnish'],
  'uk': <String>['uk', 'ukr', 'ukrainian'],
  'ur': <String>['ur', 'urd', 'urdu'],
  'bn': <String>['bn', 'ben', 'bengali', 'bangla'],
  'id': <String>['id', 'in', 'ind', 'indonesian', 'bahasa indonesia'],
  'tl': <String>['tl', 'fil', 'tgl', 'tagalog', 'filipino'],
  'ta': <String>['ta', 'tam', 'tamil'],
  'te': <String>['te', 'tel', 'telugu'],
  'mr': <String>['mr', 'mar', 'marathi'],
  'gu': <String>['gu', 'guj', 'gujarati'],
  'af': <String>['af', 'afr', 'afrikaans'],
};

const Map<String, String> _countryNameToCode = <String, String>{
  'canada': 'CA',
  'india': 'IN',
  'usa': 'US',
  'united states': 'US',
  'america': 'US',
  'uk': 'GB',
  'united kingdom': 'GB',
  'britain': 'GB',
  'england': 'GB',
  'australia': 'AU',
  'germany': 'DE',
  'france': 'FR',
  'spain': 'ES',
  'italy': 'IT',
  'brazil': 'BR',
  'mexico': 'MX',
  'japan': 'JP',
  'china': 'CN',
  'ireland': 'IE',
  'new zealand': 'NZ',
  'south africa': 'ZA',
  'switzerland': 'CH',
  'sweden': 'SE',
  'norway': 'NO',
  'denmark': 'DK',
  'netherlands': 'NL',
  'belgium': 'BE',
  'argentina': 'AR',
  'pakistan': 'PK',
  'uae': 'AE',
  'singapore': 'SG',
};

const Map<String, List<String>> _podcastCategoryKeywords =
    <String, List<String>>{
      'News': <String>['news', 'politics', 'government', 'daily'],
      'Comedy': <String>['comedy', 'humor', 'improv', 'stand-up'],
      'Culture': <String>[
        'culture',
        'society',
        'arts',
        'history',
        'music',
        'film',
        'tv',
        'books',
        'religion',
      ],
      'Business': <String>[
        'business',
        'entrepreneurship',
        'investing',
        'marketing',
        'finance',
        'careers',
        'management',
      ],
      'Sports': <String>[
        'sports',
        'football',
        'basketball',
        'hockey',
        'cricket',
        'soccer',
        'baseball',
      ],
      'Education': <String>[
        'education',
        'courses',
        'how to',
        'language learning',
        'self-improvement',
        'science',
      ],
      'Technology': <String>['technology', 'tech', 'software', 'ai'],
      'True Crime': <String>['true crime', 'crime'],
      'Health': <String>[
        'health',
        'fitness',
        'medicine',
        'mental health',
        'nutrition',
      ],
    };

String normalizeLanguageCode(String raw) {
  final String cleaned = raw.trim().toLowerCase().replaceAll('_', '-');
  if (cleaned.isEmpty) return '';
  final String firstToken = cleaned.split(RegExp(r'[,;/\s]+')).first;
  if (_languageNameToCode.containsKey(firstToken)) {
    return _languageNameToCode[firstToken]!;
  }
  if (firstToken == 'zh-hk' ||
      firstToken == 'zh-yue' ||
      firstToken.startsWith('yue-')) {
    return 'yue';
  }
  if (firstToken == 'zh-cmn' || firstToken.startsWith('cmn-')) {
    return 'cmn';
  }
  if (firstToken == 'zh' || firstToken.startsWith('zh-')) return 'zh';
  for (final MapEntry<String, List<String>> entry in _languageAliases.entries) {
    if (entry.value.contains(firstToken)) return entry.key;
  }
  final String base = firstToken.split('-').first;
  if (base == 'nb' || base == 'nn') return 'no';
  if (base == 'iw') return 'he';
  if (base == 'in') return 'id';
  if (base == 'fil') return 'tl';
  if (_languageNameToCode.containsKey(base)) return _languageNameToCode[base]!;
  return base.length >= 2 && base.length <= 3 ? base : '';
}

List<String> splitLanguageCodes(String raw) {
  if (raw.trim().isEmpty) return const <String>[];
  return raw
      .split(RegExp(r'[,;/|]+'))
      .map(normalizeLanguageCode)
      .where((String code) => code.isNotEmpty)
      .toSet()
      .toList();
}

List<String> languageAliasesFor(String codeOrName) {
  final String cleaned = codeOrName.trim().toLowerCase();
  if (cleaned.isEmpty) return const <String>[];
  if (_languageAliases.containsKey(cleaned)) return _languageAliases[cleaned]!;
  final String code = normalizeLanguageCode(codeOrName);
  if (code.isEmpty) return <String>[cleaned];
  return _languageAliases[code] ?? <String>[code];
}

List<String> countryAliasesFor(String codeOrName) {
  final String trimmed = codeOrName.trim();
  if (trimmed.isEmpty) return const <String>[];
  final String upper = trimmed.toUpperCase();
  final List<String> names = _countryNameToCode.entries
      .where((MapEntry<String, String> entry) => entry.value == upper)
      .map((MapEntry<String, String> entry) => entry.key)
      .toList();
  return <String>{trimmed.toLowerCase(), ...names}.toList();
}

String? countryCodeFromWord(String word) =>
    _countryNameToCode[word.trim().toLowerCase()];

String normalizePodcastCategory(String raw) {
  final String lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return '';
  for (final MapEntry<String, List<String>> entry
      in _podcastCategoryKeywords.entries) {
    if (entry.value.any(
      (String keyword) => lower == keyword || lower.contains(keyword),
    )) {
      return entry.key;
    }
  }
  return '${raw.trim()[0].toUpperCase()}${raw.trim().substring(1)}';
}

List<String> podcastCategoryKeywords(String uiCategory) {
  final String trimmed = uiCategory.trim();
  if (trimmed.isEmpty) return const <String>[];
  return _podcastCategoryKeywords[trimmed] ?? <String>[trimmed.toLowerCase()];
}

String normalizeNewsBriefCategory(String raw) {
  final String lower = raw.trim().toLowerCase();
  return switch (lower) {
    'headlines' || 'news' || 'world' || 'national' => 'Headlines',
    'business' || 'finance' || 'markets' || 'economy' => 'Business',
    'sports' || 'sport' => 'Sports',
    'weather' || 'climate' => 'Weather',
    'more' || 'technology' || 'science' || 'culture' || 'other' => 'More',
    _ => raw.trim().isEmpty ? 'Headlines' : raw.trim(),
  };
}

class ParsedAudioQuery {
  const ParsedAudioQuery({
    required this.tokens,
    this.inferredCountry = '',
    this.inferredLanguage = '',
  });

  final List<String> tokens;
  final String inferredCountry;
  final String inferredLanguage;
}

ParsedAudioQuery parseAudioQuery(String raw, AudioFilterOptions filters) {
  final List<String> words = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((String word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return const ParsedAudioQuery(tokens: <String>[]);

  String country = '';
  String language = '';
  final List<String> meaningful = <String>[];
  for (final String word in words) {
    if ((word == 'radio' || word == 'podcast' || word == 'podcasts') &&
        words.length > 1) {
      continue;
    }
    final String? mappedCountry =
        countryCodeFromWord(word) ?? _lookupCountryCode(filters, word);
    if (mappedCountry != null && country.isEmpty) {
      country = mappedCountry;
      continue;
    }
    final String mappedLang = normalizeLanguageCode(word);
    if (_languageNameToCode.containsKey(word) && language.isEmpty) {
      language = mappedLang;
      continue;
    }
    meaningful.add(word);
  }
  return ParsedAudioQuery(
    tokens: meaningful,
    inferredCountry: country,
    inferredLanguage: language,
  );
}

String? _lookupCountryCode(AudioFilterOptions filters, String word) {
  for (final List<AudioChoice> group in filters.countries.values) {
    for (final AudioChoice choice in group) {
      if (choice.label.toLowerCase() == word) return choice.code;
    }
  }
  return null;
}
