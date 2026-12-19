import 'package:material_ui/material_ui.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/presentation/news_controller.dart';
import '../../news/ads/demo_feed_ad.dart';
import '../data/reader_settings.dart';
import 'setup_glass.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.settings,
    required this.news,
    required this.platform,
    required this.onChangeRegion,
    required this.onRefresh,
    super.key,
  });
  final ReaderSettings settings;
  final NewsController news;
  final PlatformServices platform;
  final VoidCallback onChangeRegion, onRefresh;

  Widget _row(IconData icon, String label, VoidCallback tap, {bool? value}) {
    return ListTile(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Icon(icon, size: 21),
      horizontalTitleGap: 12,
      minLeadingWidth: 22,
      title: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
      trailing: value == null
          ? const Icon(Icons.chevron_right_rounded, size: 22)
          : Switch.adaptive(
              value: value,
              onChanged: (_) => tap(),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
      onTap: tap,
    );
  }

  Widget _panel(
    BuildContext context,
    String title,
    List<Widget> rows, {
    bool back = false,
  }) => SetupCanvas(
    child: ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 16),
          child: Row(
            children: [
              if (back) const BackButton(),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.8,
                  ),
                ),
              ),
            ],
          ),
        ),
        SetupGlass(
          child: Material(
            color: Colors.transparent,
            child: Column(
              children: [
                for (final row in rows) ...[
                  if (row != rows.first)
                    const Divider(height: 1, indent: 50, endIndent: 16),
                  row,
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => _panel(context, 'Settings', [
      _row(
        Icons.dark_mode_outlined,
        'Theme',
        () => settings.setDarkReading(!settings.darkReading),
        value: settings.darkReading,
      ),
      _row(Icons.bookmark_outline, 'Saved Articles', () => _bookmarks(context)),
      _row(Icons.location_on_outlined, 'Change Region', onChangeRegion),
      _row(Icons.dashboard_outlined, 'Dashboard', () => _daily(context)),
      _row(Icons.refresh, 'Refresh Feed', onRefresh),
      _row(Icons.info_outline, 'About Quickies', () => _about(context)),
    ]),
  );

  void _bookmarks(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Saved Articles')),
        body: ListenableBuilder(
          listenable: news,
          builder: (BuildContext context, Widget? child) => news.saved.isEmpty
              ? const Center(child: Text('No saved articles'))
              : ListView(
                  children: <Widget>[
                    for (final NewsArticle article in news.saved)
                      ListTile(
                        title: Text(article.headline),
                        subtitle: Text(article.publisher),
                        onTap: () => platform.openLink(article.url),
                        trailing: IconButton(
                          tooltip: 'Remove bookmark',
                          icon: const Icon(Icons.bookmark_remove),
                          onPressed: () => news.toggleBookmark(article),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    ),
  );

  void _daily(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => _panel(context, 'Dashboard', [
            for (final section in dailySections)
              _row(
                switch (section) {
                  'Weather' => Icons.cloud_outlined,
                  'Market snapshot' => Icons.show_chart_rounded,
                  'Audio briefing' => Icons.headphones_outlined,
                  'Around you' => Icons.near_me_outlined,
                  'Holidays and festivals' => Icons.event_outlined,
                  _ => Icons.format_quote_rounded,
                },
                section == 'Market snapshot' ? 'Markets' : section,
                () =>
                    settings.setDaily(section, !settings.dailyEnabled(section)),
                value: settings.dailyEnabled(section),
              ),
          ], back: true),
        ),
      ),
    ),
  );

  Future<void> _research(BuildContext context) async {
    final TextEditingController text = TextEditingController(
      text: settings.research,
    );
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Research instructions'),
        content: TextField(
          controller: text,
          maxLines: 5,
          maxLength: 4000,
          decoration: const InputDecoration(
            labelText: 'Your additional instructions',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, text.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    text.dispose();
    if (value != null) await settings.setResearch(value);
  }

  void _about(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('About Quickies')),
        body: ListView(
          children: <Widget>[
            const ListTile(
              title: Text('Quickies'),
              subtitle: Text('News, radio, and podcasts'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('Research instructions'),
              onTap: () => _research(context),
            ),
            if (DemoFeedAd.enabled)
              ValueListenableBuilder<bool>(
                valueListenable: DemoFeedAd.privacyRequired,
                builder: (_, required, _) => required
                    ? const ListTile(
                        title: Text('Ad privacy options'),
                        onTap: DemoFeedAd.privacyOptions,
                      )
                    : const SizedBox.shrink(),
              ),
            ListTile(
              title: const Text('Open-source licences'),
              onTap: () => showLicensePage(context: context),
            ),
            ListTile(
              title: const Text('Canadian weather data licence'),
              onTap: () => platform.openLink(
                Uri.parse(
                  'https://eccc-msc.github.io/open-data/licence/readme_en/',
                ),
              ),
            ),
            ListTile(
              title: const Text('Online Radios attribution'),
              onTap: () => platform.openLink(
                Uri.parse('https://www.onlineradios.app/radio-api'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Map<String, String> selectedRegionalLabels(
  ReaderSettings settings,
  List<NewsRegion> regions,
) => <String, String>{
  for (final NewsRegion region in regions)
    if (settings.additionalRegions.contains(region.code))
      region.code: region.label,
};
