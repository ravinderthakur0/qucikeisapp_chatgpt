import '../../../core/models/catalogue.dart';

const Map<String, String> _tagCategories = <String, String>{
  'sport': 'Sports',
  'sports': 'Sports',
  'hockey': 'Sports',
  'nhl': 'Sports',
  'nba': 'Sports',
  'nfl': 'Sports',
  'mlb': 'Sports',
  'soccer': 'Sports',
  'football': 'Sports',
  'cricket': 'Sports',
  'tennis': 'Sports',
  'olympics': 'Sports',
  'business': 'Finance',
  'finance': 'Finance',
  'economy': 'Finance',
  'markets': 'Finance',
  'money': 'Finance',
  'investing': 'Finance',
  'politics': 'Politics',
  'political': 'Politics',
  'government': 'Politics',
  'parliament': 'Politics',
  'elections': 'Politics',
  'tech': 'Tech',
  'technology': 'Tech',
  'science': 'Tech',
  'ai': 'Tech',
  'climate': 'Climate',
  'environment': 'Climate',
  'weather': 'Climate',
  'energy': 'Climate',
  'culture': 'Culture',
  'entertainment': 'Culture',
  'arts': 'Culture',
  'music': 'Culture',
  'movies': 'Culture',
  'film': 'Culture',
  'books': 'Culture',
  'world': 'World',
  'international': 'World',
  'europe': 'World',
  'asia': 'World',
  'middle east': 'World',
  'us': 'US',
  'usa': 'US',
  'india': 'India',
  'canada': 'Canada',
  'toronto': 'Canada',
  'ontario': 'Canada',
  'quebec': 'Canada',
  'montreal': 'Canada',
  'vancouver': 'Canada',
  'alberta': 'Canada',
  'ottawa': 'Canada',
};

const Map<String, List<String>> _keywords = <String, List<String>>{
  'Sports': <String>[
    'nhl',
    'nba',
    'nfl',
    'mlb',
    'fifa',
    'uefa',
    'ipl',
    'cfl',
    'pwhl',
    'hockey',
    'basketball',
    'baseball',
    'soccer',
    'football',
    'cricket',
    'tennis',
    'golf',
    'olympics',
    'playoffs',
    'championship',
    'tournament',
    'coach',
    'quarterback',
    'goaltender',
    'striker',
    'leafs',
    'canadiens',
    'oilers',
    'canucks',
    'raptors',
    'blue jays',
    'grand slam',
    'medal',
    'hat trick',
  ],
  'Finance': <String>[
    'stock',
    'stocks',
    'market',
    'markets',
    'bank of canada',
    'federal reserve',
    'interest rate',
    'inflation',
    'recession',
    'gdp',
    'tsx',
    'nasdaq',
    'dow',
    's&p',
    'sensex',
    'nifty',
    'brent',
    'crude',
    'oil',
    'barrel',
    'tariff',
    'tariffs',
    'earnings',
    'revenue',
    'profit',
    'quarterly',
    'ipo',
    'merger',
    'rebrands',
    'rebrand',
    'investors',
    'mortgage',
    'housing prices',
    'bitcoin',
    'crypto',
    'billion',
    'economy',
    'economic',
    'trade deal',
    'loonie',
    'shares',
    'bond',
  ],
  'Politics': <String>[
    'parliament',
    'prime minister',
    'president',
    'senate',
    'congress',
    'cabinet',
    'election',
    'ballot',
    'mp',
    'mpp',
    'premier',
    'bill',
    'legislation',
    'policy',
    'liberal',
    'conservative',
    'ndp',
    'bloc',
    'democrat',
    'republican',
    'coalition',
    'diplomatic',
    'sanctions',
    'budget vote',
    'minister',
    'house of commons',
    'white house',
    'ottawa',
    'carney',
    'poilievre',
    'trump',
    'ford',
    'legault',
  ],
  'Tech': <String>[
    'ai',
    'artificial intelligence',
    'openai',
    'gemini',
    'apple',
    'google',
    'meta',
    'microsoft',
    'nvidia',
    'tesla',
    'semiconductor',
    'chip',
    'cybersecurity',
    'ransomware',
    'data breach',
    'smartphone',
    'iphone',
    'android',
    'software',
    'startup',
    'quantum',
    'spacecraft',
    'nasa',
    'satellite',
    'robot',
    'robotics',
  ],
  'Climate': <String>[
    'climate',
    'wildfire',
    'wildfires',
    'emissions',
    'carbon',
    'renewable',
    'solar',
    'wind power',
    'ev',
    'electric vehicle',
    'glacier',
    'arctic',
    'drought',
    'flooding',
    'hurricane',
    'heatwave',
    'biodiversity',
    'net zero',
    'fossil fuel',
    'clean energy',
    'environment',
  ],
  'Culture': <String>[
    'movie',
    'film',
    'oscar',
    'oscars',
    'grammy',
    'juno',
    'tiff',
    'netflix',
    'album',
    'concert',
    'tour',
    'actor',
    'actress',
    'director',
    'fashion',
    'museum',
    'exhibition',
    'novel',
    'bestseller',
    'festival',
    'broadway',
    'tv series',
  ],
  'World': <String>[
    'united nations',
    'nato',
    'g7',
    'g20',
    'european union',
    'ukraine',
    'russia',
    'china',
    'india',
    'israel',
    'gaza',
    'iran',
    'hormuz',
    'london',
    'paris',
    'tokyo',
    'beijing',
    'moscow',
    'brussels',
    'middle east',
    'overseas',
    'global',
  ],
  'Canada': <String>[
    'canada',
    'canadian',
    'ontario',
    'quebec',
    'british columbia',
    'alberta',
    'manitoba',
    'saskatchewan',
    'nova scotia',
    'toronto',
    'vancouver',
    'montreal',
    'calgary',
    'edmonton',
    'winnipeg',
    'halifax',
    'rcmp',
    'via rail',
    'air canada',
    'indigenous',
    'first nations',
    'ttc',
  ],
};

