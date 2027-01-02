import 'dart:collection';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/news_article.dart';
import '../domain/reader_categories.dart';

class DecodeCounts {
  int received = 0, missing = 0, headlines = 0, descriptions = 0, duplicates = 0;
}

final _word = RegExp(r'[\p{L}\p{N}][\p{L}\p{M}\p{N}’\-]*', unicode: true);
final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
final _boilerplate = RegExp(
  r'\b(?:click here|read (?:the )?(?:full (?:article|story)|more)|continue reading|learn more|'
  r'(?:no |this )?(?:summary|description|content) (?:is )?(?:currently )?(?:not available|unavailable|available)|'
  r'the post .*? appeared first on .*)\b',
  caseSensitive: false,
);

final _letters = RegExp(r'\p{L}', unicode: true);
final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
bool likelyEnglishArticle(String text) {
  var letters = 0, latin = 0;
  for (final m in _letters.allMatches(text).take(140)) {
    letters++;
    if (_latin.hasMatch(m[0]!)) latin++;
  }
  return letters < 4 || latin * 2 >= letters;
}

bool validHeadline(String text) {
  final title = text.trim().toLowerCase();
  return !const {'untitled', 'no title', 'n/a', 'null', 'undefined', 'read more'}.contains(title) &&
      _word.hasMatch(title.replaceAll(_url, ''));
}

final _credit = RegExp(
  r'^\s*(?:(?:representative|file|stock|featured|cover)\s+)?(?:image|photo(?:graph)?|picture|illustration|video|screenshot)(?:\s+(?:credits?|by|courtesy|source)\b|\s*[:|/-])'
  r'|^\s*(?:credits?|caption|courtesy of)\s*:'
  r'|\s*[\[(](?:representative|file|express|stock|ap|reuters|pti)?[ _-]*(?:photo|image|picture|screenshot|illustration|credit)\b[^\])]*[\])]\s*\.?$',
  caseSensitive: false,
);
final _captionMarkup = RegExp(
  r'<(?:figure|figcaption|img)\b|(?:wp-caption|photo-caption|image-caption|image-credit)',
  caseSensitive: false,
);
final _unspaced = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\u0e00-\u0e7f]');

String? newsSummary(String raw, String headline) {
  if (raw.isEmpty) return null;
  if (_captionMarkup.hasMatch(raw)) {
    final fragment = html.parseFragment(raw);
    for (final node in fragment.querySelectorAll(
      'figure,figcaption,img,.wp-caption,.wp-caption-text,.photo-caption,.image-caption,.image-credit',
    )) {
      node.remove();
    }
    raw = fragment.outerHtml;
  }
  var text = raw.contains('<') || raw.contains('&') ? cleanFeedText(raw) : raw.trim();
  final credit = _credit.firstMatch(text);
  if (credit != null) text = text.substring(0, credit.start).trim();
  if (text.isEmpty || text.toLowerCase() == headline.trim().toLowerCase()) {
    return null;
  }
  final plain = text.replaceAll(_url, ' ').replaceAll(_boilerplate, ' ');
  final words = _word.allMatches(plain).take(20).length;
  if (words < 20 && _unspaced.allMatches(plain).take(40).length < 40) {
    return null;
  }
  final tokens = _word.allMatches(text).take(61).toList();
  if (tokens.length > 60) {
    final preview = text.substring(0, tokens[60].start).trimRight();
    final stop = RegExp(r'[.!?।。](?:\s|$)').allMatches(preview).lastOrNull;
    if (stop != null && stop.start >= tokens[19].end) {
      return preview.substring(0, stop.start + 1);
    }
    return '${text.substring(0, tokens[59].end)}…';
  }
  if (text.length > 360 && _unspaced.hasMatch(text)) {
    return '${String.fromCharCodes(text.runes.take(360))}…';
  }
  return text;
}

String? _itemSummary(XmlElement entry, String headline) {
  for (final tag in const ['description', 'summary', 'encoded', 'content']) {
    for (final node in entry.childElements) {
      if (node.name.local != tag || node.name.prefix == 'media' ||
          (node.namespaceUri ?? '').contains('search.yahoo.com/mrss')) {
        continue;
      }
      final value = newsSummary(node.children.whereType<XmlElement>().isEmpty
          ? node.innerText : node.children.map((c) => c.toXmlString()).join(), headline);
      if (value != null) return value;
    }
  }
  return null;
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
      final lang = entry.getAttribute('xml:lang') ?? document.rootElement.getAttribute('xml:lang');
      if (lang != null && RegExp(r'^[a-z]{2}([-_]|$)', caseSensitive: false).hasMatch(lang) &&
          !lang.toLowerCase().startsWith('en') ||
          !validHeadline(headline) || !likelyEnglishArticle(headline)) {
        counts?.headlines++;
        continue;
      }
      if (url == null) continue;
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
      final summary = _itemSummary(entry, headline);
      if (summary == null || !likelyEnglishArticle(summary)) {
        counts?.descriptions++;
        continue;
      }
      if (rows.containsKey(id)) {
        counts?.duplicates++;
        continue;
      }
      imageOptions?[id] = images;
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
          type.isNotEmpty && type != 'application/octet-stream' && !type.startsWith('image/') ||
          medium != null && medium != 'image') {
        continue;
      }
      final Uri? uri = _resolve(
        article,
        element.getAttribute('url') ??
            (atom ? element.getAttribute('href') : null),
      );
      if (uri == null || !_eligibleImage(uri)) continue;
      if (!type.startsWith('image/') &&
          medium != 'image' &&
          RegExp(r'\.(?:mp3|m4a|aac|ogg|opus|wav|mp4|m4v|mov|pdf)$',
              caseSensitive: false).hasMatch(uri.path)) {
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
  // Canadian publishers and BBC use RFC 822 zone names.
  raw = raw.trim();
  const offsets = {'EST':'-0500','EDT':'-0400','CST':'-0600','CDT':'-0500',
    'MST':'-0700','MDT':'-0600','PST':'-0800','PDT':'-0700','UT':'+0000','UTC':'+0000'};
  final offset = offsets[raw.split(' ').last];
  if (offset != null) raw = raw.substring(0, raw.lastIndexOf(' ') + 1) + offset;
  final DateTime? iso = DateTime.tryParse(raw);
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
  var plain = html.parseFragment(clean.replaceAll(
    RegExp(r'</?(?:br|p|div|li|h[1-6])\b[^>]*>', caseSensitive: false), ' ',
  )).text ?? '';
  if (RegExp(
    r'&(?:#x?[0-9a-f]+|[a-z]+);',
    caseSensitive: false,
  ).hasMatch(plain)) {
    plain = html.parseFragment(plain.replaceAll('<', '&lt;')).text ?? '';
  }
  return plain.replaceAll(RegExp(r'[\s\u200b\ufeff\ufffc\ufffd]+'), ' ').trim();
}
