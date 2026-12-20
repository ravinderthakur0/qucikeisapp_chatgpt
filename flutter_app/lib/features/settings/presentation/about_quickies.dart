import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';

Uri? _publicLink(Object? value) {
  if (value is! String) return null;
  final url = Uri.tryParse(value);
  if (url == null || !const {'https', 'http'}.contains(url.scheme) ||
      url.userInfo.isNotEmpty || url.hasQuery || url.hasFragment ||
      url.hasPort || !url.host.contains('.') ||
      InternetAddress.tryParse(url.host) != null ||
      RegExp(r'(^|\.)(local|internal|localhost|test|invalid|lan|corp|onion)$')
          .hasMatch(url.host) ||
      url.host == 'quickies.online' || url.host.endsWith('.quickies.online') ||
      url.pathSegments.any((part) => RegExp(r'^[\w-]{32,}$').hasMatch(part))) {
    return null;
  }
  return url;
}

class _Publisher {
  _Publisher(this.name);

  final String name;
  final coverage = <String, Set<String>>{};
  final feeds = <Uri, Set<String>>{};
  Uri? website;
  Uri? feedSite;
}

class NewsSourceDirectory extends StatefulWidget {
  const NewsSourceDirectory({
    required this.sources,
    required this.platform,
    super.key,
  });

  final NewsSources sources;
  final PlatformServices platform;

  @override
  State<NewsSourceDirectory> createState() => _NewsSourceDirectoryState();
}

class _NewsSourceDirectoryState extends State<NewsSourceDirectory> {
  late final _directory = _load();

  Future<List<_Publisher>> _load() async {
    final publishers = <String, _Publisher>{};
    final countries = await Future.wait([
      for (final country in rssCountries.keys)
        widget.sources.priorityRows(country, localOnly: true),
    ]);
    const publisherSites = {
      'feeds.bbci.co.uk': 'https://www.bbc.co.uk/news',
      'rss.nytimes.com': 'https://www.nytimes.com',
    };
    for (final rows in countries) {
      for (final row in rows) {
        final name = (row['publisher'] as String).trim();
        if (name.isEmpty) continue;
        final country = rssCountries[row['country']]!;
        final category = row['category']! as String;
        final publisher = publishers.putIfAbsent(name.toLowerCase(), () => _Publisher(name));
        publisher.coverage.putIfAbsent(country, () => {}).add(category);
        publisher.website ??= _publicLink(row['website']) ?? _publicLink(row['site']);
        final feed = _publicLink(row['url']);
        if (feed == null) continue;
        publisher.feeds.putIfAbsent(feed, () => {}).add('$country · $category');
        publisher.website ??= _publicLink(publisherSites[feed.host]);
        if (!const {'feeds.feedburner.com', 'news.google.com'}.contains(feed.host)) {
          publisher.feedSite ??= Uri.parse(feed.origin);
        }
      }
    }
    return publishers.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('News Sources')),
    body: FutureBuilder<List<_Publisher>>(
      future: _directory,
      builder: (context, snapshot) {
        final rows = snapshot.data;
        if (rows == null) {
          return Center(child: snapshot.hasError
              ? const Text('The source directory is unavailable.')
              : const CircularProgressIndicator());
        }
        return ListView.builder(
          itemCount: rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return const ListTile(
                subtitle: Text('The configured catalogue by publisher and region. Publishers retain their rights. Open an original story for its full coverage.'),
              );
            }
            final row = rows[index - 1];
            return ExpansionTile(
              title: Text(row.name),
              subtitle: Text(row.coverage.keys.join(' · ')),
              children: [
                for (final entry in row.coverage.entries)
                  ListTile(title: Text(entry.key), subtitle: Text((entry.value.toList()..sort()).join(', '))),
                if ((row.website ?? row.feedSite) case final Uri website)
                  ListTile(
                    title: Text(row.website != null ? 'Publisher website' : 'Feed website'),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => widget.platform.openLink(website),
                  ),
                for (final entry in row.feeds.entries)
                  ListTile(
                    title: const Text('Public RSS feed'),
                    subtitle: Text(entry.value.join(', ')),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => widget.platform.openLink(entry.key),
                  ),
              ],
            );
          },
        );
      },
    ),
  );
}