final Map<String, List<RegExp>> _patterns = _keywords.map(
  (String category, List<String> terms) => MapEntry<String, List<RegExp>>(
    category,
    terms
        .map(
          (String term) =>
              RegExp('\\b${RegExp.escape(term)}\\b', caseSensitive: false),
        )
        .toList(),
  ),
);

String categorizeArticle(
  String headline,
  String summary,
  Iterable<String> tags,
  String sourceCategory,
) {
  final Map<String, int> scores = <String, int>{};
  for (final String value in tags) {
    final String tag = value.trim().toLowerCase();
    for (final MapEntry<String, String> entry in _tagCategories.entries) {
      if (tag.contains(entry.key)) {
        scores.update(entry.value, (int old) => old + 4, ifAbsent: () => 4);
      }
    }
  }
  for (final MapEntry<String, List<RegExp>> category in _patterns.entries) {
    int weight = scores[category.key] ?? 0;
    for (final RegExp word in category.value) {
      if (word.hasMatch(headline)) {
        weight += 3;
      } else if (word.hasMatch(summary)) {
        weight++;
      }
    }
    if (weight > 0) scores[category.key] = weight;
  }
  const Set<String> broad = <String>{'Canada', 'US', 'India', 'World'};
  String best = '';
  int highest = 0;
  for (final MapEntry<String, int> score in scores.entries) {
    if (score.value > highest ||
        score.value == highest &&
            broad.contains(best) &&
            !broad.contains(score.key)) {
      best = score.key;
      highest = score.value;
    }
  }
  return highest >= 3 ? best : normalizeNewsCategory(sourceCategory);
}

const countryTabs = {'Canada': 'CA', 'US': 'US', 'India': 'IN'};
String domesticCategory(String? scope) => switch (scope) {
  'US' => 'US',
  'IN' => 'India',
  _ => 'Canada',
};
String scopedCategory(String category, String? scope) {
  if (category.toLowerCase() == 'national' || category.isEmpty) {
    return domesticCategory(scope);
  }
  return normalizeNewsCategory(category);
}

String normalizeNewsCategory(String category) {
  final String value = category.trim();
  final String lower = value.toLowerCase();
  if (lower == 'business') return 'Finance';
  if (lower == 'national') return 'Canada';
  if (lower == 'usa' || lower == 'united states') return 'US';
  final String? baseline = CatalogueCategories.baseline
      .skip(2)
      .where((String item) => item.toLowerCase() == lower)
      .firstOrNull;
  if (baseline != null) return baseline;
  if (value.isEmpty ||
      <String>{'local', 'my feed', 'all'}.contains(lower) ||
      RegExp(r'[\x00-\x1f|]').hasMatch(value)) {
    return 'Canada';
  }
  return String.fromCharCodes(value.runes.take(40));
}
