import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../../../core/data/bounded_http.dart';
import '../../../core/data/quickies_store.dart';
import '../../settings/data/reader_settings.dart';
import 'news_repository.dart';
import 'news_sources.dart';

const String _refreshJob = 'quickies-news-refresh';

Future<void> scheduleBackgroundNewsRefresh() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Workmanager().initialize(quickiesBackgroundNews);
    await Workmanager().registerPeriodicTask(
      _refreshJob,
      _refreshJob,
      frequency: const Duration(hours: 1),
      initialDelay: const Duration(hours: 1),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
    );
  } on Exception catch (error) {
    debugPrint('Quickies background refresh: ${error.runtimeType}');
  }
}

@pragma('vm:entry-point')
void quickiesBackgroundNews() {
  Workmanager().executeTask((String task, Map<String, dynamic>? _) async {
    if (task != _refreshJob) return true;
    final http.Client client = http.Client();
    QuickiesStore? store;
    ReaderSettings? settings;
    try {
      store = await QuickiesStore.open(background: true);
      settings = ReaderSettings(store);
      await settings.load(newsOnly: true);
      final prepared = settings.feedPreparedAt;
      if (!settings.setupComplete || settings.needsPreparation ||
          settings.manualRefreshId != null ||
          prepared != null &&
              DateTime.now().difference(prepared) < const Duration(minutes: 10)) {
        return true;
      }
      final BoundedHttp http = BoundedHttp(client);
      final NewsRepository repository = NewsRepository(
        store,
        http,
        NewsSources(http, rootBundle, store),
        imageDatabasePath: store.database.path,
      );
      settings.updateCatalogue(settings.country,
          await repository.sources.priorityRows(settings.country, localOnly: true));
      if (settings.categories.length == 1) return true;
      final revision = settings.rssRevision;
      final db = store;
      final RefreshReport result = await repository.refresh(
        NewsSelection(
          chosenUrls: settings.chosenFor(settings.country),
          imports: settings.importsFor(settings.country),
          revision: settings.rssRevision,
          country: settings.country,
          scoped: true,
          province: settings.regionLabel,
          cities: settings.cities,
          region: settings.region,
          city: settings.city,
          categories: settings.categories,
          following: settings.additionalRegions,
        ),
        checkSelection: () async =>
            (await db.get(
              Buckets.preferences,
              'reader',
            ))?.payload['rssRevision'] ==
            revision,
      );
      if (!result.busy && settings.rssRevision == revision) {
        await store.put(Buckets.providerCache, StoredDocument(
          'rss-background-complete', {'revision': revision}, DateTime.now()));
      }
      return !result.busy;
    } on Exception {
      return false;
    } finally {
      settings?.dispose();
      client.close();
      await store?.database.close();
    }
  });
}
