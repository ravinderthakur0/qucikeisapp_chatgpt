import '../../../core/models/news_article.dart';

const String quickiesHost = 'quickies.online';

Uri? _publisher(Uri original) {
  if (parseWebUri(original.toString()) == null || original.hasPort || !original.host.contains('.')) return null;
  final String suffix = original.host.split('.').last;
  if (!RegExp(r'^[a-z]{2,}$', caseSensitive: false).hasMatch(suffix) ||
      <String>{'local', 'internal', 'localhost'}.contains(suffix.toLowerCase())) {
    return null;
  }
  const Set<String> sensitive = <String>{
    'token', 'access_token', 'auth', 'authorization', 'signature', 'key',
    'api_key', 'api-key', 'password', 'session', 'sessionid',
  };
  if (original.queryParameters.keys.any((String name) {
    final String key = name.toLowerCase();
    return sensitive.contains(key) || key.startsWith('x-amz-') || key.startsWith('x-goog-');
  })) {
    return null;
  }
  final Uri canonical = canonicalArticleUri(original);
  return canonical.toString().length <= 1600 ? canonical : null;
}

Uri? shareArticleUri(NewsArticle article) {
  final Uri? publisher = _publisher(article.url);
  if (publisher == null) return null;
  return Uri.https(quickiesHost, '/article/${articleId(publisher)}', <String, String>{
    'url': publisher.toString(),
    'title': _shorten(article.headline, 180),
    'publisher': _shorten(article.publisher, 95),
  });
}

NewsArticle? readArticleUri(Uri link) {
  if (link.scheme != 'https' || link.host != quickiesHost || link.userInfo.isNotEmpty ||
      link.hasPort || link.toString().length > 6000 || link.pathSegments.length != 2 ||
      link.pathSegments.first != 'article') {
    return null;
  }
  final Uri? original = parseWebUri(link.queryParameters['url']);
  final Uri? publisher = original != null ? _publisher(original) : null;
  final String id = link.pathSegments.last;
  if (publisher == null || articleId(publisher) != id) return null;
  return NewsArticle(
    id: id, headline: _shorten(link.queryParameters['title'] ?? publisher.host, 180),
    publisher: _shorten(link.queryParameters['publisher'] ?? publisher.host, 95),
    url: publisher, summary: '', category: 'My Feed', publishedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );
}

String _shorten(String value, int length) => String.fromCharCodes(value.runes.take(length));
