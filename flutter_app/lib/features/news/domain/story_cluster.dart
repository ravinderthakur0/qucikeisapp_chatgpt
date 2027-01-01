import '../../../core/models/news_article.dart';

class StoryCluster {
  const StoryCluster(this.id, this.lead, this.related);

  final String id;
  final NewsArticle lead;
  final List<NewsArticle> related;
}

const Set<String> _generic = <String>{
  'a', 'an', 'and', 'are', 'the', 'in', 'on', 'that', 'with', 'was', 'this',
  'news', 'new', 'today', 'live', 'update', 'latest', 'report', 'reports',
  'said', 'says', 'will', 'video', 'for', 'from', 'after', 'over', 'about',
};

const Set<String> _developments = <String>{
  'sign', 'deal', 'charg', 'court', 'meet', 'death', 'arrest', 'resign',
  'vote', 'result', 'protest', 'kill', 'cancel',
};

String _normalize(String title) =>
    title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

Set<String> _tokens(String title) => _normalize(title).split(' ')
    .where((String word) => word.length >= 3 && !_generic.contains(word)).map((String word) {
      for (final String suffix in <String>['ing', 'ed', 'es', 's']) {
        if (word.endsWith(suffix) && word.length > suffix.length + 3) {
          return word.substring(0, word.length - suffix.length);
        }
      }
      return word;
    }).toSet();

List<StoryCluster> clusterStories(Iterable<NewsArticle> articles) {
  final List<NewsArticle> ordered = articles.toList()
    ..sort((NewsArticle a, NewsArticle b) => b.publishedAt.compareTo(a.publishedAt));
  final titles = <String>[];
  final words = <Set<String>>[];
  final List<List<NewsArticle>> groups = <List<NewsArticle>>[];
  final Map<String, List<int>> inverted = <String, List<int>>{};
  final Set<String> urls = <String>{};
  for (final NewsArticle article in ordered) {
    if (!urls.add(articleId(article.url))) continue;
    final String headline = _normalize(article.headline);
    final Set<String> tokens = _tokens(article.headline);
    final Set<String> keys = <String>{'full:$headline', ...tokens.take(24)};
    final Set<int> indexes = <int>{
      for (final String key in keys) ...?inverted[key],
    };
    int? matched;
    for (final int i in indexes.take(80)) {
      final NewsArticle other = groups[i].first;
      if (other.publishedAt.difference(article.publishedAt).abs() > const Duration(hours: 48)) continue;
      if (headline == titles[i] || _nearMatch(article, other, tokens, words[i])) {
        matched = i;
        break;
      }
    }
    if (matched != null) {
      groups[matched].add(article);
    } else {
      for (final String token in keys) {
        final List<int> list = inverted.putIfAbsent(token, () => <int>[]);
        list.insert(0, groups.length);
        if (list.length > 18) list.removeLast();
      }
      titles.add(headline);
      words.add(tokens);
      groups.add(<NewsArticle>[article]);
    }
  }
  return groups.map((List<NewsArticle> group) =>
    StoryCluster(group.first.id, group.first, group.skip(1).toList(growable: false))).toList(growable: false);
}

bool _nearMatch(NewsArticle a, NewsArticle b, Set<String> tokens, Set<String> other) {
  final int overlap = tokens.intersection(other).length;
  if (overlap < 5) return false;
  if (overlap / (tokens.length + other.length - overlap) < .70 ||
      overlap / (tokens.length < other.length ? tokens.length : other.length) < .76) {
    return false;
  }
  final Set<String> different = <String>{...tokens.difference(other), ...other.difference(tokens)};
  return different.intersection(_developments).isEmpty &&
      _tokens(a.summary.split(' ').take(18).join(' '))
          .intersection(_tokens(b.summary.split(' ').take(18).join(' '))).length >= 4;
}
