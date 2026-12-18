import 'package:material_ui/material_ui.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/presentation/news_controller.dart';
import '../../news/ads/demo_feed_ad.dart';
import '../data/reader_settings.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.settings,
    required this.news,
    required this.regions,
    required this.platform,
    super.key,
  });

  final ReaderSettings settings;
  final NewsController news;
  final List<NewsRegion> regions;
  final PlatformServices platform;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[settings, news]),
    builder: (BuildContext context, Widget? child) => ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      children: <Widget>[
        const ListTile(title: Text('Profile', style: TextStyle(fontSize: 22))),
        const ListTile(
          leading: Icon(Icons.person_outline),
          title: Text('Guest reader'),
        ),
        if (DemoFeedAd.enabled)
          ValueListenableBuilder<bool>(
            valueListenable: DemoFeedAd.privacyRequired,
            builder: (_, required, child) => required
                ? const ListTile(
                    title: Text('Ad privacy options'),
                    onTap: DemoFeedAd.privacyOptions,
                  )
                : const SizedBox.shrink(),
          ),
        SwitchListTile(
          title: const Text('Dark reading theme'),
          value: settings.darkReading,
          onChanged: settings.setDarkReading,
        ),
        ListTile(
          leading: const Icon(Icons.bookmark_outline),
          title: const Text('Saved Articles'),
          subtitle: Text('${news.saved.length} saved'),
          onTap: () => _bookmarks(context),
        ),
        ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: const Text('Preferences'),
          onTap: () => Navigator.of(
            context,
          ).push<void>(MaterialPageRoute<void>(builder: (_) => _preferences())),
        ),
        ListTile(
          leading: const Icon(Icons.refresh),
          title: Text(news.refreshing ? 'Refreshing feeds…' : 'Refresh feeds'),
          subtitle: news.report == null
              ? null
              : Text(
                  '${news.report!.affected} new articles · ${news.report!.failures} unavailable feeds',
                ),
          onTap: news.refreshing ? null : () => news.refresh(force: true),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About Quickies'),
          onTap: () => _about(context),
        ),
      ],
    ),
  );

  Widget _preferences() => Scaffold(
    appBar: AppBar(title: const Text('Preferences')),
    body: ListenableBuilder(
      listenable: settings,
      builder: (BuildContext context, Widget? child) => ListView(
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: const Text('Local news region'),
            subtitle: Text(settings.regionLabel ?? 'Choose a region'),
            onTap: () =>
                showRegionPicker(context, regions, settings, news, platform),
          ),
          ListTile(
            leading: const Icon(Icons.filter_list),
            title: const Text('Manage feed categories'),
            onTap: () => _categories(context),
          ),
          ListTile(
            leading: const Icon(Icons.view_day_outlined),
            title: const Text('Quickies Daily'),
            onTap: () => _daily(context),
          ),
          SwitchListTile(
            title: const Text('Reduce audio motion'),
            value: settings.reduceMotion,
            onChanged: settings.setReduceMotion,
          ),
          SwitchListTile(
            title: const Text('Automatic weather'),
            value: settings.automaticWeather,
            onChanged: (bool enabled) async {
              if (!enabled) {
                await settings.setAutomaticWeather(false);
              } else if (settings.savedLocation != null) {
                await settings.setAutomaticWeather(true);
              } else {
                await showRegionPicker(
                  context,
                  regions,
                  settings,
                  news,
                  platform,
                );
                if (settings.savedLocation != null) {
                  await settings.setAutomaticWeather(true);
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Research instructions'),
            onTap: () => _research(context),
          ),
        ],
      ),
    ),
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

  void _categories(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Feed categories')),
        body: ListenableBuilder(
          listenable: settings,
          builder: (BuildContext context, Widget? child) => ReorderableListView(
            onReorderItem: settings.reorder,
            header: ListTile(
              leading: const Icon(Icons.add_location_alt_outlined),
              title: const Text('Add local news region'),
              onTap: () => showRegionPicker(
                context,
                regions,
                settings,
                news,
                platform,
                addRegion: true,
              ),
            ),
            children: <Widget>[
              for (final String name in settings.orderedCategories)
                SwitchListTile(
                  key: ValueKey<String>(name),
                  title: Text(news.categoryLabel(name)),
                  value: !settings.hiddenCategories.contains(name),
                  secondary: name.startsWith('Local:')
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Remove region',
                          onPressed: () =>
                              settings.removeRegion(name.substring(6)),
                        )
                      : null,
                  onChanged: (bool visible) =>
                      settings.setVisible(name, visible),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _daily(BuildContext context) => showDialog<void>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Quickies Daily'),
      content: SingleChildScrollView(
        child: ListenableBuilder(
          listenable: settings,
          builder: (BuildContext context, Widget? child) => Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final String section in dailySections)
                SwitchListTile(
                  title: Text(section),
                  contentPadding: EdgeInsets.zero,
                  value: settings.dailyEnabled(section),
                  onChanged: (bool value) => settings.setDaily(section, value),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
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

Future<void> showRegionPicker(
  BuildContext context,
  List<NewsRegion> regions,
  ReaderSettings settings,
  NewsController news,
  PlatformServices platform, {
  bool addRegion = false,
}) async {
  String query = '';
  LocationReading? detected;
  final Iterable<NewsRegion> choices = addRegion
      ? regions.where(
          (NewsRegion region) =>
              region.code != settings.region &&
              region.code != settings.country &&
              !settings.additionalRegions.contains(region.code),
        )
      : regions;
  final NewsRegion? picked = await showModalBottomSheet<NewsRegion>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .70,
        child: StatefulBuilder(
          builder: (BuildContext context, StateSetter change) => Column(
            children: <Widget>[
              ListTile(
                title: Text(
                  addRegion ? 'Add local news region' : 'Choose your region',
                ),
              ),
              if (!addRegion)
                TextButton(
                  onPressed: () async {
                    final LocationReading? location = await platform
                        .foregroundLocation();
                    if (!context.mounted) return;
                    final NewsRegion? match = NewsRegion.detected(
                      regions,
                      location?.country,
                      location?.region,
                    );
                    if (match == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Location unavailable. Choose your country or region below.',
                          ),
                        ),
                      );
                    } else {
                      detected = location;
                      Navigator.pop(context, match);
                    }
                  },
                  child: const Text('Use my location'),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search regions',
                  ),
                  onChanged: (String text) =>
                      change(() => query = text.toLowerCase()),
                ),
              ),
              Expanded(
                child: ListView(
                  children: <Widget>[
                    for (final NewsRegion region in choices.where(
                      (NewsRegion item) =>
                          item.label.toLowerCase().contains(query) ||
                          item.code.toLowerCase().contains(query),
                    ))
                      ListTile(
                        title: Text(region.label),
                        subtitle: Text(region.country),
                        trailing: region.code == settings.region
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, region),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (picked != null) {
    if (addRegion) {
      await settings.addRegion(picked.code);
    } else {
      await settings.chooseRegion(
        picked,
        automatic: detected != null,
        location: detected,
      );
    }
  }
}

Map<String, String> selectedRegionalLabels(
  ReaderSettings settings,
  List<NewsRegion> regions,
) => <String, String>{
  for (final NewsRegion region in regions)
    if (settings.additionalRegions.contains(region.code))
      region.code: region.label,
};
