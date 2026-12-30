import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/core/models/catalogue.dart';
import 'package:quickies/core/models/news_article.dart';
import 'package:quickies/features/news/data/rss_decoder.dart';
import 'package:quickies/features/news/domain/article_links.dart';
import 'package:quickies/features/news/domain/story_cluster.dart';

void main() {
  test('rejects captions and uses a meaningful alternate RSS field', () {
    const body = 'The city announced that the bridge will reopen to traffic on Monday after engineers completed a detailed inspection of its support beams.';
    expect(newsSummary('Woman Experiencing Throat and Chest Discomfort (1)', 'Health'), isNull);
    expect(newsSummary('goa police (Representative_Photo_ SP North, Goa Police official X account)', 'Goa'), isNull);
    expect(newsSummary('Photo by Alex: $body', 'Bridge'), isNull);
    expect(newsSummary('<figure><figcaption>Photo by Alex</figcaption></figure><p>$body</p>', 'Bridge'), body);
    expect(newsSummary('$body $body $body', 'Bridge'), '$body $body');
    final now = DateTime.utc(2026,12,30);
    final source = NewsSource(id:'test',publisher:'News',url:Uri.https('news.example.org','/feed'),category:'World');
    final item = const RssDecoder().decode('''<rss xmlns:content="urn:content" xmlns:media="urn:media"><channel><item>
    <title>Bridge reopens</title><link>https://news.example.org/bridge</link>
    <pubDate>${now.toIso8601String()}</pubDate>
    <media:description>Image of the bridge. $body</media:description>
    <description>Bridge photo (1)</description><content:encoded><![CDATA[<p>$body</p>]]></content:encoded>
    <enclosure url="https://news.example.org/bridge.jpg" type="image/jpeg"/>
    </item></channel></rss>''',source,now);
    expect(item.single.summary,body);
  });
  test('quality gate counts cleaned text and canonical duplicates', () {
    final source = NewsSource(id: 'rss-test', publisher: 'News',
        url: Uri.https('news.example.org', '/rss'), category: 'World');
    final counts = DecodeCounts();
    final now = DateTime.utc(2026, 12, 24);
    String item(String path, String summary, {String title = 'Harbour opens', bool image = true}) =>
        '<item><title>$title</title><link>https://news.example.org/$path</link>'
        '<description><![CDATA[$summary]]></description><pubDate>${now.toIso8601String()}</pubDate>'
        '${image ? '<enclosure url="https://news.example.org/photo.jpg" type="image/jpeg"/>' : ''}</item>';
    const good = '<p>Ships return to</p><p>the   local harbour after crews completed safety inspections and cleared the shipping lanes following a week of winter storms.</p>';
    final rows = const RssDecoder().decode('<rss><channel>'
        '${item("a", good)}${item("a?utm_source=rss", good)}'
        '${item("b", "One two three four five <script>more</script>")}'
        '${item("c", "Click here to read the full article")}'
        '${item("d", good, title: "Untitled")}${item("e", good, image: false)}'
        '</channel></rss>', source, now, counts: counts);
    expect(rows.single.summary, 'Ships return to the local harbour after crews completed safety inspections and cleared the shipping lanes following a week of winter storms.');
    expect(counts.received, 6);
    expect(counts.duplicates, 1);
    expect(counts.descriptions, 2);
    expect(counts.headlines, 1);
    expect(counts.missing, 1);
  });

  test('normalizes and groups duplicate coverage without exposing query secrets', () {
    const RssDecoder parser = RssDecoder();
    final NewsSource source = NewsSource(
      id: 'local', publisher: 'Local news', url: Uri.https('news.example.com', '/rss'),
      category: 'Canada', region: 'NS',
    );
    final List<NewsArticle> items = parser.decode('''
      <rss xmlns:media="urn:media"><channel>
      <item><title>A major museum opens</title><link>https://news.example.com/new?utm_source=feed</link>
      <description><![CDATA[<b>Major</b> news for local museum visitors as the city opens a new gallery featuring exhibits about shipping and the early history of the harbour.]]></description>
      <pubDate>Wed, 16 Dec 2026 15:00:00 -0400</pubDate><media:thumbnail url="https://news.example.com/image.jpg"/></item>
      <item><title>A major museum opens</title><link>https://others.example.com/new</link><description>Local residents celebrate the new museum opening as the city unveils its first permanent exhibition dedicated to the history of the harbour.</description>
      <pubDate>Wed, 16 Dec 2026 19:03:00 GMT</pubDate><media:thumbnail url="https://others.example.com/img.jpg"/></item>
      </channel></rss>
    ''', source, DateTime.utc(2026, 12, 16, 21));
    expect(items.length, 2);
    expect(items.first.summary, 'Major news for local museum visitors as the city opens a new gallery featuring exhibits about shipping and the early history of the harbour.');
    expect(items.first.publishedAt, DateTime.utc(2026, 12, 16, 19));
    expect(clusterStories(items).single.related.length, 1);
    final Uri link = shareArticleUri(items.first)!;
    expect(readArticleUri(link)?.id, items.first.id);
    expect(readArticleUri(link.replace(queryParameters: <String, String>{
      ...link.queryParameters, 'url': 'https://news.example.com/new?token=private',
    })), isNull);
  });
}
