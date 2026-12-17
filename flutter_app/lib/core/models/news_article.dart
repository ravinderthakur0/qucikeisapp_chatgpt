import 'dart:convert';

import 'package:crypto/crypto.dart';

class NewsArticle {
  const NewsArticle({
    required this.id,
    required this.headline,
    required this.summary,
    required this.publisher,
    required this.url,
    required this.category,
    required this.publishedAt,
    this.imageUrl,
    this.feedId,
    this.region,
    this.city,
    this.author,
    this.credit,
    this.sponsored = false,
  });

  factory NewsArticle.fromJson(Map<String, Object?> json) {
    final String url = json['url']! as String;
    return NewsArticle(
      id: json['id'] as String? ?? articleId(Uri.parse(url)),
      headline: json['headline']! as String,
      summary: json['summary'] as String? ?? '',
      publisher: json['publisher']! as String,
      url: Uri.parse(url),
      category: json['category']! as String,
      publishedAt: DateTime.fromMillisecondsSinceEpoch(
        json['publishedAt']! as int,
        isUtc: true,
      ),
      imageUrl: parseWebUri(json['imageUrl']),
      feedId: json['feedId'] as String?,
      region: json['region'] as String?,
      city: json['city'] as String?,
      author: json['author'] as String?,
      credit: json['credit'] as String?,
      sponsored: json['sponsored'] == true,
    );
  }

  final String id;
  final String headline;
  final String summary;
  final String publisher;
  final Uri url;
  final String category;
  final DateTime publishedAt;
  final Uri? imageUrl;
  final String? feedId;
  final String? region;
  final String? city;
  final String? author;
  final String? credit;
  final bool sponsored;

  NewsArticle withImage(Uri image) => NewsArticle(
    id: id,
    headline: headline,
    summary: summary,
    publisher: publisher,
    url: url,
    category: category,
    publishedAt: publishedAt,
    imageUrl: image,
    feedId: feedId,
    region: region,
    city: city,
    author: author,
    credit: credit,
    sponsored: sponsored,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'headline': headline,
    'summary': summary,
    'publisher': publisher,
    'url': url.toString(),
    'category': category,
    'publishedAt': publishedAt.millisecondsSinceEpoch,
    'imageUrl': imageUrl?.toString(),
    'feedId': feedId,
    'region': region,
    if (city != null) 'city': city,
    'author': author,
    'credit': credit,
    'sponsored': sponsored,
  };
}

Uri? parseWebUri(Object? value) {
  final Uri? uri = value is String ? Uri.tryParse(value.trim()) : null;
  if (uri == null ||
      !<String>{'https', 'http'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

const Set<String> _trackingKeys = <String>{
  'fbclid',
  'gclid',
  'dclid',
  'msclkid',
  'mc_cid',
  'mc_eid',
  'igshid',
  'srsltid',
  'vero_id',
  '_hsenc',
  '_hsmi',
  'twclid',
  'gbraid',
  'wbraid',
};

Uri canonicalArticleUri(Uri original) {
  final List<String> parameters = original.query.split('&').where((
    String field,
  ) {
    final String raw = field.split('=').first;
    String name;
    try {
      name = Uri.decodeQueryComponent(raw).toLowerCase();
    } on FormatException {
      name = raw.toLowerCase();
    }
    return !name.startsWith('utm_') && !_trackingKeys.contains(name);
  }).toList();
  final bool defaultPort =
      !original.hasPort ||
      original.scheme == 'https' && original.port == 443 ||
      original.scheme == 'http' && original.port == 80;
  final String path = original.normalizePath().path;
  return Uri(
    scheme: original.scheme,
    host: original.host.toLowerCase(),
    port: defaultPort ? null : original.port,
    path: path.isEmpty ? '/' : path,
    query: original.hasQuery && parameters.isNotEmpty
        ? parameters.join('&')
        : null,
  );
}

String articleId(Uri original) => base64Url
    .encode(
      sha256
          .convert(utf8.encode(canonicalArticleUri(original).toString()))
          .bytes,
    )
    .replaceFirst(RegExp(r'=+$'), '');
