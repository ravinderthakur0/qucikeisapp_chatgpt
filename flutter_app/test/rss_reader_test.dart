import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/data/rss_decoder.dart';
import 'package:quickies/features/news/domain/article_links.dart';
import 'package:quickies/features/news/domain/story_cluster.dart';

void main() {
  test('normalizes and groups duplicate coverage without exposing query secrets', () {
    const RssDecoder parser = RssDecoder();
    final NewsSource source = NewsSource(
      id: 'local', publisher: 'Local news', url: Uri.https('news.example.com', '/rss'),
      category: 'Canada', region: 'NS',
    );
    final List<NewsArticle> items = parser.decode('''
      <rss xmlns:media="urn:media"><channel>
      <item><title>A major museum opens</title><link>https://news.example.com/new?utm_source=feed</link>
      <description><![CDATA[<b>Major</b> news.]]></description>
      <pubDate>Wed, 16 Dec 2026 15:00:00 -0400</pubDate><media:thumbnail url="https://news.example.com/image.jpg"/></item>
      <item><title>A major museum opens</title><link>https://others.example.com/new</link>
      <pubDate>Wed, 16 Dec 2026 19:03:00 GMT</pubDate><media:thumbnail url="https://others.example.com/img.jpg"/></item>
      </channel></rss>
    ''', source, DateTime.utc(2026, 12, 16, 21));
    expect(items.length, 2);
    expect(items.first.summary, 'Major news.');
    expect(items.first.publishedAt, DateTime.utc(2026, 12, 16, 19));
    expect(clusterStories(items).single.related.length, 1);
    final Uri link = shareArticleUri(items.first)!;
    expect(readArticleUri(link)?.id, items.first.id);
    expect(readArticleUri(link.replace(queryParameters: <String, String>{
      ...link.queryParameters, 'url': 'https://news.example.com/new?token=private',
    })), isNull);
  });
}
