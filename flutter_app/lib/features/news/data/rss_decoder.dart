import 'dart:collection';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';

class DecodeCounts {
  int received = 0, missing = 0;
}

class RssDecoder {
  const RssDecoder();

  static String repair(String raw) => raw
      .replaceFirst(RegExp(r'^\uFEFF'), '')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
      .replaceAll(RegExp(r'&(?!amp;|lt;|gt;|quot;|apos;|#\d+;|#x[0-9a-fA-F]+;)'), '&amp;');

  List<NewsArticle> decode(
    String raw,
    NewsSource source,
    DateTime now, {
    Map<String, List<Uri>>? imageOptions,
    DecodeCounts? counts,
  }) {
    final XmlDocument document = XmlDocument.parse(raw);
    if (!<String>{
      'rss',
      'feed',
      'RDF',
    }.contains(document.rootElement.name.local)) {
      throw const FormatException('Invalid RSS or Atom document');
    }
    final LinkedHashMap<String, NewsArticle> rows =
        LinkedHashMap<String, NewsArticle>();
    final Iterable<XmlElement> entries = document.descendants
        .whereType<XmlElement>()
        .where(
          (XmlElement element) =>
              <String>{'item', 'entry'}.contains(element.name.local),
        );
    for (final XmlElement entry in entries) {
      counts?.received++;
      final String headline = cleanFeedText(
        _firstText(entry, <String>['title']),
      );
      final Uri? url = _articleLink(entry, source.url);
      if (headline.isEmpty || url == null) continue;
      final List<Uri> images = _images(entry, url).take(4).toList();
      if (images.isEmpty) {
        counts?.missing++;
        continue;
      }
      final DateTime? published = feedDate(
        _firstText(entry, <String>['pubDate', 'published', 'updated', 'date']),
      );
      if (published == null ||
          published.isAfter(now.add(const Duration(minutes: 15)))) {
        continue;
      }
      final String id = articleId(url);
      imageOptions?[id] = images;
      final String summary = cleanFeedText(
        _firstText(entry, <String>[
          'description',
          'summary',
          'encoded',
          'content',
        ]),
      );
      final Iterable<String> categories = entry.childElements
          .where((XmlElement child) => child.name.local == 'category')
          .map(
            (XmlElement category) =>
                category.getAttribute('term') ?? category.innerText,
          );
      rows[id] = NewsArticle(
        id: id,
        headline: headline,
        summary: summary,
        publisher: source.publisher,
        url: url,
        imageUrl: images.first,
        category: source.id.startsWith('rss-')
            ? source.category
            : countryTabs.containsKey(normalizeNewsCategory(source.category))
            ? categorizeArticle(headline, summary, categories, source.category)
            : normalizeNewsCategory(source.category),
        region: source.region,
        city: source.city,
        feedId: source.id,
        credit: source.credit ?? 'Source: ${source.publisher}',
        publishedAt: published,
        author: _nonempty(
          cleanFeedText(_firstText(entry, <String>['creator', 'author'])),
        ),
      );
    }
    return rows.values.toList(growable: false);
  }

  static Uri? _articleLink(XmlElement entry, Uri base) {
    for (final XmlElement child in entry.childElements.where(
      (XmlElement child) => child.name.local == 'link',
    )) {
      if ((child.getAttribute('rel') ?? 'alternate') != 'alternate') continue;
      final Uri? candidate = _resolve(
        base,
        child.getAttribute('href') ?? child.innerText,
      );
      if (candidate != null) return candidate;
    }
    return parseWebUri(_firstText(entry, <String>['guid', 'id']));
  }

  static Iterable<Uri> _images(XmlElement entry, Uri article) sync* {
    final Set<Uri> seen = <Uri>{};
    for (final XmlElement element
        in entry.descendants.whereType<XmlElement>()) {
      final String local = element.name.local;
      final String type = (element.getAttribute('type') ?? '').toLowerCase();
      final String? medium = element.getAttribute('medium');
      final bool media = <String>{
        'thumbnail',
        'content',
        'enclosure',
      }.contains(local);
      final bool atom =
          local == 'link' && element.getAttribute('rel') == 'enclosure';
      if (!media && !atom ||
          type.isNotEmpty && !type.startsWith('image/') ||
          medium != null && medium != 'image') {
        continue;
      }
      final Uri? uri = _resolve(
        article,
        element.getAttribute('url') ??
            (atom ? element.getAttribute('href') : null),
      );
      if (uri == null || !_eligibleImage(uri)) continue;
      if (local != 'thumbnail' &&
          type.isEmpty &&
          medium == null &&
          !RegExp(
            r'\.(?:jpe?g|png|webp|avif|gif)$',
            caseSensitive: false,
          ).hasMatch(uri.path) &&
          element.getAttribute('width') == null) {
        continue;
      }
      if (seen.add(uri)) yield uri;
    }
    for (final String name in <String>[
      'description',
      'encoded',
      'summary',
      'content',
    ]) {
      final String markup = _firstText(entry, <String>[name]);
      if (!markup.contains('<')) continue;
      for (final element
          in html.parseFragment(markup).querySelectorAll('img')) {
        for (final String attribute in <String>[
          'data-src',
          'data-original',
          'src',
        ]) {
          final Uri? uri = _resolve(article, element.attributes[attribute]);
          if (uri != null && _eligibleImage(uri) && seen.add(uri)) yield uri;
        }
      }
    }
  }

  static bool _eligibleImage(Uri? url) =>
      url != null &&
      url.host.contains('.') &&
      !RegExp(
        r'placeholder|noimage|no-image|spacer|tracking-pixel',
        caseSensitive: false,
      ).hasMatch(url.path);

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
        if (element.name.local == name && element.innerText.trim().isNotEmpty) {
          return element.innerText;
        }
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
    final RegExpMatch? zone = RegExp(r'([+-])(\d{2})(\d{2})$')
        .firstMatch(raw.trim());
    if (zone == null) return null;
    try {
      final DateTime base = HttpDate.parse(
        '${raw.substring(0, zone.start).trim()} GMT',
      );
      final int offset =
          int.parse(zone.group(2)!) * 60 + int.parse(zone.group(3)!);
      return base.subtract(
        Duration(minutes: zone.group(1) == '-' ? -offset : offset),
      );
    } on Exception {
      return null;
    }
  }
}

String cleanFeedText(String raw) {
  final String clean = raw.replaceAll(
    RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
    ' ',
  );
  var plain = html.parseFragment(clean).text ?? '';
  if (RegExp(
    r'&(?:#x?[0-9a-f]+|[a-z]+);',
    caseSensitive: false,
  ).hasMatch(plain)) {
    plain = html.parseFragment(plain.replaceAll('<', '&lt;')).text ?? '';
  }
  return plain.replaceAll(RegExp(r'[\s\u200b\ufeff\ufffc\ufffd]+'), ' ').trim();
}
