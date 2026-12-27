import 'package:quickies/core/data/technical_log.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/backend_diagnostics.dart';
import '../data/support_links.dart';
import '../data/support_store.dart';

import '../../../core/models/news_article.dart';
import '../../../core/platform/platform_services.dart';
import '../../news/presentation/news_controller.dart';
import '../../news/ads/demo_feed_ad.dart';
import '../data/reader_settings.dart';
import 'setup_glass.dart';
import '../../audio/data/radio_directory.dart';
import '../../audio/data/spoken_directory.dart';
import '../data/source_choices.dart';
import 'source_picker.dart';
import 'about_quickies.dart';

part 'support_pages.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.settings,
    required this.billing,
    required this.news,
    required this.platform,
    required this.onChangeRegion,
    required this.onManageSources,
    required this.radio,
    required this.spoken,
    required this.onRefresh,
    super.key,
  });
  final ReaderSettings settings;
  final SupportStore billing;
  final NewsController news;
  final PlatformServices platform;
  final VoidCallback onChangeRegion, onRefresh, onManageSources;
  final RadioDirectory radio;
  final SpokenDirectory spoken;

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
    builder: (context, _) => Theme(
      data: quickiesTheme(Brightness.dark),
      child: _panel(context, 'Settings', [
      _row(
        settings.darkReading ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
        settings.darkReading ? 'Dark Theme' : 'Light Theme',
        () => settings.setDarkReading(!settings.darkReading),
        value: settings.darkReading,
      ),
      _row(Icons.bookmark_outline, 'Saved Articles', () => _bookmarks(context)),
      _row(Icons.location_on_outlined, 'Change Region', onChangeRegion),
      _row(Icons.dashboard_outlined, 'Dashboard', () => _daily(context)),
      _row(Icons.refresh, 'Refresh Feed', onRefresh),
      _row(Icons.newspaper_outlined, 'News Sources', onManageSources),
      _row(Icons.headphones_outlined, 'Audio Sources', () {
        final choices = AudioChoices(settings, radio, spoken);
        Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => AudioSourcesPage(choices: choices, platform: platform),
        ));
      }),
      _row(Icons.favorite_border, 'Support Quickies', () => _openSupport(context)),
      _row(Icons.volunteer_activism_outlined, 'Support a Cause', () => _openSupport(context, cause: true)),
      _row(Icons.share_outlined, 'Share Quickies', () => _shareApp(context)),
      _row(Icons.info_outline, 'About Quickies', () => _about(context)),
      ]),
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
                  'Audio briefing' => Icons.headphones_outlined,
                  'Around you' => Icons.near_me_outlined,
                  'Holidays and festivals' => Icons.event_outlined,
                  _ => Icons.format_quote_rounded,
                },
                section,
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

  void _diagnostics(BuildContext context) {
    var running = false;
    var report = '', outcome = '';
    final manual = ManualReport(settings.store, news.repository.sources.http);
    final initial = manual.load();
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Backend Diagnostics')),
      body: StatefulBuilder(builder: (context, update) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Detailed logging'),
            value: tech.detailed,
            onChanged: (value) async {
              await tech.setDetailed(value);
              if (context.mounted) update(() {});
            },
          ),
          FutureBuilder(
            future: initial,
            builder: (_, snapshot) => Text('Last successful submission · ${manual.last ?? "None"}'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.monitor_heart_outlined),
            label: Text(running ? 'Checking…' : 'Run All Checks'),
            onPressed: running ? null : () async {
              update(() { running = true; });
              try {
                manual.counts.fillRange(0, 4, 0);
                report = await backendReport(settings, news.repository.sources, counts: manual.counts)
                    .timeout(const Duration(seconds: 24));
              } on Object {
                report = 'Checks interrupted. Please retry.';
              } finally {
                if (context.mounted) update(() { running = false; });
              }
            },
          ),
          if (report.isNotEmpty) ...[
            Wrap(children: [
              TextButton(onPressed: () => platform.copyText(report), child: const Text('Copy')),
              TextButton(onPressed: () => platform.share(report), child: const Text('Export Text Report')),
            ]),
            const Text('Sharing this diagnostic report helps us maintain and improve Quickies.'),
            const Text('Only technical counters and catalogue counts are sent.'),
            TextButton(
              onPressed: running ? null : () async {
                update(() { running = true; outcome = ''; });
                outcome = await manual.send();
                if (context.mounted) update(() { running = false; });
              },
              child: const Text('Send Report to Quickies'),
            ),
            if (outcome.isNotEmpty) Text(outcome),
            SelectableText(report),
          ],
        ],
      )),
    )));
  }

  void _about(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('About Quickies')),
        body: ListView(
          children: <Widget>[
            ListTile(
              onLongPress: () => _diagnostics(context),
              title: const Text('About Quickies'),
              subtitle: const Text('An independent news, live radio and podcast reader.'),
            ),
            ListTile(
              title: const Text('News Sources'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => NewsSourceDirectory(
                  sources: news.repository.sources, platform: platform,
                )),
              ),
            ),
            ExpansionTile(
              title: const Text('Radio, Podcasts & News Briefs'),
              children: [
                const ListTile(subtitle: Text('Audio streams from broadcasters and publishers. Search uses the Quickies catalogue and public directories. Content and artwork belong to their rights holders.')),
                _credit('Radio Browser', 'https://www.radio-browser.info/'),
                _credit('Online Radios', 'https://www.onlineradios.app/radio-api'),
                _credit('Xiph Icecast Directory', 'https://dir.xiph.org/'),
                _credit('Apple Search API', 'https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/'),
              ],
            ),
            ExpansionTile(
              title: const Text('Weather Data'),
              children: [
                _credit('Environment and Climate Change Canada', 'https://eccc-msc.github.io/open-data/licence/readme_en/'),
                _credit('NOAA National Weather Service', 'https://www.weather.gov/documentation/services-web-api'),
                _credit('MET Norway forecast and data licensing', 'https://api.met.no/doc/License'),
                _credit('Creative Commons Attribution 4.0', 'https://creativecommons.org/licenses/by/4.0/'),
              ],
            ),
            ExpansionTile(
              title: const Text('Privacy Policy'),
              children: [
                const ListTile(subtitle: Text('Quickies stores your feed settings, bookmarks and playback preferences on your device. Location is used for local content and weather. Quickies uses Firebase for configuration and service diagnostics, and Google AdMob for advertising.')),
                if (_externalPage('Read the privacy policy', const String.fromEnvironment('QUICKIES_PRIVACY_URL')) case final Widget link)
                  link,
                _credit('Google Privacy Policy', 'https://policies.google.com/privacy'),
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
              ],
            ),
            ExpansionTile(
              title: const Text('Terms of Use'),
              children: [
                if (_externalPage('Read the terms of use', const String.fromEnvironment('QUICKIES_TERMS_URL')) case final Widget link)
                  link,
                const ListTile(subtitle: Text('Quickies is independent of the listed publishers and providers. Their content remains subject to the original providers’ terms.')),
              ],
            ),
            if (_externalPage('Credits', const String.fromEnvironment('QUICKIES_CREDITS_URL')) case final Widget link)
              link,
            if (_externalPage('Support', const String.fromEnvironment('QUICKIES_SUPPORT_URL')) case final Widget link)
              link,
            ListTile(
              title: const Text('Open-Source Licences'),
              onTap: () => showLicensePage(context: context),
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('Research instructions'),
              onTap: () => _research(context),
            ),
          ],
        ),
      ),
    ),
  );
  Widget? _externalPage(String label, String configuredUrl) {
    final url = Uri.tryParse(configuredUrl.trim());
    if (url == null || url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
      return null;
    }
    return _credit(label, url.toString());
  }

  Widget _credit(String label, String link) => ListTile(
    title: Text(label),
    trailing: const Icon(Icons.open_in_new, size: 18),
    onTap: () => platform.openLink(Uri.parse(link)),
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
