import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';

class SpokenShow {
  const SpokenShow({
    required this.feed,
    required this.title,
    this.publisher = '',
    this.language = '',
    this.country = '',
    this.category = '',
    this.artwork,
    this.briefing = false,
    this.featured = false,
    this.priority = 50,
    this.keywords = '',
    this.description = '',
    this.alternateArtwork = const <Uri>[],
  });

  static SpokenShow? fromJson(
    Map<String, Object?> row, {
    String keywords = '',
  }) {
    final Uri? feed = parseWebUri(row['feed']);
    final String title = row['title'] as String? ?? '';
    if (feed == null || feed.scheme != 'https' || title.isEmpty) return null;
    return SpokenShow(
      feed: feed,
      title: title,
      publisher: row['publisher'] as String? ?? '',
      language: row['language'] as String? ?? '',
      country: row['country'] as String? ?? '',
      category: row['category'] as String? ?? '',
      artwork: parseWebUri(row['artwork']),
      briefing: row['briefing'] == true,
      featured: row['featured'] == true,
      priority: row['priority'] as int? ?? 50,
      keywords: keywords.isEmpty ? row['keywords'] as String? ?? '' : keywords,
      description: row['description'] as String? ?? '',
      alternateArtwork:
          (row['alternateArtwork'] as List<Object?>? ?? const <Object?>[])
              .map(parseWebUri)
              .whereType<Uri>()
              .take(3)
              .toList(),
    );
  }

  final Uri feed;
  final String title;
  final String publisher;
  final String language;
  final String country;
  final String category;
  final Uri? artwork;
  final List<Uri> alternateArtwork;
  final bool briefing;
  final bool featured;
  final int priority;
  final String keywords;
  final String description;

  String get id => '${briefing ? 'brief' : 'podcast'}:${articleId(feed)}';
  String get subtitle => <String>[
    publisher,
    category,
    language,
    country,
  ].where((String text) => text.isNotEmpty).join('  |  ');

  Map<String, Object?> toJson() => <String, Object?>{
    'feed': feed.toString(),
    'title': title,
    'publisher': publisher,
    'language': language,
    'country': country,
    'category': category,
    'artwork': artwork?.toString(),
    'briefing': briefing,
    'featured': featured,
    'priority': priority,
    'keywords': keywords,
    'description': description,
    if (alternateArtwork.isNotEmpty)
      'alternateArtwork': alternateArtwork
          .map((Uri url) => url.toString())
          .toList(),
  };
}

class SpokenEpisode {
  const SpokenEpisode(this.item, this.published, this.summary);

  final AudioItem item;
  final DateTime? published;
  final String summary;
}
