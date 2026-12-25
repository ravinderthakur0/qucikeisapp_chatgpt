import 'news_article.dart';

class NewsSource {
  const NewsSource({
    required this.id,
    required this.publisher,
    required this.url,
    required this.category,
    this.region,
    this.credit,
    this.city,
    this.language,
    this.priority = 50,
  });

  final String id;
  final String publisher;
  final Uri url;
  final String category;
  final String? region;
  final String? credit;
  final String? city;
  final String? language;
  final int priority;
}

class AudioItem {
  const AudioItem({
    required this.id,
    required this.title,
    required this.publisher,
    required this.streams,
    required this.live,
    this.artwork,
    this.duration,
    this.subtitle = '',
    this.sourceId,
    this.briefing = false,
    this.favoriteSource,
  });

  factory AudioItem.fromJson(Map<String, Object?> json) => AudioItem(
    id: json['id']! as String,
    title: json['title']! as String,
    publisher: json['publisher'] as String? ?? '',
    streams: (json['streams']! as List<Object?>)
        .map(parseWebUri)
        .whereType<Uri>()
        .toList(),
    live: json['live'] == true,
    artwork: parseWebUri(json['artwork']),
    duration: json['duration'] is int
        ? Duration(milliseconds: json['duration']! as int)
        : null,
    subtitle: json['subtitle'] as String? ?? '',
  );

  final String id;
  final String title;
  final String publisher;
  final List<Uri> streams;
  final bool live;
  final Uri? artwork;
  final Duration? duration;
  final String subtitle;
  final String? sourceId;
  final bool briefing;
  final Map<String, Object?>? favoriteSource;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'publisher': publisher,
    'streams': streams.map((Uri value) => value.toString()).toList(),
    'live': live,
    'artwork': artwork?.toString(),
    'duration': duration?.inMilliseconds,
    'subtitle': subtitle,
  };
}

abstract final class CatalogueCategories {
  static const List<String> baseline = <String>[
    'My Feed',
    'Local',
    'Canada',
    'US',
    'India',
    'Politics',
    'Finance',
    'Sports',
    'Tech',
    'Climate',
    'Culture',
    'World',
  ];
}
