import 'dart:collection';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';

class RssDecoder {
  const RssDecoder();

  List<NewsArticle> decode(String raw, NewsSource source, DateTime now) {
    final XmlDocument document = XmlDocument.parse(raw);
    final LinkedHashMap<String, NewsArticle> rows = LinkedHashMap<String, NewsArticle>();
    final Iterable<XmlElement> entries = document.descendants.whereType<XmlElement>()
        .where((XmlElement element) => <String>{'item', 'entry'}.contains(element.name.local));
    for (final XmlElement entry in entries.take(150)) {
      final String headline = cleanFeedText(_firstText(entry, <String>['title']));
      final Uri? url = _articleLink(entry, source.url);
      if (headline.isEmpty || url == null) continue;
      final Uri? image = _image(entry, url);
      if (image == null) continue;
      final DateTime? published = feedDate(_firstText(entry, <String>['pubDate', 'published', 'updated', 'date']));
      if (published == null || published.isAfter(now.add(const Duration(minutes: 15)))) continue;
      final String id = articleId(url);
      final String summary = cleanFeedText(_firstText(entry, <String>['description', 'summary', 'encoded', 'content']));
      final Iterable<String> categories = entry.childElements.where((XmlElement child) => child.name.local == 'category')
          .map((XmlElement category) => category.getAttribute('term') ?? category.innerText);
      rows[id] = NewsArticle(
        id: id,
        headline: headline,
        summary: summary,
        publisher: source.publisher,
        url: url,
        imageUrl: image,
        category: categorizeArticle(headline, summary, categories, source.category),
        region: source.region,
        feedId: source.id,
        credit: source.credit ?? 'Source: ${source.publisher}',
        publishedAt: published,
        author: _nonempty(cleanFeedText(_firstText(entry, <String>['creator', 'author']))),
      );
    }
    return rows.values.toList(growable: false);
  }

  static Uri? _articleLink(XmlElement entry, Uri base) {
    for (final XmlElement child in entry.childElements.where((XmlElement child) => child.name.local == 'link')) {
      if ((child.getAttribute('rel') ?? 'alternate') != 'alternate') continue;
      final Uri? candidate = _resolve(base, child.getAttribute('href') ?? child.innerText);
      if (candidate != null) return candidate;
    }
    return _resolve(base, _firstText(entry, <String>['guid', 'id']));
  }

  static Uri? _image(XmlElement entry, Uri article) {
    for (final XmlElement element in entry.descendants.whereType<XmlElement>()) {
      final String local = element.name.local;
      final String? url = element.getAttribute('url');
      if (local != 'thumbnail' && local != 'content' && local != 'enclosure') continue;
      final String type = element.getAttribute('type') ?? '';
      if (local == 'enclosure' && !type.startsWith('image/')) continue;
      if (local == 'content' && type.isNotEmpty && !type.startsWith('image/')) continue;
      if (local == 'content' && element.getAttribute('medium') == 'video') continue;
      final Uri? uri = _resolve(article, url);
      if (_eligibleImage(uri)) return uri;
    }
    for (final String name in <String>['description', 'encoded', 'summary', 'content']) {
      final String markup = _firstText(entry, <String>[name]);
      for (final element in html.parseFragment(markup).querySelectorAll('img')) {
        final Uri? uri = _resolve(article, element.attributes['src']);
        if (_eligibleImage(uri)) return uri;
      }
    }
    return null;
  }

  static bool _eligibleImage(Uri? url) =>
      url != null && url.host.contains('.') &&
      !RegExp(r'placeholder|noimage|no-image|spacer|tracking-pixel', caseSensitive: false)
          .hasMatch(url.path);

  static Uri? _resolve(Uri base, String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      return parseWebUri(base.resolve(value.trim()).toString());
    } on Exception {
      return null;
    }
  }

  static String _firstText(XmlElement node, List<String> names) {
    for (final String name in names) {
      for (final XmlElement element in node.childElements) {
        if (element.name.local == name && element.innerText.trim().isNotEmpty) return element.innerText;
      }
    }
    return '';
  }

  static String? _nonempty(String value) => value.isEmpty ? null : value;
}

DateTime? feedDate(String raw) {
  final DateTime? iso = DateTime.tryParse(raw.trim());
  if (iso != null) return iso.toUtc();
  try {
    return HttpDate.parse(raw).toUtc();
  } on Exception {
    final RegExpMatch? zone = RegExp(r'([+-])(\d{2})(\d{2})$').firstMatch(raw.trim());
    if (zone == null) return null;
    try {
      final DateTime base = HttpDate.parse('${raw.substring(0, zone.start).trim()} GMT');
      final int offset = int.parse(zone.group(2)!) * 60 + int.parse(zone.group(3)!);
      return base.subtract(Duration(minutes: zone.group(1) == '-' ? -offset : offset));
    } on Exception {
      return null;
    }
  }
}

String cleanFeedText(String raw) {
  final String clean = raw.replaceAll(RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ');
  final String plain = html.parseFragment(clean).text ?? '';
  return plain.replaceAll(RegExp(r'[\s\u200b\ufeff\ufffc]+'), ' ').trim();
}
